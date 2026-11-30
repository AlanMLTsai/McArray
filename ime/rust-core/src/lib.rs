//! Stage 1: owned CIN data, stable candidate ordering and legacy wildcard semantics.
//! No platform services, global configuration, unsafe code or external dependencies.
//! Compatibility references and their MIT notices are in THIRD_PARTY_NOTICES.md.
#![forbid(unsafe_code)]

pub mod engine;
pub mod lookup;
pub mod phrases;

use std::{borrow::Cow, collections::HashSet, fmt, fs, path::Path};

pub const MAX_FILE_BYTES: usize = 16 * 1024 * 1024;
pub const MAX_KEY_BYTES: usize = 128;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Error {
    pub line: Option<usize>,
    pub message: String,
}
impl Error {
    fn new(line: Option<usize>, message: impl Into<String>) -> Self {
        Self {
            line,
            message: message.into(),
        }
    }
}
impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if let Some(line) = self.line {
            write!(f, "line {line}: ")?;
        }
        f.write_str(&self.message)
    }
}
impl std::error::Error for Error {}

#[derive(Clone, Copy)]
struct Entry {
    key_start: u32,
    key_end: u32,
    value_start: u32,
    value_end: u32,
}
impl Entry {
    fn key(self, text: &str) -> &str {
        &text[self.key_start as usize..self.key_end as usize]
    }
    fn value(self, text: &str) -> &str {
        &text[self.value_start as usize..self.value_end as usize]
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    Exact,
    Wildcard,
}

/// An independent result, with shared UTF-8 storage and compact field boundaries.
/// The first pair's boundaries are inline: single-candidate results allocate once.
/// Its lifetime is independent of Table; iteration borrows this result only.
#[derive(Default, Debug, Clone)]
pub struct OwnedCandidates {
    text: String,
    first: (u32, u32),
    rest: Vec<(u32, u32)>,
}
impl OwnedCandidates {
    pub fn get(&self, index: usize) -> Option<(&str, &str)> {
        if index >= self.len() {
            return None;
        }
        let (start, pair) = if index == 0 {
            (0, self.first)
        } else {
            (
                if index == 1 {
                    self.first.1
                } else {
                    self.rest[index - 2].1
                },
                self.rest[index - 1],
            )
        };
        Some((
            &self.text[start as usize..pair.0 as usize],
            &self.text[pair.0 as usize..pair.1 as usize],
        ))
    }
    pub fn len(&self) -> usize {
        if self.is_empty() {
            0
        } else {
            self.rest.len() + 1
        }
    }
    pub fn is_empty(&self) -> bool {
        self.first.0 == 0
    }
    pub fn iter(&self) -> impl Iterator<Item = (&str, &str)> {
        let mut start = 0;
        std::iter::once(self.first)
            .chain(self.rest.iter().copied())
            .take(self.len())
            .map(move |(key_end, value_end)| {
                let pair = (
                    &self.text[start..key_end as usize],
                    &self.text[key_end as usize..value_end as usize],
                );
                start = value_end as usize;
                pair
            })
    }
    fn push(&mut self, key: &str, value: &str) {
        self.text.reserve(key.len() + value.len());
        self.text.push_str(key);
        let key_end = self.text.len() as u32;
        self.text.push_str(value);
        // A result copies disjoint source fields once, bounded by MAX_FILE_BYTES.
        let pair = (key_end, self.text.len() as u32);
        if self.is_empty() {
            self.first = pair;
        } else {
            self.rest.push(pair);
        }
    }
}

/// All returned slices borrow this table. Owned results can outlive it.
pub struct Table {
    text: Box<str>,
    entries: Box<[Entry]>,
    properties: Box<[Entry]>,
    keynames: Box<[Entry]>,
}

impl Table {
    /// The host may omit symbols its system font cannot display. Other input
    /// codes keep their original candidates, including ordinary Chinese text.
    fn load_general(path: impl AsRef<Path>, hidden: &HashSet<String>) -> Result<Self, Error> {
        let mut table = Self::load(path)?;
        if !hidden.is_empty() {
            let mut entries = table.entries.into_vec();
            entries.retain(|entry| {
                let key = entry.key(&table.text).as_bytes();
                let symbol_code = matches!(key, [b'w', b'0'..=b'9'] | [b'h', b'g', b'0'..=b'9']);
                !symbol_code || !hidden.contains(entry.value(&table.text))
            });
            table.entries = entries.into_boxed_slice();
        }
        Ok(table)
    }

