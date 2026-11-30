//! Pure Array30 input state machine. Platform integration remains outside this crate.
//! Compatibility source: LegacyOVIMArray, ArrayKeySequence and OVCandidateList.
//! Their BSD-3-Clause notice is preserved in THIRD_PARTY_NOTICES.md.
use crate::phrases::PhraseBook;
use crate::{Error, Mode, OwnedCandidates, Table};
use std::{
    collections::{HashMap, HashSet},
    fmt::Write,
    path::Path,
    sync::{Arc, OnceLock},
};

pub const ESC: u8 = 27;
pub const BACKSPACE: u8 = 8;
pub const DELETE: u8 = 127;
pub const LEFT: u8 = 28;
pub const RIGHT: u8 = 29;
pub const UP: u8 = 30;
pub const DOWN: u8 = 31;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Settings {
    pub special_hint: bool,
    pub force_special: bool,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            special_hint: true,
            force_special: false,
        }
    }
}

/// Opt-in features keep the original engine and ABI clients compatible.
#[derive(Clone, Copy, Debug, Default)]
pub struct PunctuationSettings {
    pub symbol_menu: bool,
    pub direct: bool,
}

/// Input from the host after key translation. Codes are legacy ASCII/control codes.
#[derive(Clone, Copy, Debug)]
pub struct Key {
    pub code: u8,
    pub shift: bool,
    pub caps: bool,
    pub control: bool,
    pub alt: bool,
    pub num: bool,
}
impl Key {
    pub fn new(code: u8) -> Result<Self, Error> {
        if code > 127 {
            return Err(Error::new(
                None,
                "key code must be ASCII or a documented control code",
            ));
        }
        Ok(Self {
            code,
            shift: false,
            caps: false,
            control: false,
            alt: false,
            num: false,
        })
    }
}

