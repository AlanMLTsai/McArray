//! Narrow C ABI: thread-confined integer handles, owned snapshots and checked copies.
//! Pointer operations are confined to the two documented byte-buffer entry points.
use array30_core::engine::{
    CandidatePage, Context, Data, Key, PunctuationSettings, Settings, State,
};
use array30_core::phrases::{MAX_PHRASE_BYTES, PhraseBook, PhraseSuggester};
use std::{
    cell::RefCell,
    collections::{HashMap, HashSet},
    panic::{AssertUnwindSafe, catch_unwind},
    rc::Rc,
    sync::{
        Arc, OnceLock,
        atomic::{AtomicU64, Ordering},
    },
};

pub const OK: i32 = 0;
pub const INVALID_ARGUMENT: i32 = 1;
pub const BAD_HANDLE: i32 = 2;
pub const BAD_DATA: i32 = 3;
pub const BUFFER_TOO_SMALL: i32 = 4;
pub const PANIC: i32 = 5;
pub const FAULTED: i32 = 6;
pub const LIMIT: i32 = 7;
const MAX_HANDLES: usize = 1024;
static NEXT_ID: AtomicU64 = AtomicU64::new(1);
static HIDDEN_SYMBOLS: OnceLock<HashSet<String>> = OnceLock::new();
fn hidden_symbols() -> &'static HashSet<String> {
    HIDDEN_SYMBOLS.get_or_init(HashSet::new)
}

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct Reply {
    pub status: i32,
    pub reserved: u32,
    pub value: u64,
}
impl Reply {
    fn ok(value: u64) -> Self {
        Self {
            status: OK,
            reserved: 0,
            value,
        }
    }
    fn error(status: i32) -> Self {
        Self {
            status,
            reserved: 0,
            value: 0,
        }
    }
}
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct Info {
    pub status: i32,
    pub handled: u32,
    pub composing: u32,
    pub visible: u32,
    pub hint: u32,
    pub force: u32,
    pub beeps: u32,
    pub sends: u32,
    pub notices: u32,
}
impl Info {
    fn error(status: i32) -> Self {
        Self {
            status,
            handled: 0,
            composing: 0,
            visible: 0,
            hint: 0,
            force: 0,
            beeps: 0,
            sends: 0,
            notices: 0,
        }
    }
}
struct Shared {
    data: Data,
    settings: RefCell<Settings>,
    punctuation: RefCell<PunctuationSettings>,
}
struct Session {
    shared: Rc<Shared>,
    context: Context,
    faulted: bool,
}
struct Snapshot {
    info: Info,
    text: [String; 4],
    candidate_page: CandidatePage,
}
#[derive(Default)]
struct Registry {
    personal: Arc<PhraseBook>,
    phrase_suggesters: HashMap<u64, PhraseSuggester>,
    data: HashMap<u64, Rc<Shared>>,
    sessions: HashMap<u64, Session>,
    results: HashMap<u64, Snapshot>,
    lookups: HashMap<u64, array30_core::lookup::Lookup>,
}
thread_local! { static REGISTRY: RefCell<Registry> = RefCell::new(Registry::default()); }
fn id() -> Result<u64, i32> {
    NEXT_ID
        .try_update(Ordering::Relaxed, Ordering::Relaxed, |v| v.checked_add(1))
        .map_err(|_| LIMIT)
}
fn boundary(f: impl FnOnce(&mut Registry) -> Result<u64, i32>) -> Reply {
    match catch_unwind(AssertUnwindSafe(|| {
        REGISTRY.with(|r| f(&mut r.borrow_mut()))
    })) {
        Ok(Ok(value)) => Reply::ok(value),
        Ok(Err(status)) => Reply::error(status),
        Err(_) => Reply::error(PANIC),
    }
}
fn setting(hint: u32, force: u32) -> Result<Settings, i32> {
    if hint > 1 || force > 1 {
        return Err(INVALID_ARGUMENT);
    }
    Ok(Settings {
        special_hint: hint == 1,
        force_special: force == 1,
    })
}
fn act(
    session: &mut Session,
    f: impl FnOnce(&mut Session) -> Result<Snapshot, i32>,
) -> Result<Snapshot, i32> {
    if session.faulted {
        return Err(FAULTED);
    }
    match catch_unwind(AssertUnwindSafe(|| f(session))) {
        Ok(result) => result,
        Err(_) => {
            session.context = Context::new();
            session.faulted = true;
            Err(PANIC)
        }
    }
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_abi_version() -> u32 {
    1
}

/// Set the process-wide system-font exclusions before opening any code tables.
/// # Safety
/// `bytes` supplies `length` readable UTF-8 bytes, one symbol per line.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_configure_hidden_symbols(bytes: *const u8, length: u64) -> Reply {
    boundary(|_| {
        if bytes.is_null() || length == 0 || length > 65536 {
            return Err(INVALID_ARGUMENT);
        }
        // SAFETY: the caller supplies the checked byte range for this call.
        let bytes = unsafe { std::slice::from_raw_parts(bytes, length as usize) };
        let text = std::str::from_utf8(bytes).map_err(|_| INVALID_ARGUMENT)?;
        let mut hidden = HashSet::new();
        for value in text.lines() {
            if value.is_empty() || value.len() > 32 || value.chars().any(char::is_control) {
                return Err(INVALID_ARGUMENT);
            }
            hidden.insert(value.to_owned());
        }
        if let Err(attempted) = HIDDEN_SYMBOLS.set(hidden)
            && hidden_symbols() != &attempted
        {
            return Err(INVALID_ARGUMENT);
        }
        Ok(hidden_symbols().len() as u64)
    })
}