    pub fn load(path: impl AsRef<Path>) -> Result<Self, Error> {
        use std::io::Read;
        let file = fs::File::open(path).map_err(|e| Error::new(None, e.to_string()))?;
        let mut data = Vec::new();
        file.take((MAX_FILE_BYTES + 1) as u64)
            .read_to_end(&mut data)
            .map_err(|e| Error::new(None, e.to_string()))?;
        Self::parse(data)
    }

    /// The fixed Array30 subset: UTF-8, ASCII keys, one keyname and one chardef block.
    /// Unlike the legacy parser, malformed/truncated blocks are explicit errors.
    pub fn parse(mut data: Vec<u8>) -> Result<Self, Error> {
        if data.is_empty() || data.len() > MAX_FILE_BYTES {
            return Err(Error::new(None, "empty file or file exceeds 16 MiB"));
        }
        std::str::from_utf8(&data).map_err(|e| Error::new(None, format!("invalid UTF-8: {e}")))?;
        if data.contains(&0) {
            return Err(Error::new(None, "embedded NUL"));
        }
        let mut entries = Vec::new();
        let mut properties = Vec::new();
        let mut keynames = Vec::new();
        let (mut block, mut seen_keys, mut seen_chars) = (0u8, false, false);
        let (mut start, mut line_no) = (0usize, 0usize);
        while start < data.len() {
            line_no += 1;
            let end = data[start..]
                .iter()
                .position(|b| *b == b'\n' || *b == b'\r')
                .map_or(data.len(), |n| start + n);
            let next =
                if end < data.len() && data[end] == b'\r' && data.get(end + 1) == Some(&b'\n') {
                    end + 2
                } else {
                    end + 1
                };
            if end == start {
                start = next;
                continue;
            }
            if block == 0 && data[start] == b'#' {
                start = next;
                continue;
            }
            let key_start = if block == 0 && data[start] == b'%' {
                start + 1
            } else {
                start
            };
            let key_end = (key_start..end)
                .find(|i| data[*i] == b' ' || data[*i] == b'\t')
                .unwrap_or(end);
            let mut value_start = key_end;
            while value_start < end && (data[value_start] == b' ' || data[value_start] == b'\t') {
                value_start += 1;
            }
            let mut value_end = end;
            while value_end > value_start
                && (data[value_end - 1] == b' ' || data[value_end - 1] == b'\t')
            {
                value_end -= 1;
            }
            let key = &data[key_start..key_end];
            let value = &data[value_start..value_end];
            let fail = |message| Error::new(Some(line_no), message);
            if block == 0 && (key == b"keyname" || key == b"chardef") {
                if value != b"begin" {
                    return Err(fail("unexpected block terminator"));
                }
                if key == b"keyname" {
                    if seen_keys || seen_chars {
                        return Err(fail("duplicate or misplaced keyname block"));
                    }
                    seen_keys = true;
                    block = 1;
                } else {
                    if !seen_keys || seen_chars {
                        return Err(fail("missing keyname or duplicate chardef block"));
                    }
                    seen_chars = true;
                    block = 2;
                }
            } else if block != 0 && key.starts_with(b"%") {
                let expected: &[u8] = if block == 1 { b"%keyname" } else { b"%chardef" };
                if key != expected || value != b"end" {
                    return Err(fail("invalid or nested block directive"));
                }
                block = 0;
            } else {
                if !valid_key(key) || key.is_empty() {
                    return Err(fail("invalid ASCII key or key exceeds 128 bytes"));
                }
                if block == 0 && data[start] != b'%' {
                    return Err(fail("expected metadata directive"));
                }
                let entry = Entry {
                    key_start: key_start as u32,
                    key_end: key_end as u32,
                    value_start: value_start as u32,
                    value_end: value_end as u32,
                };
                data[key_start..key_end].make_ascii_lowercase();
                match block {
                    1 => keynames.push(entry),
                    2 => entries.push(entry), // Legacy includes '#' rows inside chardef.
                    _ => properties.push(entry),
                }
            }
            start = next;
        }
        if block != 0 || !seen_chars {
            return Err(Error::new(Some(line_no), "missing or unterminated block"));
        }
        let text = String::from_utf8(data)
            .map_err(|e| Error::new(None, e.to_string()))?
            .into_boxed_str();
        // Source offset is the tie-breaker: duplicate candidates and empty slots survive.
        entries.sort_unstable_by(|a, b| {
            a.key(&text)
                .cmp(b.key(&text))
                .then(a.key_start.cmp(&b.key_start))
        });
        Ok(Self {
            text,
            entries: entries.into_boxed_slice(),
            properties: properties.into_boxed_slice(),
            keynames: keynames.into_boxed_slice(),
        })
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
    pub fn property(&self, key: &str) -> Option<&str> {
        self.properties
            .iter()
            .find(|e| e.key(&self.text).eq_ignore_ascii_case(key))
            .map(|e| e.value(&self.text))
    }
    pub fn keynames(&self) -> impl Iterator<Item = (&str, &str)> {
        self.keynames
            .iter()
            .map(|e| (e.key(&self.text), e.value(&self.text)))
    }
    pub fn entries(&self) -> impl Iterator<Item = (&str, &str)> {
        self.entries
            .iter()
            .map(|e| (e.key(&self.text), e.value(&self.text)))
    }
    pub fn query(&self, key: &str, mode: Mode) -> Result<Vec<(&str, &str)>, Error> {
        let mut result = Vec::new();
        self.visit(key, mode, |k, v| result.push((k, v)))?;
        Ok(result)
    }
    /// Compatibility boundary used by both benchmark workers: owned key/value pairs.
    pub fn query_owned(&self, key: &str, mode: Mode) -> Result<OwnedCandidates, Error> {
        let mut result = OwnedCandidates::default();
        self.visit(key, mode, |k, v| result.push(k, v))?;
        Ok(result)
    }
    fn visit<'a>(
        &'a self,
        key: &str,
        mode: Mode,
        mut output: impl FnMut(&'a str, &'a str),
    ) -> Result<(), Error> {
        if !valid_key(key.as_bytes()) {
            return Err(Error::new(
                None,
                "query must be printable ASCII, at most 128 bytes",
            ));
        }
        let key: Cow<'_, str> = if key.bytes().any(|b| b.is_ascii_uppercase()) {
            Cow::Owned(key.to_ascii_lowercase())
        } else {
            Cow::Borrowed(key)
        };
        let wildcard = if mode == Mode::Wildcard {
            Some(Wildcard::new(key.as_bytes()))
        } else {
            None
        };
        let prefix_end = if mode == Mode::Wildcard {
            key.bytes()
                .position(|b| b == b'*' || b == b'?')
                .unwrap_or(key.len())
        } else {
            key.len()
        };
        let prefix = &key[..prefix_end];
        let start = self.entries.partition_point(|e| e.key(&self.text) < prefix);
        for entry in &self.entries[start..] {
            let candidate = entry.key(&self.text);
            if mode == Mode::Exact {
                if candidate != key {
                    break;
                }
            } else {
                if !candidate.starts_with(prefix) {
                    break;
                }
                if !wildcard
                    .as_ref()
                    .expect("wildcard mode")
                    .matches(candidate.as_bytes())
                {
                    continue;
                }
            }
            output(candidate, entry.value(&self.text));
        }
        Ok(())
    }
}