/// Immutable data can be shared by independent input contexts. Settings are explicit.
pub struct Data {
    tables: [Table; 4],
    keynames: [String; 128],
    selection: Vec<u8>,
    special: HashMap<String, String>,
    symbols: OnceLock<Vec<String>>,
}
impl Data {
    pub fn load(directory: impl AsRef<Path>) -> Result<Self, Error> {
        Self::load_with_hidden_symbols(directory, &HashSet::new())
    }
    pub fn load_with_hidden_symbols(
        directory: impl AsRef<Path>,
        hidden: &HashSet<String>,
    ) -> Result<Self, Error> {
        let directory = directory.as_ref();
        Self::from_tables([
            Table::load_general(directory.join("array30.cin"), hidden)?,
            Table::load(directory.join("array-shortcode.cin"))?,
            Table::load(directory.join("array-special.cin"))?,
            Table::load(directory.join("array-phrase.cin"))?,
        ])
    }
    fn from_tables(tables: [Table; 4]) -> Result<Self, Error> {
        let mut keynames: [String; 128] = std::array::from_fn(|_| String::new());
        for (key, value) in tables[0].keynames() {
            if key.len() == 1 {
                keynames[key.as_bytes()[0] as usize] = value.to_owned();
            }
        }
        let selection = tables[0]
            .property("selkey")
            .filter(|s| !s.is_empty())
            .unwrap_or("123456789")
            .as_bytes()
            .to_vec();
        if selection.len() > 10
            || !selection.iter().all(u8::is_ascii_digit)
            || selection
                .iter()
                .enumerate()
                .any(|(i, key)| selection[..i].contains(key))
        {
            return Err(Error::new(None, "invalid selection keys"));
        }
        let mut special = HashMap::new();
        // Sorted-key/source-order first match is exactly the legacy reverse lookup.
        for (key, value) in tables[2].entries() {
            special
                .entry(value.to_owned())
                .or_insert_with(|| key.to_owned());
        }
        Ok(Self {
            tables,
            keynames,
            selection,
            special,
            symbols: OnceLock::new(),
        })
    }
    pub fn row_counts(&self) -> [usize; 4] {
        self.tables.each_ref().map(Table::len)
    }
    fn keyname(&self, key: u8) -> &str {
        &self.keynames[key as usize]
    }
    fn symbols(&self) -> &[String] {
        self.symbols.get_or_init(|| {
            let source: Vec<_> = self.tables[0]
                .entries()
                .filter(|(key, _)| {
                    let bytes = key.as_bytes();
                    (bytes.len() == 2 && bytes[0] == b'w'
                        || bytes.len() == 3 && bytes.starts_with(b"hg"))
                        && bytes.last().is_some_and(u8::is_ascii_digit)
                })
                .map(|(_, value)| value)
                .collect();
            let mut seen = HashSet::new();
            ["，", "。", "、", "？", "！", "：", "「", "」", "（", "）"]
                .into_iter()
                .filter(|value| source.contains(value))
                .chain(source.iter().copied())
                .filter(|value| seen.insert(*value))
                .map(str::to_owned)
                .collect()
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn table(rows: &str, selection: &str) -> Table {
        Table::parse(format!("%selkey {selection}\n%keyname begin\na 1-\nb 5↓\nh 6-\nz 1↓\n* *\n? ?\n%keyname end\n%chardef begin\n{rows}%chardef end\n").into_bytes()).unwrap()
    }
    fn data() -> Data {
        Data::from_tables([
            table("a 一\nab 一\nh 方\nz 一\n", "1234567890"),
            table("a 一\nh 方\n", "1234567890"),
            table("z 一\n", "1234567890"),
            table("ab 一方\n", "1234567890"),
        ])
        .unwrap()
    }
    fn type_keys(context: &mut Context, data: &Data, settings: &mut Settings, keys: &str) {
        for code in keys.bytes() {
            assert!(
                context
                    .handle_key(data, settings, Key::new(code).unwrap())
                    .unwrap()
            );
        }
    }
    #[test]
    fn personal_edits_wait_for_composition_and_do_not_change_character_input() {
        let data = data();
        let old = Arc::new(PhraseBook::parse("ab\t個人舊詞\n").unwrap());
        let new = Arc::new(PhraseBook::parse("ab\t個人新詞\n").unwrap());
        let mut context = Context::new();
        let mut settings = Settings::default();
        context.update_personal_phrases(old);
        type_keys(&mut context, &data, &mut settings, "a");
        context.update_personal_phrases(Arc::clone(&new));
        type_keys(&mut context, &data, &mut settings, "b'");
        assert_eq!(context.view.candidates, "1.個人舊詞 2.一方 (1/1)");
        type_keys(&mut context, &data, &mut settings, "1");
        assert_eq!(context.drain_effects().0, "個人舊詞");
        type_keys(&mut context, &data, &mut settings, "ab'");
        assert_eq!(context.view.candidates, "1.個人新詞 2.一方 (1/1)");
        context.update_personal_phrases(Arc::default());
        type_keys(&mut context, &data, &mut settings, "\u{1b}ab'");
        assert_eq!(context.drain_effects().0, "一方");
        context.update_personal_phrases(new);
        type_keys(&mut context, &data, &mut settings, "ab ");
        assert_eq!(context.drain_effects().0, "一");
        type_keys(&mut context, &data, &mut settings, "a1");
        assert_eq!(context.drain_effects().0, "一");
    }

    #[test]
    fn personal_pages_keep_snapshot_and_independent_contexts_reload_when_idle() {
        let data = data();
        let text: String = (0..12).map(|n| format!("ab\t個人詞{n}\n")).collect();
        let book = Arc::new(PhraseBook::parse(&text).unwrap());
        let mut a = Context::new();
        let mut b = Context::new();
        let mut settings = Settings::default();
        a.update_personal_phrases(Arc::clone(&book));
        b.update_personal_phrases(book);
        type_keys(&mut a, &data, &mut settings, "ab'");
        a.update_personal_phrases(Arc::default());
        b.update_personal_phrases(Arc::default());
        type_keys(&mut a, &data, &mut settings, " ");
        assert_eq!(a.view.candidates, "1.個人詞10 2.個人詞11 3.一方 (2/2)");
        type_keys(&mut b, &data, &mut settings, "ab'");
        assert_eq!(b.drain_effects().0, "一方");
        type_keys(&mut a, &data, &mut settings, "2");
        assert_eq!(a.drain_effects().0, "個人詞11");
        type_keys(&mut a, &data, &mut settings, "ab'");
        assert_eq!(a.drain_effects().0, "一方");
    }

    #[test]
    fn identical_builtin_phrase_is_single_and_returns_after_personal_deletion() {
        let data = data();
        let mut context = Context::new();
        let mut settings = Settings::default();
        context.update_personal_phrases(Arc::new(PhraseBook::parse("ab\t一方\n").unwrap()));
        type_keys(&mut context, &data, &mut settings, "ab'");
        assert_eq!(context.drain_effects().0, "一方");
        assert!(!context.view.visible);
        context.update_personal_phrases(Arc::default());
        type_keys(&mut context, &data, &mut settings, "ab'");
        assert_eq!(context.drain_effects().0, "一方");
    }
    #[test]
    fn unique_wildcard_needs_no_candidate_metadata() {
        let data = data();
        for stale in [false, true] {
            let mut context = Context::new();
            if stale {
                context.prepared = true;
                context.count = 40;
                context.position = 30;
            }
            type_keys(&mut context, &data, &mut Settings::default(), "*b ");
            assert_eq!(context.view.committed, "一");
            assert_eq!(context.view.sends, 1);
            assert_eq!(context.state(), State::First);
            assert!(!context.view.visible);
        }
    }
    #[test]
    fn contexts_share_data_and_explicit_settings_but_not_composition() {
        let data = data();
        let mut settings = Settings::default();
        let (mut a, mut b) = (Context::new(), Context::new());
        type_keys(&mut a, &data, &mut settings, "h");
        type_keys(&mut b, &data, &mut settings, "a");
        settings.force_special = true;
        type_keys(&mut b, &data, &mut settings, "1");
        assert!(b.view.committed.is_empty());
        assert_eq!(b.view.beeps, 1);
        assert_eq!(b.view.notification, "一: 1↓");
        assert_eq!(a.view.pending, "6-");
        type_keys(&mut a, &data, &mut settings, "1");
        assert_eq!(a.view.committed, "方");
        assert!(b.sequence().is_empty());
    }
    #[test]
    fn invalid_key_is_rejected_without_state_change_and_uppercase_matches_legacy() {
        assert!(Key::new(255).is_err());
        let data = data();
        let mut c = Context::new();
        let mut s = Settings::default();
        type_keys(&mut c, &data, &mut s, "A");
        assert_eq!(c.view.committed, "a");
        type_keys(&mut c, &data, &mut s, "hA");
        assert_eq!(c.sequence(), "h");
        assert_eq!(c.view.beeps, 1);
        let mut invalid = Key::new(b'h').unwrap();
        invalid.code = 255;
        assert!(c.handle_key(&data, &mut s, invalid).is_err());
        assert_eq!(c.sequence(), "h");
        assert_eq!(c.view.beeps, 1);
    }
    #[test]
    fn rejects_invalid_selection_metadata() {
        for selection in ["00", "abcdef", "12345678900"] {
            assert!(
                Data::from_tables(std::array::from_fn(|_| table("a 一\n", selection))).is_err()
            );
        }
        let data = Data::from_tables(std::array::from_fn(|_| table("a 一\n", ""))).unwrap();
        assert_eq!(data.selection, b"123456789");
    }
    #[test]
    fn draining_delivery_preserves_composition_and_does_not_duplicate_output() {
        let data = data();
        let mut c = Context::new();
        let mut s = Settings::default();
        type_keys(&mut c, &data, &mut s, "h1a");
        let pending = c.view.pending.clone();
        let candidates = c.view.candidates.clone();
        assert_eq!(c.drain_effects(), ("方".into(), "".into(), 0, 1, 0));
        assert_eq!(c.drain_effects(), ("".into(), "".into(), 0, 0, 0));
        assert_eq!(c.view.pending, pending);
        assert_eq!(c.view.candidates, candidates);
        type_keys(&mut c, &data, &mut s, "1");
        assert_eq!(c.view.committed, "一");
    }
    #[test]
    fn owned_context_results_survive_data_drop() {
        let mut c = Context::new();
        {
            let data = data();
            type_keys(&mut c, &data, &mut Settings::default(), "a");
        }
        assert_eq!(c.candidates.get(0), Some(("a", "一")));
        assert_eq!(c.view.candidates, "1.一 (1/1)");
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum State {
    First,
    Second,
    Further,
    Candidates,
    Symbols,
}

/// Observable host state. `committed` and counters may be drained between events.
/// Keeping this bounded is the host's responsibility; benchmark cases reset it.
#[derive(Default, Debug, Clone)]
pub struct View {
    pub pending: String,
    pub committed: String,
    pub candidates: String,
    pub visible: bool,
    pub notification: String,
    pub beeps: u64,
    pub sends: u64,
    pub notices: u64,
}

#[derive(Clone)]
pub struct Context {
    personal: Arc<PhraseBook>,
    next_personal: Option<Arc<PhraseBook>>,
    sequence: String,
    state: State,
    candidates: OwnedCandidates,
    on_duty: bool,
    position: usize,
    count: usize,
    prepared: bool,
    pub view: View,
}
/// Owned candidate data for native hosts; no parsing of display strings is needed.
#[derive(Default)]
pub struct CandidatePage {
    pub items: Vec<String>,
    pub selection_keys: Vec<u8>,
    pub page_start: usize,
}
impl Default for Context {
    fn default() -> Self {
        Self::new()
    }
}
impl Context {
    pub fn new() -> Self {
        Self {
            personal: Arc::default(),
            next_personal: None,
            sequence: String::with_capacity(5),
            state: State::First,
            candidates: OwnedCandidates::default(),
            on_duty: false,
            position: 0,
            count: 0,
            prepared: false,
            view: View::default(),
        }
    }
    pub fn state(&self) -> State {
        self.state
    }
    pub fn sequence(&self) -> &str {
        &self.sequence
    }
    pub fn is_composing(&self) -> bool {
        self.state == State::Candidates
    }
    pub fn candidate_page(&self, data: &Data) -> CandidatePage {
        if !self.view.visible {
            return CandidatePage::default();
        }
        if self.state == State::Symbols {
            CandidatePage {
                items: data.symbols().to_vec(),
                selection_keys: b"1234567890".to_vec(),
                page_start: self.position,
            }
        } else {
            CandidatePage {
                items: self
                    .candidates
                    .iter()
                    .map(|(_, value)| value.to_owned())
                    .collect(),
                selection_keys: data.selection.clone(),
                page_start: self.position,
            }
        }
    }
    /// Preserve one immutable book throughout a composition, including paging.
    /// A saved update becomes visible after completion/cancellation, never midway.
    pub fn update_personal_phrases(&mut self, book: Arc<PhraseBook>) {
        if Arc::ptr_eq(&self.personal, &book) {
            self.next_personal = None;
        } else if self.sequence.is_empty() && self.state == State::First {
            self.personal = book;
            self.next_personal = None;
        } else {
            self.next_personal = Some(book);
        }
    }
    /// Matches legacy startSession/stopSession's core clear. The host clears UI separately.
    pub fn clear_state(&mut self) {
        self.sequence.clear();
        self.state = State::First;
        if let Some(book) = self.next_personal.take() {
            self.personal = book;
        }
    }
    fn apply_pending_personal(&mut self) {
        if self.sequence.is_empty()
            && self.state == State::First
            && let Some(book) = self.next_personal.take()
        {
            self.personal = book;
        }
    }
    /// Test/host reset: clear core composition and all external view/effect fields.
    pub fn reset(&mut self) {
        self.clear_state();
        self.view.pending.clear();
        self.view.committed.clear();
        self.view.candidates.clear();
        self.view.visible = false;
        self.view.notification.clear();
        self.view.beeps = 0;
        self.view.sends = 0;
        self.view.notices = 0;
    }
    /// Drain only delivery effects, leaving composition and candidates intact.
    pub fn drain_effects(&mut self) -> (String, String, u64, u64, u64) {
        (
            std::mem::take(&mut self.view.committed),
            std::mem::take(&mut self.view.notification),
            std::mem::take(&mut self.view.beeps),
            std::mem::take(&mut self.view.sends),
            std::mem::take(&mut self.view.notices),
        )
    }
    fn wildcard(&self) -> bool {
        self.sequence.bytes().any(|b| b == b'*' || b == b'?')
    }
    fn symbol_prefix(&self) -> bool {
        self.sequence == "w" || self.sequence == "hg"
    }
    fn symbol_sequence(&self) -> bool {
        (self.sequence.len() == 2 && self.sequence.starts_with('w')
            || self.sequence.len() == 3 && self.sequence.starts_with("hg"))
            && self
                .sequence
                .as_bytes()
                .last()
                .is_some_and(u8::is_ascii_digit)
    }
    fn notify(&mut self, text: &str) {
        self.view.notification.clear();
        self.view.notification.push_str(text);
        self.view.notices += 1;
    }
    fn update_display(&mut self, data: &Data) {
        self.view.pending.clear();
        for byte in self.sequence.bytes() {
            self.view.pending.push_str(data.keyname(byte));
        }
    }
    fn clear_candidates(&mut self) {
        self.on_duty = false;
        self.view.visible = false;
        self.view.candidates.clear();
    }
    fn clear_all(&mut self) {
        self.clear_candidates();
        self.view.pending.clear();
        self.sequence.clear();
    }
    fn render_candidates(&mut self, data: &Data) {
        self.view.candidates.clear();
        let per_page = data.selection.len();
        for index in self.position..(self.position + per_page).min(self.count) {
            if let Some((_, value)) = self.candidates.get(index) {
                self.view
                    .candidates
                    .push(char::from(data.selection[index - self.position]));
                self.view.candidates.push('.');
                self.view.candidates.push_str(value);
                self.view.candidates.push(' ');
            }
        }
        write!(
            self.view.candidates,
            "({}/{})",
            self.position / per_page + 1,
            self.count.div_ceil(per_page)
        )
        .expect("writing a String");
    }
    fn update_candidates(&mut self, data: &Data, table: usize) -> Result<(), Error> {
        self.candidates = self.query_candidates(data, table)?;
        if self.candidates.is_empty() {
            self.clear_candidates();
        } else {
            self.count = self.candidates.len();
            self.position = 0;
            self.on_duty = true;
            self.prepared = true;
            self.render_candidates(data);
            self.view.visible = true;
        }
        Ok(())
    }
    fn select(&mut self, data: &Data, code: u8) -> Option<String> {
        let offset = data.selection.iter().position(|k| *k == code)?;
        let index = self.position + offset;
        if !self.prepared || index >= self.count {
            return None;
        }
        let value = self.candidates.get(index)?.1.to_owned();
        self.on_duty = false;
        Some(value)
    }
    fn send_and_reset(&mut self, data: &Data, settings: &Settings, value: &str) {
        if value == "⎔" {
            self.clear_all();
            self.state = State::First;
            self.notify("無此字");
            return;
        }
        let hint = if settings.special_hint || settings.force_special {
            data.special
                .get(value)
                .filter(|key| !self.sequence.starts_with(key.as_str()))
        } else {
            None
        };
        self.view.pending.clear();
        if settings.force_special && hint.is_some() {
            self.view.beeps += 1;
        } else {
            self.view.committed.push_str(value);
            self.view.sends += 1;
        }
        if let Some(key) = hint {
            let mut notice = format!("{value}: ");
            for byte in key.bytes() {
                notice.push_str(data.keyname(byte));
            }
            self.notify(&notice);
        }
        self.clear_candidates();
        self.clear_state();
    }
    fn commit_sequence(
        &mut self,
        data: &Data,
        settings: &Settings,
        table: usize,
        error: &str,
    ) -> Result<(), Error> {
        if !self.sequence.is_empty() && self.sequence.bytes().all(|b| b == b'?' || b == b'*') {
            self.clear_all();
            self.state = State::First;
            return Ok(());
        }
        self.candidates = self.query_candidates(data, table)?;
        match self.candidates.len() {
            0 => {
                self.clear_all();
                self.state = State::First;
                self.notify(error);
            }
            1 => {
                // The C++ path can consult uninitialized/stale candidate metadata here.
                // A unique result is deterministic even when no preview was prepared.
                let value = self.candidates.get(0).expect("one candidate").1.to_owned();
                self.send_and_reset(data, settings, &value);
            }
            _ => {
                self.update_candidates(data, table)?;
                if let Some(value) = self.select(data, data.selection[0]) {
                    self.view.pending = value;
                }
                self.state = State::Candidates;
            }
        }
        Ok(())
    }
    fn query_candidates(&self, data: &Data, table: usize) -> Result<OwnedCandidates, Error> {
        let builtin = data.tables[table].query_owned(&self.sequence, Mode::Wildcard)?;
        Ok(if table == 3 {
            self.personal.merge(&self.sequence, builtin)
        } else {
            builtin
        })
    }
    fn dispatch(&mut self, data: &Data, settings: &Settings) -> Result<(), Error> {
        match self.state {
            State::First if self.sequence.len() == 1 => {
                if !self.wildcard() {
                    self.update_candidates(data, 1)?;
                }
                if self.sequence == "t" {
                    self.view.pending.clear();
                    self.view.pending.push('的');
                }
                if !data.keyname(self.sequence.as_bytes()[0]).is_empty() {
                    self.state = State::Second;
                }
            }
            State::Second if self.sequence.len() == 2 => {
                if self.symbol_sequence() {
                    self.commit_sequence(data, settings, 0, "無此字")?;
                } else {
                    if !self.wildcard() {
                        self.update_candidates(data, 1)?;
                    }
                    if !data.keyname(self.sequence.as_bytes()[1]).is_empty() {
                        self.state = State::Further;
                    }
                }
            }
            State::Further => {
                if self.symbol_sequence() {
                    self.commit_sequence(data, settings, 0, "無此字")?;
                } else if self.sequence.len() >= 3 && !self.wildcard() {
                    self.update_candidates(data, 0)?;
                }
            }
            _ => {}
        }
        Ok(())
    }
    fn emit_symbol(&mut self, value: &str) {
        self.clear_all();
        self.clear_state();
        self.view.committed.push_str(value);
        self.view.sends += 1;
    }
    fn render_symbols(&mut self, data: &Data) {
        let symbols = data.symbols();
        self.view.candidates.clear();
        for (slot, value) in symbols.iter().skip(self.position).take(10).enumerate() {
            write!(self.view.candidates, "{}.{} ", (slot + 1) % 10, value).expect("String");
        }
        write!(
            self.view.candidates,
            "({}/{})",
            self.position / 10 + 1,
            symbols.len().div_ceil(10)
        )
        .expect("String");
        // Reading text is never committed on focus loss; no candidate is preselected.
        self.view.pending = "符號".into();
        self.view.visible = true;
    }
    /// The native host supplies independent left/right Shift bits for this event.
    /// Caps and shortcut modifiers retain their existing paths. Unknown side is lowercase.
    pub fn handle_key_with_shift(
        &mut self,
        data: &Data,
        settings: &mut Settings,
        key: Key,
        punctuation: PunctuationSettings,
        side: u8,
    ) -> Result<bool, Error> {
        if side > 3 {
            return Err(Error::new(None, "invalid Shift side"));
        }
        if key.shift
            && key.code.is_ascii_alphabetic()
            && !key.caps
            && !key.control
            && !key.alt
            && !key.num
            && self.state != State::Symbols
        {
            self.apply_pending_personal();
            if !self.sequence.is_empty() || self.state == State::Candidates {
                self.notify("請先完成輸入，或按 Esc 取消，再輸入英文。");
            } else {
                let letter = if side & 2 != 0 {
                    key.code.to_ascii_uppercase()
                } else {
                    key.code.to_ascii_lowercase()
                };
                self.emit_symbol(&char::from(letter).to_string());
            }
            return Ok(true);
        }
        self.handle_key_with_punctuation(data, settings, key, punctuation)
    }
    pub fn handle_key_with_punctuation(
        &mut self,
        data: &Data,
        settings: &mut Settings,
        key: Key,
        punctuation: PunctuationSettings,
    ) -> Result<bool, Error> {
        if key.code > 127 {
            return Err(Error::new(None, "key code exceeds ASCII range"));
        }
        // Modifier shortcuts do not select a candidate or activate either new feature.
        if key.control || key.alt || key.num || key.caps {
            if self.state == State::Symbols {
                return Ok(false);
            }
            if matches!(key.code, b'*' | b'?') {
                if key.control || key.alt {
                    return Ok(false);
                }
                if !self.sequence.is_empty() || self.state == State::Candidates {
                    self.notify("請先完成輸入，或按 Esc 取消，再輸入標點或開啟符號表。");
                    return Ok(true);
                }
            }
            return self.handle_key(data, settings, key);
        }
        let code = key.code;
        let backtick = punctuation.symbol_menu && !key.shift && code == b'`';
        let direct = if punctuation.direct {
            match (code, key.shift) {
                (b'<', true) => Some("，"),
                (b'>', true) => Some("。"),
                (b':', true) => Some("："),
                (b'[', false) => Some("「"),
                (b']', false) => Some("」"),
                (b'{', true) => Some("『"),
                (b'}', true) => Some("』"),
                (b'(', true) => Some("（"),
                (b')', true) => Some("）"),
                (b'!', true) => Some("！"),
                (b'?', true) => Some("？"),
                (b'*', true) => Some("＊"),
                (b'#', true) => Some("＃"),
                (b'$', true) => Some("＄"),
                (b'%', true) => Some("％"),
                _ => None,
            }
        } else {
            None
        }
        // Ordinary input no longer enters wildcard lookup, even when direct
        // Chinese punctuation is disabled or a layout supplies an unshifted key.
        .or(match code {
            b'*' => Some("*"),
            b'?' => Some("?"),
            _ => None,
        });
        if self.state == State::Symbols {
            match code {
                ESC | BACKSPACE | DELETE => {
                    self.clear_all();
                    self.clear_state();
                }
                b'`' if backtick => self.emit_symbol("`"),
                RIGHT | DOWN | b' ' if !key.shift => {
                    self.position = if self.position + 10 >= data.symbols().len() {
                        0
                    } else {
                        self.position + 10
                    };
                    self.render_symbols(data);
                }
                LEFT | UP if !key.shift => {
                    self.position = self.position.saturating_sub(10);
                    self.render_symbols(data);
                }
                b'0'..=b'9' | 13 if !key.shift => {
                    let slot = if code == 13 {
                        0
                    } else {
                        ((code - b'0') as usize + 9) % 10
                    };
                    if let Some(value) = data.symbols().get(self.position + slot) {
                        self.emit_symbol(value);
                    } else {
                        self.notify("此位置沒有符號，請選其他位置或翻頁。");
                    }
                }
                _ => self.notify("請先選取符號，或按 Esc 取消。"),
            }
            return Ok(true);
        }
        if backtick || direct.is_some() {
            if !self.sequence.is_empty() || self.state == State::Candidates {
                self.notify("請先完成輸入，或按 Esc 取消，再輸入標點或開啟符號表。");
            } else if let Some(value) = direct {
                self.emit_symbol(value);
            } else if data.symbols().is_empty() {
                self.notify("符號表沒有資料。");
            } else {
                self.state = State::Symbols;
                self.position = 0;
                self.render_symbols(data);
            }
            return Ok(true);
        }
        self.handle_key(data, settings, key)
    }
    /// Retained legacy engine for source comparisons. Product input uses
    /// `handle_key_with_punctuation`, which retires wildcard key entry.
    pub fn handle_key(
        &mut self,
        data: &Data,
        settings: &mut Settings,
        key: Key,
    ) -> Result<bool, Error> {
        self.apply_pending_personal();
        let code = key.code;
        if code > 127 {
            return Err(Error::new(None, "key code exceeds ASCII range"));
        }
        let printable = (32..=126).contains(&code);
        let valid =
            !data.keyname(code).is_empty() || (code.is_ascii_digit() && self.symbol_prefix());
        if self.sequence.is_empty() && (!printable || key.control || key.alt || key.num) {
            return Ok(false);
        }
        if self.sequence.is_empty() && printable && key.caps {
            self.view.pending.push(char::from(if key.shift {
                code.to_ascii_uppercase()
            } else {
                code.to_ascii_lowercase()
            }));
            self.view.committed.push_str(&self.view.pending);
            self.view.pending.clear();
            self.view.sends += 1;
            return Ok(true);
        }
        if self.sequence.is_empty()
            && ((key.shift && printable && code != b'*' && code != b'?') || !valid)
        {
            self.view
                .pending
                .push(char::from(code.to_ascii_lowercase()));
            self.view.committed.push_str(&self.view.pending);
            self.view.pending.clear();
            self.view.sends += 1;
            return Ok(true);
        }
        if code == ESC {
            self.clear_all();
            self.state = State::First;
            return Ok(true);
        }
        if !self.wildcard() && (code == b'?' || code == b'*') {
            self.clear_candidates();
            self.state = State::Further;
        }
        if self.state == State::Candidates {
            if code == BACKSPACE {
                self.clear_all();
                self.state = State::First;
                return Ok(true);
            }
            let per_page = data.selection.len();
            if code == DOWN || code == RIGHT || (self.count > per_page && code == b' ') {
                self.position += per_page;
                if self.position >= self.count {
                    self.position = 0;
                }
                self.render_candidates(data);
                return Ok(true);
            }
            if code == UP || code == LEFT {
                self.position = self.position.saturating_sub(per_page);
                self.render_candidates(data);
                return Ok(true);
            }
            let not_selection = !data.selection.contains(&code);
            let default = code == 13 || (self.count <= per_page && code == b' ');
            let select_code = if default || not_selection {
                data.selection[0]
            } else {
                code
            };
            if let Some(value) = self.select(data, select_code) {
                self.send_and_reset(data, settings, &value);
                if !(not_selection && !default) {
                    return Ok(true);
                }
            } else {
                return Ok(false);
            }
        }
        if self.on_duty && code.is_ascii_digit() && !self.symbol_prefix() {
            if let Some(value) = self.select(data, code) {
                if value != "?" {
                    self.send_and_reset(data, settings, &value);
                } else {
                    self.view.beeps += 1;
                    self.update_candidates(data, 1)?;
                }
            }
            return Ok(true);
        }
        if !self.sequence.is_empty() && code == b'\'' {
            self.commit_sequence(data, settings, 3, "無此詞彙")?;
            return Ok(true);
        }
        if !self.sequence.is_empty() && code == b' ' {
            if self.sequence == ",,sp" {
                settings.force_special = !settings.force_special;
                self.notify(if settings.force_special {
                    "快打模式：啟用"
                } else {
                    "快打模式：關閉"
                });
                self.clear_all();
                self.state = State::First;
            } else {
                self.commit_sequence(data, settings, 0, "無此字")?;
            }
            return Ok(true);
        }
        if printable && valid {
            if self.sequence.len() >= 5 || (self.sequence.len() == 4 && code != b'i') {
                return Ok(true);
            }
            self.sequence.push(char::from(code.to_ascii_lowercase()));
            self.update_display(data);
        } else if code == DELETE || code == BACKSPACE {
            self.sequence.pop();
            self.update_display(data);
            if self.sequence.is_empty() {
                self.clear_candidates();
                self.clear_state();
                return Ok(true);
            }
            match self.state {
                State::Second | State::Candidates => self.state = State::First,
                State::Further if self.sequence.len() == 2 => self.state = State::Second,
                State::Further if self.sequence.len() == 1 => self.state = State::First,
                _ => {}
            }
        } else {
            self.view.beeps += 1;
            self.update_display(data);
            return Ok(true);
        }
        self.dispatch(data, settings)?;
        Ok(true)
    }
}