/// Atomically replace the current thread's book. Invalid input preserves it.
/// Contexts finish their existing composition before switching to the new book.
/// # Safety
/// `bytes` supplies `length` readable bytes, or may be null when length is zero.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_personal_phrases_set(bytes: *const u8, length: u64) -> Reply {
    boundary(|r| {
        if length > array30_core::MAX_FILE_BYTES as u64 || (bytes.is_null() && length != 0) {
            return Err(INVALID_ARGUMENT);
        }
        let text = if length == 0 {
            ""
        } else {
            // SAFETY: the caller provides the checked readable byte range.
            std::str::from_utf8(unsafe { std::slice::from_raw_parts(bytes, length as usize) })
                .map_err(|_| INVALID_ARGUMENT)?
        };
        let book = PhraseBook::parse(text).map_err(|_| BAD_DATA)?;
        let count = book.len() as u64;
        r.personal = Arc::new(book);
        Ok(count)
    })
}

/// # Safety
/// The caller supplies a readable UTF-8 resource directory path, at most 4096 bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_phrase_suggester_create(bytes: *const u8, length: u64) -> Reply {
    boundary(|r| {
        if bytes.is_null() || length == 0 || length > 4096 {
            return Err(INVALID_ARGUMENT);
        }
        if r.phrase_suggesters.len() >= 8 {
            return Err(LIMIT);
        }
        // SAFETY: the caller owns the bounded path buffer.
        let path =
            std::str::from_utf8(unsafe { std::slice::from_raw_parts(bytes, length as usize) })
                .map_err(|_| INVALID_ARGUMENT)?;
        if path.contains('\0') {
            return Err(INVALID_ARGUMENT);
        }
        let suggester = PhraseSuggester::load_with_hidden_symbols(path, hidden_symbols())
            .map_err(|_| BAD_DATA)?;
        let handle = id()?;
        r.phrase_suggesters.insert(handle, suggester);
        Ok(handle)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn a30_phrase_suggester_release(handle: u64) -> Reply {
    boundary(|r| {
        r.phrase_suggesters
            .remove(&handle)
            .map(|_| 0)
            .ok_or(BAD_HANDLE)
    })
}

/// # Safety
/// The caller supplies 1..=4096 readable UTF-8 bytes. Results follow ABI ownership.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_phrase_suggest(handle: u64, bytes: *const u8, length: u64) -> Reply {
    boundary(|r| {
        if bytes.is_null() || length == 0 || length > MAX_PHRASE_BYTES as u64 {
            return Err(INVALID_ARGUMENT);
        }
        if r.results.len() >= MAX_HANDLES {
            return Err(LIMIT);
        }
        // SAFETY: the caller provides the bounded readable phrase buffer.
        let text =
            std::str::from_utf8(unsafe { std::slice::from_raw_parts(bytes, length as usize) })
                .map_err(|_| INVALID_ARGUMENT)?;
        let output = r
            .phrase_suggesters
            .get(&handle)
            .ok_or(BAD_HANDLE)?
            .suggest(text)
            .map_err(|_| INVALID_ARGUMENT)?;
        let result = id()?;
        r.results.insert(
            result,
            Snapshot {
                info: Info::error(OK),
                text: [output, String::new(), String::new(), String::new()],
                candidate_page: CandidatePage::default(),
            },
        );
        Ok(result)
    })
}

/// # Safety
/// The caller supplies a readable UTF-8 resources-directory path of `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_lookup_create(bytes: *const u8, length: u64, phonetic: u32) -> Reply {
    boundary(|r| {
        if bytes.is_null() || length == 0 || length > 4096 || phonetic > 1 {
            return Err(INVALID_ARGUMENT);
        }
        if r.lookups.len() >= 8 {
            return Err(LIMIT);
        }
        // SAFETY: pointer validity and declared length are the caller's contract.
        let path =
            std::str::from_utf8(unsafe { std::slice::from_raw_parts(bytes, length as usize) })
                .map_err(|_| INVALID_ARGUMENT)?;
        if path.contains('\0') {
            return Err(INVALID_ARGUMENT);
        }
        let data = array30_core::lookup::Lookup::load_with_hidden_symbols(
            path,
            phonetic != 0,
            hidden_symbols(),
        )
        .map_err(|_| BAD_DATA)?;
        let id = id()?;
        r.lookups.insert(id, data);
        Ok(id)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn a30_lookup_release(handle: u64) -> Reply {
    boundary(|r| r.lookups.remove(&handle).map(|_| 0).ok_or(BAD_HANDLE))
}

/// Returns an owned result; field 0 contains UTF-8 TSV. Mode 0: details,
/// 1: compact hint, 2: exact reading, 3: unspecified tone searches all tones.
/// # Safety
/// The caller supplies `length` readable UTF-8 bytes. Maximum: 64 bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_lookup_query(
    handle: u64,
    bytes: *const u8,
    length: u64,
    mode: u32,
) -> Reply {
    boundary(|r| {
        if bytes.is_null() || length > 64 || mode > 4 {
            return Err(INVALID_ARGUMENT);
        }
        if r.results.len() >= MAX_HANDLES {
            return Err(LIMIT);
        }
        // SAFETY: pointer validity and declared length are the caller's contract.
        let query =
            std::str::from_utf8(unsafe { std::slice::from_raw_parts(bytes, length as usize) })
                .map_err(|_| INVALID_ARGUMENT)?;
        if query.contains('\0') {
            return Err(INVALID_ARGUMENT);
        }
        let lookup = r.lookups.get(&handle).ok_or(BAD_HANDLE)?;
        let output = match mode {
            0 => lookup.detail(query).map_err(|_| INVALID_ARGUMENT)?,
            1 => lookup.hint(query),
            2 | 3 => lookup
                .phonetic(query, mode == 3)
                .map_err(|_| INVALID_ARGUMENT)?,
            4 => lookup.readings(query).map_err(|_| INVALID_ARGUMENT)?,
            _ => unreachable!(),
        };
        let id = id()?;
        r.results.insert(
            id,
            Snapshot {
                info: Info::error(OK),
                text: [output, String::new(), String::new(), String::new()],
                candidate_page: CandidatePage::default(),
            },
        );
        Ok(id)
    })
}

/// # Safety
/// `bytes` must reference `length` readable bytes for this call. It is never retained.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_data_create(bytes: *const u8, length: u64) -> Reply {
    boundary(|r| {
        if bytes.is_null() || length == 0 || length > 4096 {
            return Err(INVALID_ARGUMENT);
        }
        if r.data.len() >= 32 {
            return Err(LIMIT);
        }
        // SAFETY: caller owns a readable buffer; length is bounded before constructing a slice.
        let bytes = unsafe { std::slice::from_raw_parts(bytes, length as usize) };
        let path = std::str::from_utf8(bytes).map_err(|_| INVALID_ARGUMENT)?;
        if path.contains('\0') {
            return Err(INVALID_ARGUMENT);
        }
        let data = Data::load_with_hidden_symbols(path, hidden_symbols()).map_err(|_| BAD_DATA)?;
        let handle = id()?;
        r.data.insert(
            handle,
            Rc::new(Shared {
                data,
                settings: RefCell::new(Settings::default()),
                punctuation: RefCell::new(PunctuationSettings::default()),
            }),
        );
        Ok(handle)
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_data_release(handle: u64) -> Reply {
    boundary(|r| r.data.remove(&handle).map(|_| 0).ok_or(BAD_HANDLE))
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_settings_set(handle: u64, hint: u32, force: u32) -> Reply {
    boundary(|r| {
        let settings = setting(hint, force)?;
        *r.data.get(&handle).ok_or(BAD_HANDLE)?.settings.borrow_mut() = settings;
        Ok(0)
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_settings_get(handle: u64) -> Reply {
    boundary(|r| {
        let s = *r.data.get(&handle).ok_or(BAD_HANDLE)?.settings.borrow();
        Ok(u64::from(s.special_hint) | (u64::from(s.force_special) << 1))
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_punctuation_settings_set(handle: u64, menu: u32, direct: u32) -> Reply {
    boundary(|r| {
        if menu > 1 || direct > 1 {
            return Err(INVALID_ARGUMENT);
        }
        *r.data
            .get(&handle)
            .ok_or(BAD_HANDLE)?
            .punctuation
            .borrow_mut() = PunctuationSettings {
            symbol_menu: menu != 0,
            direct: direct != 0,
        };
        Ok(0)
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_context_create(data: u64) -> Reply {
    boundary(|r| {
        if r.sessions.len() >= MAX_HANDLES {
            return Err(LIMIT);
        }
        let shared = Rc::clone(r.data.get(&data).ok_or(BAD_HANDLE)?);
        let handle = id()?;
        r.sessions.insert(
            handle,
            Session {
                shared,
                context: Context::new(),
                faulted: false,
            },
        );
        Ok(handle)
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_context_release(handle: u64) -> Reply {
    boundary(|r| r.sessions.remove(&handle).map(|_| 0).ok_or(BAD_HANDLE))
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_context_is_symbol_menu(handle: u64) -> Reply {
    boundary(|r| {
        let session = r.sessions.get(&handle).ok_or(BAD_HANDLE)?;
        if session.faulted {
            return Err(FAULTED);
        }
        Ok(u64::from(session.context.state() == State::Symbols))
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_context_reset(handle: u64) -> Reply {
    boundary(|r| {
        let s = r.sessions.get_mut(&handle).ok_or(BAD_HANDLE)?;
        s.context = Context::new();
        s.faulted = false;
        Ok(0)
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_key(handle: u64, code: u32, flags: u32) -> Reply {
    key_impl(handle, code, flags, None)
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_key_with_shift(handle: u64, code: u32, flags: u32, side: u32) -> Reply {
    key_impl(handle, code, flags, Some(side))
}
/// TSF may ask about the same key more than once before delivering it. Run the
/// existing engine on a disposable context and settings copy, never the session.
#[unsafe(no_mangle)]
pub extern "C" fn a30_key_would_handle(handle: u64, code: u32, flags: u32, side: u32) -> Reply {
    boundary(|r| {
        if code > 127 || flags > 63 || side > 3 {
            return Err(INVALID_ARGUMENT);
        }
        let session = r.sessions.get(&handle).ok_or(BAD_HANDLE)?;
        if session.faulted {
            return Err(FAULTED);
        }
        let mut context = session.context.clone();
        context.update_personal_phrases(Arc::clone(&r.personal));
        let mut settings = *session.shared.settings.borrow();
        let key = Key {
            code: code as u8,
            shift: flags & 1 != 0,
            caps: flags & 2 != 0,
            control: flags & (4 | 32) != 0,
            alt: flags & 8 != 0,
            num: flags & 16 != 0,
        };
        let handled = context
            .handle_key_with_shift(
                &session.shared.data,
                &mut settings,
                key,
                *session.shared.punctuation.borrow(),
                side as u8,
            )
            .map_err(|_| INVALID_ARGUMENT)?;
        Ok(u64::from(handled))
    })
}
fn key_impl(handle: u64, code: u32, flags: u32, side: Option<u32>) -> Reply {
    boundary(|r| {
        if code > 127 || flags > 63 || side.is_some_and(|s| s > 3) {
            return Err(INVALID_ARGUMENT);
        }
        if r.results.len() >= MAX_HANDLES {
            return Err(LIMIT);
        }
        let personal = Arc::clone(&r.personal);
        let s = r.sessions.get_mut(&handle).ok_or(BAD_HANDLE)?;
        let snapshot = act(s, |s| {
            s.context.update_personal_phrases(personal);
            let key = Key {
                code: code as u8,
                shift: flags & 1 != 0,
                caps: flags & 2 != 0,
                control: flags & (4 | 32) != 0,
                alt: flags & 8 != 0,
                num: flags & 16 != 0,
            };
            let mut settings = s.shared.settings.borrow_mut();
            let punctuation = *s.shared.punctuation.borrow();
            let handled = if let Some(side) = side {
                s.context.handle_key_with_shift(
                    &s.shared.data,
                    &mut settings,
                    key,
                    punctuation,
                    side as u8,
                )
            } else {
                s.context.handle_key_with_punctuation(
                    &s.shared.data,
                    &mut settings,
                    key,
                    punctuation,
                )
            }
            .map_err(|_| INVALID_ARGUMENT)?;
            let pending = s.context.view.pending.clone();
            let candidates = s.context.view.candidates.clone();
            let composing = u32::from(s.context.is_composing());
            let visible = u32::from(s.context.view.visible);
            let (committed, notification, beeps, sends, notices) = s.context.drain_effects();
            Ok(Snapshot {
                info: Info {
                    status: OK,
                    handled: u32::from(handled),
                    composing,
                    visible,
                    hint: u32::from(settings.special_hint),
                    force: u32::from(settings.force_special),
                    beeps: beeps as u32,
                    sends: sends as u32,
                    notices: notices as u32,
                },
                text: [pending, committed, candidates, notification],
                candidate_page: s.context.candidate_page(&s.shared.data),
            })
        })?;
        let result = id()?;
        r.results.insert(result, snapshot);
        Ok(result)
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_result_info(handle: u64) -> Info {
    match catch_unwind(AssertUnwindSafe(|| {
        REGISTRY.with(|r| r.borrow().results.get(&handle).map(|r| r.info))
    })) {
        Ok(Some(info)) => info,
        Ok(None) => Info::error(BAD_HANDLE),
        Err(_) => Info::error(PANIC),
    }
}
/// Additive candidate metadata. The owned snapshot remains valid after context reset.
#[unsafe(no_mangle)]
pub extern "C" fn a30_result_candidate_meta(handle: u64, field: u32) -> Reply {
    boundary(|r| {
        let page = &r.results.get(&handle).ok_or(BAD_HANDLE)?.candidate_page;
        match field {
            0 => Ok(page.items.len() as u64),
            1 => Ok(page.page_start as u64),
            2 => Ok(page.selection_keys.len() as u64),
            _ => Err(INVALID_ARGUMENT),
        }
    })
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_result_candidate_key(handle: u64, slot: u32) -> Reply {
    boundary(|r| {
        let page = &r.results.get(&handle).ok_or(BAD_HANDLE)?.candidate_page;
        page.selection_keys
            .get(slot as usize)
            .map(|key| u64::from(*key))
            .ok_or(INVALID_ARGUMENT)
    })
}
/// # Safety
/// Caller supplies `capacity` writable bytes; null with zero capacity queries size.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_result_candidate_copy(
    handle: u64,
    index: u32,
    destination: *mut u8,
    capacity: u64,
) -> Reply {
    let mut required = 0;
    let mut reply = boundary(|r| {
        if destination.is_null() && capacity != 0 {
            return Err(INVALID_ARGUMENT);
        }
        let page = &r.results.get(&handle).ok_or(BAD_HANDLE)?.candidate_page;
        let value = page.items.get(index as usize).ok_or(INVALID_ARGUMENT)?;
        required = value.len() as u64;
        if capacity < required {
            return Err(BUFFER_TOO_SMALL);
        }
        if required != 0 {
            if destination.is_null() {
                return Err(INVALID_ARGUMENT);
            }
            // SAFETY: capacity was checked; the caller owns this writable storage.
            unsafe {
                std::ptr::copy_nonoverlapping(value.as_ptr(), destination, value.len());
            }
        }
        Ok(required)
    });
    if reply.status == BUFFER_TOO_SMALL {
        reply.value = required;
    }
    reply
}
/// # Safety
/// For a successful nonempty copy, `destination` must reference at least `capacity`
/// writable bytes. No pointer is retained. A null buffer with zero capacity queries length.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn a30_result_copy(
    handle: u64,
    field: u32,
    destination: *mut u8,
    capacity: u64,
) -> Reply {
    let mut required = 0;
    let mut reply = boundary(|r| {
        if field > 3 || (destination.is_null() && capacity != 0) {
            return Err(INVALID_ARGUMENT);
        }
        let value = &r.results.get(&handle).ok_or(BAD_HANDLE)?.text[field as usize];
        required = value.len() as u64;
        if capacity < required {
            return Err(BUFFER_TOO_SMALL);
        }
        if required != 0 {
            if destination.is_null() {
                return Err(INVALID_ARGUMENT);
            }
            // SAFETY: the caller provides sufficient writable storage; no internal pointers are exposed.
            unsafe {
                std::ptr::copy_nonoverlapping(value.as_ptr(), destination, value.len());
            }
        }
        Ok(required)
    });
    if reply.status == BUFFER_TOO_SMALL {
        reply.value = required;
    }
    reply
}
#[unsafe(no_mangle)]
pub extern "C" fn a30_result_release(handle: u64) -> Reply {
    boundary(|r| r.results.remove(&handle).map(|_| 0).ok_or(BAD_HANDLE))
}
#[cfg(feature = "test-hooks")]
#[unsafe(no_mangle)]
pub extern "C" fn a30_test_panic(handle: u64) -> Reply {
    boundary(|r| {
        act(r.sessions.get_mut(&handle).ok_or(BAD_HANDLE)?, |_| {
            panic!("injected bridge test panic")
        })?;
        Ok(0)
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    fn lookup_data() -> u64 {
        static RESOURCES: std::sync::OnceLock<std::path::PathBuf> = std::sync::OnceLock::new();
        let path = RESOURCES
            .get_or_init(|| {
                let project = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
                let root = project.join("_tmp/ime/rust/lookup-bridge-tests");
                std::fs::create_dir_all(root.join("Array")).unwrap();
                std::fs::create_dir_all(root.join("LookupData")).unwrap();
                for name in ["array30.cin", "array-shortcode.cin", "array-special.cin"] {
                    std::fs::copy(
                        project.join("ime/DataTables").join(name),
                        root.join("Array").join(name),
                    )
                    .unwrap();
                }
                std::fs::copy(
                    project.join("ime/LookupData/phonetic.cin"),
                    root.join("LookupData/phonetic.cin"),
                )
                .unwrap();
                root
            })
            .to_str()
            .unwrap();
        // SAFETY: path's storage is alive for the duration of the call.
        let r = unsafe { a30_lookup_create(path.as_ptr(), path.len() as u64, 1) };
        assert_eq!(r.status, OK);
        r.value
    }
    #[test]
    fn lookup_ownership_modes_and_invalid_inputs() {
        let handle = lookup_data();
        let query = "病";
        // SAFETY: all supplied slices and capacities are valid, even for invalid UTF-8.
        unsafe {
            let answer = a30_lookup_query(handle, query.as_ptr(), query.len() as u64, 0);
            assert_eq!(answer.status, OK);
            assert!(text(answer.value, 0).contains("HAJK\t0\t6− 1− 7− 8−"));
            for (input, mode) in [("1u/4", 3), ("她", 1), ("𠀀", 0), ("重", 4)] {
                let r = a30_lookup_query(handle, input.as_ptr(), input.len() as u64, mode);
                assert_eq!(r.status, OK);
                assert!(!text(r.value, 0).is_empty());
                a30_result_release(r.value);
            }
            assert_eq!(
                a30_lookup_query(handle, std::ptr::null(), 0, 0).status,
                INVALID_ARGUMENT
            );
            assert_eq!(
                a30_lookup_query(handle, query.as_ptr(), 65, 0).status,
                INVALID_ARGUMENT
            );
            assert_eq!(
                a30_lookup_query(handle, b"\xff".as_ptr(), 1, 0).status,
                INVALID_ARGUMENT
            );
            assert_eq!(
                a30_lookup_query(handle, [0_u8].as_ptr(), 1, 0).status,
                INVALID_ARGUMENT
            );
            assert_eq!(
                a30_lookup_query(handle, query.as_ptr(), query.len() as u64, 5).status,
                INVALID_ARGUMENT
            );
            assert_eq!(
                a30_lookup_query(handle, b"34".as_ptr(), 2, 3).status,
                INVALID_ARGUMENT
            );
            assert_eq!(
                a30_lookup_query(handle, b"two".as_ptr(), 3, 0).status,
                INVALID_ARGUMENT
            );
            assert_eq!(
                std::thread::spawn(move || a30_lookup_release(handle).status)
                    .join()
                    .unwrap(),
                BAD_HANDLE
            );
            assert_eq!(a30_lookup_release(handle).status, OK);
            assert_eq!(a30_lookup_release(handle).status, BAD_HANDLE);
            assert_eq!(
                a30_lookup_query(handle, query.as_ptr(), query.len() as u64, 0).status,
                BAD_HANDLE
            );
            assert!(text(answer.value, 0).contains("HAJK"));
            assert_eq!(a30_result_release(answer.value).status, OK);
        }
    }
    fn data() -> u64 {
        let path = format!("{}/../DataTables", env!("CARGO_MANIFEST_DIR"));
        // SAFETY: path remains alive and readable throughout the call.
        let r = unsafe { a30_data_create(path.as_ptr(), path.len() as u64) };
        assert_eq!(r.status, OK);
        r.value
    }
    fn text(result: u64, field: u32) -> String {
        // SAFETY: zero-capacity query carries no buffer.
        let needed = unsafe { a30_result_copy(result, field, std::ptr::null_mut(), 0) };
        assert!([OK, BUFFER_TOO_SMALL].contains(&needed.status));
        let mut bytes = vec![0; needed.value as usize];
        // SAFETY: bytes owns the declared writable capacity.
        assert_eq!(
            unsafe { a30_result_copy(result, field, bytes.as_mut_ptr(), bytes.len() as u64) }
                .status,
            OK
        );
        String::from_utf8(bytes).unwrap()
    }
    fn key(ctx: u64, code: u8) -> u64 {
        let r = a30_key(ctx, u32::from(code), 0);
        assert_eq!(r.status, OK);
        r.value
    }
    #[test]
    fn shift_api_is_additive_validates_sides_and_preserves_legacy_results() {
        let data = data();
        let ctx = a30_context_create(data).value;
        for side in 0..4 {
            let result = a30_key_with_shift(ctx, u32::from(b'A'), 1, side);
            assert_eq!(result.status, OK);
            assert_eq!(text(result.value, 1), if side & 2 != 0 { "A" } else { "a" });
            assert_eq!(a30_result_info(result.value).sends, 1);
            a30_result_release(result.value);
        }
        assert_eq!(a30_key_with_shift(ctx, 65, 1, 4).status, INVALID_ARGUMENT);
        assert_eq!(a30_key_with_shift(ctx, 128, 1, 0).status, INVALID_ARGUMENT);
        assert_eq!(a30_key_with_shift(ctx, 65, 64, 0).status, INVALID_ARGUMENT);
        let old = a30_key(ctx, 65, 1);
        assert_eq!(text(old.value, 1), "a");
        a30_result_release(old.value);
        a30_context_release(ctx);
        a30_data_release(data);
    }
    #[test]
    fn repeated_key_preview_preserves_text_candidates_effects_and_shared_settings() {
        let plain_data = data();
        let preview_data = data();
        for data in [plain_data, preview_data] {
            assert_eq!(a30_punctuation_settings_set(data, 1, 1).status, OK);
        }
        let plain = a30_context_create(plain_data).value;
        let preview = a30_context_create(preview_data).value;
        let mut events: Vec<_> = "h2hg cpu \u{1f}1\u{1b},,sp,,spw1 1\u{1b}`1h\u{1b}"
            .bytes()
            .map(|code| (u32::from(code), 0, 0))
            .collect();
        events.extend([(65, 1, 1), (65, 1, 2), (63, 1, 2), (67, 4, 0)]);
        for (code, flags, side) in events {
            let before = a30_settings_get(preview_data).value;
            let prediction = a30_key_would_handle(preview, code, flags, side);
            assert_eq!(prediction.status, OK);
            for _ in 0..3 {
                assert_eq!(
                    a30_key_would_handle(preview, code, flags, side).value,
                    prediction.value
                );
                assert_eq!(a30_settings_get(preview_data).value, before);
            }
            let a = a30_key_with_shift(plain, code, flags, side);
            let b = a30_key_with_shift(preview, code, flags, side);
            assert_eq!((a.status, b.status), (OK, OK));
            assert_eq!(
                u64::from(a30_result_info(b.value).handled),
                prediction.value
            );
            assert_eq!(
                format!("{:?}", a30_result_info(a.value)),
                format!("{:?}", a30_result_info(b.value))
            );
            for field in 0..4 {
                assert_eq!(text(a.value, field), text(b.value, field));
            }
            a30_result_release(a.value);
            a30_result_release(b.value);
        }
        assert_eq!(
            a30_key_would_handle(preview, 128, 0, 0).status,
            INVALID_ARGUMENT
        );
        assert_eq!(
            a30_key_would_handle(preview, 65, 64, 0).status,
            INVALID_ARGUMENT
        );
        assert_eq!(
            a30_key_would_handle(preview, 65, 0, 4).status,
            INVALID_ARGUMENT
        );
        assert_eq!(
            std::thread::spawn(move || a30_key_would_handle(preview, 65, 0, 0).status)
                .join()
                .unwrap(),
            BAD_HANDLE
        );
        for (ctx, data) in [(plain, plain_data), (preview, preview_data)] {
            a30_context_release(ctx);
            a30_data_release(data);
        }
        assert_eq!(a30_key_would_handle(preview, 65, 0, 0).status, BAD_HANDLE);
    }
    #[test]
    fn abi_layout() {
        assert_eq!(std::mem::size_of::<Reply>(), 16);
        assert_eq!(std::mem::align_of::<Reply>(), 8);
        assert_eq!(std::mem::size_of::<Info>(), 36);
    }
    #[test]
    fn personal_book_atomic_replacement_invalid_data_and_pending_input() {
        let set = |text: &str| {
            // SAFETY: the string owns its declared bytes throughout the call.
            unsafe { a30_personal_phrases_set(text.as_ptr(), text.len() as u64) }
        };
        assert_eq!(set("").status, OK);
        let data = data();
        let a = a30_context_create(data).value;
        let b = a30_context_create(data).value;
        assert_eq!(set("aaaa\t個人舊詞\n").value, 1);
        let k = key(a, b'a');
        a30_result_release(k);
        assert_eq!(set("aaaa\t個人新詞\n").status, OK);
        assert_eq!(set("aaaaa\t錯誤\n").status, BAD_DATA);
        assert_eq!(set("aaaa\t重複\naaaa\t重複\n").status, BAD_DATA);
        for (ctx, keys, expected) in [(a, "aaa'", "個人舊詞"), (b, "aaaa'", "個人新詞")] {
            let mut last = 0;
            for byte in keys.bytes() {
                if last != 0 {
                    a30_result_release(last);
                }
                last = key(ctx, byte);
            }
            assert!(
                text(last, 1) == expected || text(last, 2).starts_with(&format!("1.{expected} "))
            );
            a30_result_release(last);
        }
        // SAFETY: null is explicitly accepted only for an empty replacement.
        assert_eq!(
            unsafe { a30_personal_phrases_set(std::ptr::null(), 1) }.status,
            INVALID_ARGUMENT
        );
        assert_eq!(
            unsafe { a30_personal_phrases_set(std::ptr::null(), 0) }.status,
            OK
        );
        assert_eq!(a30_context_release(a).status, OK);
        assert_eq!(a30_context_release(b).status, OK);
        assert_eq!(a30_data_release(data).status, OK);
    }

    #[test]
    fn phrase_suggestions_have_owned_results_and_validated_handles() {
        let project = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        let root = project.join("_tmp/ime/rust/personal-bridge-tests");
        std::fs::create_dir_all(root.join("Array")).unwrap();
        for name in [
            "array30.cin",
            "array-shortcode.cin",
            "array-special.cin",
            "array-phrase.cin",
        ] {
            std::fs::copy(
                project.join("ime/DataTables").join(name),
                root.join("Array").join(name),
            )
            .unwrap();
        }
        let path = root.to_str().unwrap();
        // SAFETY: path and phrase buffers remain alive for every call below.
        unsafe {
            let handle = a30_phrase_suggester_create(path.as_ptr(), path.len() as u64);
            assert_eq!(handle.status, OK);
            let phrase = "台灣";
            let result = a30_phrase_suggest(handle.value, phrase.as_ptr(), phrase.len() as u64);
            assert_eq!(result.status, OK);
            assert_eq!(a30_phrase_suggester_release(handle.value).status, OK);
            assert!(text(result.value, 0).contains("existing\tx;cg\t"));
            assert_eq!(a30_result_release(result.value).status, OK);
            assert_eq!(
                a30_phrase_suggester_release(handle.value).status,
                BAD_HANDLE
            );
            assert_eq!(
                a30_phrase_suggest(handle.value, phrase.as_ptr(), phrase.len() as u64).status,
                BAD_HANDLE
            );
            assert_eq!(
                a30_phrase_suggest(0, std::ptr::null(), 0).status,
                INVALID_ARGUMENT
            );
            assert_eq!(
                a30_phrase_suggester_create(std::ptr::null(), 1).status,
                INVALID_ARGUMENT
            );
        }
    }
    #[test]
    fn symbol_menu_query_is_read_only_and_context_local() {
        let data = data();
        let first = a30_context_create(data).value;
        let second = a30_context_create(data).value;
        assert_eq!(a30_context_is_symbol_menu(0).status, BAD_HANDLE);
        assert_eq!(a30_context_is_symbol_menu(first).value, 0);
        assert_eq!(a30_punctuation_settings_set(data, 1, 1).status, OK);
        let menu = key(first, b'`');
        for _ in 0..3 {
            assert_eq!(a30_context_is_symbol_menu(first).value, 1);
            assert_eq!(a30_context_is_symbol_menu(second).value, 0);
        }
        let selected = key(first, b'0');
        assert_eq!(text(selected, 1), "）");
        assert_eq!(a30_context_is_symbol_menu(first).value, 0);
        a30_result_release(menu);
        a30_result_release(selected);
        let reopened = key(first, b'`');
        a30_result_release(reopened);
        a30_context_reset(first);
        assert_eq!(a30_context_is_symbol_menu(first).value, 0);
        let regular = key(first, b'h');
        assert_eq!(a30_context_is_symbol_menu(first).value, 0);
        a30_result_release(regular);
        a30_context_release(first);
        assert_eq!(a30_context_is_symbol_menu(first).status, BAD_HANDLE);
        a30_context_release(second);
        a30_data_release(data);
    }
    #[test]
    fn punctuation_settings_are_opt_in_shared_and_independent_of_legacy_settings() {
        let data = data();
        let ctx = a30_context_create(data).value;
        let original = key(ctx, b'`');
        assert_eq!(text(original, 1), "`");
        a30_result_release(original);
        assert_eq!(
            a30_punctuation_settings_set(data, 2, 1).status,
            INVALID_ARGUMENT
        );
        assert_eq!(a30_punctuation_settings_set(0, 1, 1).status, BAD_HANDLE);
        assert_eq!(a30_punctuation_settings_set(data, 1, 1).status, OK);
        assert_eq!(a30_settings_set(data, 0, 1).status, OK);
        let menu = key(ctx, b'`');
        assert_eq!(a30_result_info(menu).sends, 0);
        assert_eq!(a30_result_info(menu).composing, 0);
        assert_eq!(text(menu, 0), "符號");
        assert!(text(menu, 2).starts_with("1.， 2.。 3.、"));
        let selected = key(ctx, b'3');
        assert_eq!(text(selected, 1), "、");
        assert_eq!(a30_result_info(selected).sends, 1);
        assert_eq!(a30_settings_get(data).value, 2);
        a30_result_release(menu);
        a30_result_release(selected);
        assert_eq!(a30_punctuation_settings_set(data, 1, 0).status, OK);
        let ascii = a30_key(ctx, b'<' as u32, 1).value;
        assert_eq!(text(ascii, 1), "<");
        a30_result_release(ascii);
        a30_context_release(ctx);
        a30_data_release(data);
    }
    #[test]
    fn ownership_release_and_context_isolation() {
        let data = data();
        let a = a30_context_create(data).value;
        let b = a30_context_create(data).value;
        let first = key(a, b'h');
        let other = key(b, b'm');
        assert_eq!(text(first, 0), "6-");
        assert_eq!(text(other, 0), "7⇣");
        assert_eq!(a30_data_release(data).status, OK);
        let commit = key(a, b'2');
        assert_eq!(text(commit, 1), "病");
        assert_eq!(a30_context_release(a).status, OK);
        assert_eq!(a30_context_release(b).status, OK);
        assert_eq!(text(first, 0), "6-");
        assert_eq!(text(commit, 1), "病");
        for handle in [first, other, commit] {
            assert_eq!(a30_result_release(handle).status, OK);
            assert_eq!(a30_result_release(handle).status, BAD_HANDLE);
        }
        assert_eq!(a30_context_release(a).status, BAD_HANDLE);
    }
    #[test]
    fn invalid_arguments_and_thread_confinement() {
        // SAFETY: invalid null and oversize arguments are rejected without dereferencing.
        assert_eq!(
            unsafe { a30_data_create(std::ptr::null(), 1) }.status,
            INVALID_ARGUMENT
        );
        assert_eq!(
            unsafe { a30_data_create(b"x".as_ptr(), 4097) }.status,
            INVALID_ARGUMENT
        );
        let data = data();
        let ctx = a30_context_create(data).value;
        assert_eq!(a30_key(ctx, 128, 0).status, INVALID_ARGUMENT);
        assert_eq!(a30_key(ctx, 97, 64).status, INVALID_ARGUMENT);
        assert_eq!(a30_settings_set(data, 2, 0).status, INVALID_ARGUMENT);
        assert_eq!(
            std::thread::spawn(move || a30_key(ctx, 97, 0).status)
                .join()
                .unwrap(),
            BAD_HANDLE
        );
        a30_context_release(ctx);
        a30_data_release(data);
    }
    #[test]
    fn copied_results_are_bounded_and_effects_are_drained() {
        let data = data();
        let ctx = a30_context_create(data).value;
        let first = key(ctx, b'h');
        let mut byte = [42];
        // SAFETY: one writable byte; insufficient capacity must not modify it.
        let short = unsafe { a30_result_copy(first, 0, byte.as_mut_ptr(), 1) };
        assert_eq!(short.status, BUFFER_TOO_SMALL);
        assert_eq!(byte, [42]);
        a30_result_release(first);
        let commit = key(ctx, b'2');
        assert_eq!(text(commit, 1), "病");
        let next = key(ctx, b'h');
        assert!(text(next, 1).is_empty());
        a30_result_release(commit);
        a30_result_release(next);
        a30_context_release(ctx);
        a30_data_release(data);
    }
    #[test]
    fn candidate_snapshot_is_owned_and_bounded() {
        let data = data();
        let ctx = a30_context_create(data).value;
        for code in b"pjki" {
            let result = key(ctx, *code);
            a30_result_release(result);
        }
        let result = key(ctx, b' ');
        assert!(a30_result_candidate_meta(result, 0).value >= 6);
        assert_eq!(a30_result_candidate_meta(result, 1).value, 0);
        assert_eq!(a30_result_candidate_key(result, 4).value, u64::from(b'5'));
        a30_context_release(ctx);
        a30_data_release(data);
        let mut buffer = [42; 4];
        // SAFETY: both calls receive valid writable storage; short copies must be atomic.
        unsafe {
            let size = a30_result_candidate_copy(result, 4, std::ptr::null_mut(), 0);
            assert_eq!((size.status, size.value), (BUFFER_TOO_SMALL, 4));
            assert_eq!(
                a30_result_candidate_copy(result, 4, buffer.as_mut_ptr(), 3).status,
                BUFFER_TOO_SMALL
            );
            assert_eq!(buffer, [42; 4]);
            assert_eq!(
                a30_result_candidate_copy(result, 4, buffer.as_mut_ptr(), 4).status,
                OK
            );
            assert_eq!(std::str::from_utf8(&buffer).unwrap(), "𫠞");
            assert_eq!(
                a30_result_candidate_copy(result, u32::MAX, std::ptr::null_mut(), 0).status,
                INVALID_ARGUMENT
            );
        }
        assert_eq!(
            a30_result_candidate_meta(result, 3).status,
            INVALID_ARGUMENT
        );
        assert_eq!(
            a30_result_candidate_key(result, 10).status,
            INVALID_ARGUMENT
        );
        a30_result_release(result);
        assert_eq!(a30_result_candidate_meta(result, 0).status, BAD_HANDLE);
    }
    #[cfg(feature = "test-hooks")]
    #[test]
    fn panic_faults_only_one_context_and_requires_explicit_reset() {
        let data = data();
        let ctx = a30_context_create(data).value;
        let other = a30_context_create(data).value;
        assert_eq!(a30_test_panic(ctx).status, PANIC);
        assert_eq!(a30_key(ctx, 104, 0).status, FAULTED);
        let result = key(other, b'h');
        a30_result_release(result);
        assert_eq!(a30_context_reset(ctx).status, OK);
        let result = key(ctx, b'h');
        assert_eq!(text(result, 0), "6-");
        a30_result_release(result);
        a30_context_release(ctx);
        a30_context_release(other);
        a30_data_release(data);
    }
}