fn valid_key(key: &[u8]) -> bool {
    key.len() <= MAX_KEY_BYTES && key.iter().all(|b| (b'!'..=b'~').contains(b))
}

struct Wildcard {
    tokens: Vec<u8>,
}
impl Wildcard {
    fn new(pattern: &[u8]) -> Self {
        let mut tokens = Vec::with_capacity(pattern.len());
        let mut i = 0;
        while i < pattern.len() {
            if pattern[i] == b'*' {
                while pattern.get(i) == Some(&b'*') {
                    i += 1;
                }
                // OVWildcard consumes the next '?' and treats '*?' as exactly '?'.
                if pattern.get(i) == Some(&b'?') {
                    tokens.push(b'?');
                    i += 1;
                } else {
                    tokens.push(b'*');
                }
            } else {
                tokens.push(pattern[i]);
                i += 1;
            }
        }
        Self { tokens }
    }
    fn matches(&self, text: &[u8]) -> bool {
        let (mut p, mut t, mut star, mut retry) = (0usize, 0usize, None, 0usize);
        while t < text.len() {
            if self.tokens.get(p) == Some(&b'*') {
                star = Some(p);
                p += 1;
                retry = t;
            } else if self
                .tokens
                .get(p)
                .is_some_and(|c| *c == b'?' || *c == text[t])
            {
                p += 1;
                t += 1;
            } else if let Some(s) = star {
                retry += 1;
                t = retry;
                p = s + 1;
            } else {
                return false;
            }
        }
        while self.tokens.get(p) == Some(&b'*') {
            p += 1;
        }
        p == self.tokens.len()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn fixture(rows: &str) -> Table {
        Table::parse(format!("%ename test\n%keyname begin\na 1-\n%keyname end\n%chardef begin\n{rows}%chardef end\n").into_bytes()).unwrap()
    }
    #[test]
    fn ordering_unicode_empty_and_ownership() {
        let table = fixture("b 終\na 首\nA 次\na 首\na\nax e\u{301}𠀀 👩‍💻\n");
        let values = table.query_owned("A", Mode::Exact).unwrap();
        assert_eq!(
            values.iter().map(|p| p.1).collect::<Vec<_>>(),
            ["首", "次", "首", ""]
        );
        assert_eq!(
            table.query("ax", Mode::Exact).unwrap()[0].1,
            "e\u{301}𠀀 👩‍💻"
        );
        assert_eq!(table.property("ENAME"), Some("test"));
        assert_eq!(table.keynames().collect::<Vec<_>>(), [("a", "1-")]);
        drop(table);
        assert_eq!(values.iter().next().unwrap().1, "首");
        assert_eq!(values.iter().last().unwrap().1, "");
        assert_eq!(values.len(), 4);
        assert!(!values.is_empty());
        assert_eq!(
            values.iter().collect::<Vec<_>>(),
            values.clone().iter().collect::<Vec<_>>()
        );
    }
    #[test]
    fn legacy_wildcard_and_comments() {
        let table = fixture("a 一\nab 二\nacb 三\nba 四\n# Legacy comment\n");
        let keys = |q| {
            table
                .query(q, Mode::Wildcard)
                .unwrap()
                .iter()
                .map(|p| p.0)
                .collect::<Vec<_>>()
        };
        assert_eq!(keys("*?"), ["#", "a"]);
        assert_eq!(keys("a*b"), ["ab", "acb"]);
        assert_eq!(keys("*ab"), ["ab"]);
        assert_eq!(keys("a**?"), ["ab"]);
        assert_eq!(keys("*A"), ["a", "ba"]);
        assert!(keys("a*?b").contains(&"acb"));
        assert_eq!(
            table.query("#", Mode::Exact).unwrap(),
            [("#", "Legacy comment")]
        );
        assert!(table.query("", Mode::Exact).unwrap().is_empty());
    }
    #[test]
    fn invalid_files_and_queries() {
        for bytes in [
            vec![],
            vec![0xff],
            b"%keyname begin\n".to_vec(),
            b"%chardef begin\na x\n%chardef end\n".to_vec(),
            b"%keyname begin\n%keyname end\n%chardef begin\na x\n".to_vec(),
            b"%keyname begin\n%keyname end\n%chardef begin\na \0\n%chardef end\n".to_vec(),
        ] {
            assert!(Table::parse(bytes).is_err());
        }
        let table = fixture("a 一\n");
        for key in [
            "中".to_string(),
            "a\0".to_string(),
            "a b".to_string(),
            "a".repeat(MAX_KEY_BYTES + 1),
        ] {
            assert!(table.query(&key, Mode::Exact).is_err());
            assert!(table.query(&key, Mode::Wildcard).is_err());
        }
        assert!(Table::parse(vec![b'a'; MAX_FILE_BYTES + 1]).is_err());
    }
    #[test]
    fn crlf_long_values_and_repeated_lifetimes() {
        let long = "長詞𠀀".repeat(4096);
        let source = format!(
            "%keyname begin\r\n%keyname end\r\n%chardef begin\r\na\t{long} \t\r\n%chardef end"
        );
        for _ in 0..100 {
            let table = Table::parse(source.as_bytes().to_vec()).unwrap();
            assert_eq!(table.query("a", Mode::Exact).unwrap()[0].1, long);
        }
    }
    #[test]
    fn bounded_adversarial_wildcard() {
        let pattern = "*a".repeat(63) + "b";
        assert!(!Wildcard::new(pattern.as_bytes()).matches(&[b'a'; MAX_KEY_BYTES]));
    }
}
