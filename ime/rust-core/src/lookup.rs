//! Local reverse lookup. The three Array tables remain the only code authority.
use crate::{Error, Mode, Table};
use std::{collections::HashSet, fmt::Write, path::Path};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Entry {
    pub character: char,
    pub kind: u8,
    pub position: u16,
    code: [u8; 5],
    length: u8,
}
impl Entry {
    pub fn code(&self) -> &str {
        // Validated ASCII when constructed.
        std::str::from_utf8(&self.code[..usize::from(self.length)]).unwrap_or("")
    }
}

pub fn is_han(c: char) -> bool {
    matches!(c as u32, 0x3007 | 0x3400..=0x4dbf | 0x4e00..=0x9fff | 0xf900..=0xfaff |
        0x20000..=0x2fa1f | 0x30000..=0x3347f)
}

pub struct Lookup {
    entries: Box<[Entry]>,
    phonetic: Option<Table>,
    readings: Box<[(char, String)]>,
}
impl Lookup {
    /// Resources directory containing Array/ and (optionally) LookupData/.
    pub fn load(resources: impl AsRef<Path>, phonetic: bool) -> Result<Self, Error> {
        Self::load_with_hidden_symbols(resources, phonetic, &HashSet::new())
    }
    pub fn load_with_hidden_symbols(
        resources: impl AsRef<Path>,
        phonetic: bool,
        hidden: &HashSet<String>,
    ) -> Result<Self, Error> {
        let resources = resources.as_ref();
        let mut entries = Vec::new();
        for (kind, file) in ["array30.cin", "array-shortcode.cin", "array-special.cin"]
            .iter()
            .enumerate()
        {
            let path = resources.join("Array").join(file);
            let table = if kind == 0 {
                Table::load_general(path, hidden)?
            } else {
                Table::load(path)?
            };
            let mut previous = "";
            let mut position = 0_u16;
            for (key, value) in table.entries() {
                position = if previous == key {
                    position.saturating_add(1)
                } else {
                    1
                };
                previous = key;
                let mut chars = value.chars();
                let Some(character) = chars.next() else {
                    continue;
                };
                if chars.next().is_some() || !is_han(character) {
                    continue;
                }
                if key.is_empty()
                    || key.len() > 5
                    || !key
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b";,./".contains(&b))
                {
                    return Err(Error::new(None, "invalid Array reverse code"));
                }
                if kind == 1 && position > 10 {
                    return Err(Error::new(None, "short code exceeds ten slots"));
                }
                let mut code = [0; 5];
                code[..key.len()].copy_from_slice(key.as_bytes());
                let symbol =
                    kind == 0 && key.starts_with('w') && key.bytes().any(|b| b.is_ascii_digit());
                entries.push(Entry {
                    character,
                    kind: if symbol { 3 } else { kind as u8 },
                    position: if kind == 1 || symbol { position } else { 0 },
                    code,
                    length: key.len() as u8,
                });
            }
        }
        entries.sort_unstable();
        entries.dedup();
        let phonetic = if phonetic {
            Some(Table::load(resources.join("LookupData/phonetic.cin"))?)
        } else {
            None
        };
        let mut readings = Vec::new();
        if let Some(table) = &phonetic {
            for (key, value) in table.entries() {
                let mut chars = value.chars();
                if let Some(c) = chars.next()
                    && chars.next().is_none()
                {
                    readings.push((c, key.to_owned()));
                }
            }
            readings.sort_unstable();
            readings.dedup();
        }
        Ok(Self {
            entries: entries.into_boxed_slice(),
            phonetic,
            readings: readings.into_boxed_slice(),
        })
    }

    pub fn entries(&self) -> &[Entry] {
        &self.entries
    }

    pub fn reverse(&self, character: char) -> &[Entry] {
        let first = self.entries.partition_point(|e| e.character < character);
        let end = self.entries.partition_point(|e| e.character <= character);
        &self.entries[first..end]
    }

    /// One scalar only. Phrases, empty slots, punctuation and emoji have no hint.
    pub fn hint(&self, text: &str) -> String {
        let mut chars = text.chars();
        let Some(c) = chars.next() else {
            return String::new();
        };
        if chars.next().is_some() {
            return String::new();
        }
        let rows = self.reverse(c);
        // Keep the candidate panel compact. All alternate short codes remain
        // available in the lookup window; here prefer the fewest root keys.
        let short = rows
            .iter()
            .filter(|e| e.kind == 1)
            .min_by(|a, b| a.length.cmp(&b.length).then_with(|| a.code.cmp(&b.code)));
        let special = rows.iter().find(|e| e.kind == 2);
        let mut result = String::new();
        if let Some(e) = short {
            result.push_str("簡 ");
            result.push_str(&array_labels(e.code()));
            write!(result, " [{}]", e.position % 10).unwrap();
        }
        if let Some(e) = special {
            if !result.is_empty() {
                result.push('\n');
            }
            result.push_str("特 ");
            result.push_str(&array_labels(e.code()));
        }
        result
    }

    pub fn detail(&self, text: &str) -> Result<String, Error> {
        let mut chars = text.chars();
        let c = chars
            .next()
            .ok_or_else(|| Error::new(None, "expected one character"))?;
        if chars.next().is_some() {
            return Err(Error::new(None, "expected one character"));
        }
        let mut out = String::new();
        for e in self.reverse(c) {
            writeln!(
                out,
                "{}\t{}\t{}\t{}",
                e.kind,
                e.code().to_ascii_uppercase(),
                e.position,
                array_labels(e.code())
            )
            .unwrap();
        }
        Ok(out)
    }

    /// All recorded readings for one scalar, from the same phonetic table used
    /// by phonetic search. No guessing, normalization or phrase pronunciation.
    pub fn readings(&self, text: &str) -> Result<String, Error> {
        if self.phonetic.is_none() {
            return Err(Error::new(None, "phonetic data not loaded"));
        }
        let mut chars = text.chars();
        let c = chars
            .next()
            .ok_or_else(|| Error::new(None, "expected one character"))?;
        if chars.next().is_some() {
            return Err(Error::new(None, "expected one character"));
        }
        let first = self
            .readings
            .partition_point(|(character, _)| *character < c);
        let end = self
            .readings
            .partition_point(|(character, _)| *character <= c);
        let mut result = String::new();
        for (_, key) in &self.readings[first..end] {
            writeln!(result, "{}", bopomofo(key)).unwrap();
        }
        Ok(result)
    }

    /// Standard keyboard keys. Without an explicit tone, `all_tones` searches
    /// all five tones. An explicit tone always restricts the result.
    pub fn phonetic(&self, keys: &str, all_tones: bool) -> Result<String, Error> {
        let table = self
            .phonetic
            .as_ref()
            .ok_or_else(|| Error::new(None, "phonetic data not loaded"))?;
        if keys.is_empty() {
            return Ok(String::new());
        }
        if keys.len() > 5 || !keys.bytes().all(|b| BOPOMOFO_KEYS.contains(&b)) {
            return Err(Error::new(None, "invalid phonetic keys"));
        }
        let tones = b"3467";
        if keys.bytes().filter(|b| tones.contains(b)).count() > 1
            || keys[..keys.len() - 1].bytes().any(|b| tones.contains(&b))
        {
            return Err(Error::new(None, "tone must end a syllable"));
        }
        let explicit = keys.bytes().last().is_some_and(|b| tones.contains(&b));
        let mut out = String::new();
        for suffix in if all_tones && !explicit {
            &["", "6", "3", "4", "7"][..]
        } else {
            &[""][..]
        } {
            let reading = format!("{keys}{suffix}");
            for (_, value) in table.query(&reading, Mode::Exact)? {
                writeln!(
                    out,
                    "{}\t{}\t{}",
                    value,
                    bopomofo(&reading),
                    u8::from(
                        !self
                            .reverse(value.chars().next().unwrap_or('\0'))
                            .is_empty()
                    )
                )
                .unwrap();
            }
        }
        Ok(out)
    }
}

pub fn array_labels(code: &str) -> String {
    const KEYS: &[u8] = b"qwertyuiopasdfghjkl;zxcvbnm,./";
    code.bytes()
        .map(|b| {
            if let Some(i) = KEYS.iter().position(|k| *k == b) {
                format!("{}{}", (i % 10 + 1) % 10, ["↑", "−", "↓"][i / 10])
            } else {
                char::from(b).to_string()
            }
        })
        .collect::<Vec<_>>()
        .join(" ")
}

pub const BOPOMOFO_KEYS: &[u8] = b"1qaz2wsxedcrfv5tgbyhnujm8ik,9ol.0p;/-3467";
pub fn bopomofo(keys: &str) -> String {
    const SYMBOLS: &str =
        "ㄅㄆㄇㄈㄉㄊㄋㄌㄍㄎㄏㄐㄑㄒㄓㄔㄕㄖㄗㄘㄙㄧㄨㄩㄚㄛㄜㄝㄞㄟㄠㄡㄢㄣㄤㄥㄦˇˋˊ˙";
    keys.bytes()
        .filter_map(|b| BOPOMOFO_KEYS.iter().position(|k| *k == b))
        .filter_map(|i| SYMBOLS.chars().nth(i))
        .collect()
}
