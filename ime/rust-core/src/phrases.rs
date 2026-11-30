//! Validated personal phrases and suggestions from the bundled Array tables.
//! File ownership and JSON persistence belong to the native host.
use crate::lookup::{Lookup, array_labels, is_han};
use crate::{Error, MAX_FILE_BYTES, OwnedCandidates, Table, Wildcard};
use std::{
    collections::{BTreeSet, HashSet},
    fmt::Write,
    path::Path,
};

pub const ROOT_KEYS: &str = "qwertyuiopasdfghjkl;zxcvbnm,./";
pub const MAX_PHRASE_BYTES: usize = 4096;
pub const MAX_PHRASES: usize = 100_000;

pub fn valid_code(code: &str) -> bool {
    (1..=4).contains(&code.len()) && code.bytes().all(|b| ROOT_KEYS.as_bytes().contains(&b))
}

pub fn valid_phrase(phrase: &str) -> bool {
    !phrase.is_empty()
        && phrase.len() <= MAX_PHRASE_BYTES
        && phrase.trim() == phrase
        && !phrase.chars().any(char::is_control)
}

#[derive(Default, Debug)]
pub struct PhraseBook {
    rows: Vec<(String, String)>,
}

impl PhraseBook {
    /// Transport only: code TAB phrase LF. An empty buffer clears personal data.
    /// Reject the entire update on error; callers keep the last valid book.
    pub fn parse(text: &str) -> Result<Self, Error> {
        if text.len() > MAX_FILE_BYTES {
            return Err(Error::new(None, "personal phrases exceed 16 MiB"));
        }
        let mut rows = Vec::new();
        let mut seen = HashSet::new();
        for (index, line) in text.lines().enumerate() {
            let (code, phrase) = line
                .split_once('\t')
                .ok_or_else(|| Error::new(Some(index + 1), "expected code and phrase"))?;
            if !valid_code(code) || !valid_phrase(phrase) || rows.len() >= MAX_PHRASES {
                return Err(Error::new(Some(index + 1), "invalid personal phrase"));
            }
            if !seen.insert((code, phrase)) {
                return Err(Error::new(Some(index + 1), "duplicate personal phrase"));
            }
            rows.push((code.to_owned(), phrase.to_owned()));
        }
        // Stable sorting keeps the saved order within each code.
        rows.sort_by(|a, b| a.0.cmp(&b.0));
        Ok(Self { rows })
    }

    pub fn len(&self) -> usize {
        self.rows.len()
    }
    pub fn is_empty(&self) -> bool {
        self.rows.is_empty()
    }

    pub fn merge(&self, query: &str, builtin: OwnedCandidates) -> OwnedCandidates {
        if self.is_empty() {
            return builtin;
        }
        let wildcard = Wildcard::new(query.as_bytes());
        let prefix = query.split(['*', '?']).next().unwrap_or("");
        let start = self
            .rows
            .partition_point(|(code, _)| code.as_str() < prefix);
        let mut result = OwnedCandidates::default();
        let mut personal = HashSet::new();
        for (code, phrase) in self.rows[start..]
            .iter()
            .take_while(|(code, _)| code.starts_with(prefix))
        {
            if wildcard.matches(code.as_bytes()) {
                result.push(code, phrase);
                personal.insert((code.as_str(), phrase.as_str()));
            }
        }
        if personal.is_empty() {
            return builtin;
        }
        for (code, phrase) in builtin.iter() {
            if !personal.contains(&(code, phrase)) {
                result.push(code, phrase);
            }
        }
        result
    }
}

pub struct PhraseSuggester {
    lookup: Lookup,
    phrases: Table,
}

impl PhraseSuggester {
    /// Uses the same resources as the installed input method, never teaching data.
    pub fn load(resources: impl AsRef<Path>) -> Result<Self, Error> {
        Self::load_with_hidden_symbols(resources, &HashSet::new())
    }
    pub fn load_with_hidden_symbols(
        resources: impl AsRef<Path>,
        hidden: &HashSet<String>,
    ) -> Result<Self, Error> {
        let resources = resources.as_ref();
        Ok(Self {
            lookup: Lookup::load_with_hidden_symbols(resources, false, hidden)?,
            phrases: Table::load(resources.join("Array/array-phrase.cin"))?,
        })
    }

    /// Rows: existing/generated TAB ASCII code TAB human-readable Array labels.
    /// No rows means manual input is required, rather than a guessed answer.
    pub fn suggest(&self, phrase: &str) -> Result<String, Error> {
        if !valid_phrase(phrase) {
            return Err(Error::new(None, "invalid phrase"));
        }
        let existing: BTreeSet<_> = self
            .phrases
            .entries()
            .filter(|(code, value)| *value == phrase && valid_code(code))
            .map(|(code, _)| code.to_owned())
            .collect();
        if !existing.is_empty() {
            return Ok(render("existing", existing));
        }
        let chars: Vec<_> = phrase.chars().collect();
        if chars.len() < 2 || !chars.iter().copied().all(is_han) {
            return Ok(String::new());
        }
        let mut codes = BTreeSet::from([String::new()]);
        for (index, character) in chars.iter().take(4).enumerate() {
            let take_tail = chars.len() == 2 || (chars.len() == 3 && index == 0);
            let parts: BTreeSet<_> = self
                .lookup
                .reverse(*character)
                .iter()
                .filter(|entry| entry.kind == 0 && valid_code(entry.code()))
                .map(|entry| {
                    let code = entry.code().as_bytes();
                    let mut part = String::from(char::from(code[0]));
                    // A single root is used once: bundled examples include
                    // 人工 = kq and 人口 = k;. Do not invent a second root.
                    if take_tail && code.len() > 1 {
                        part.push(char::from(*code.last().expect("nonempty code")));
                    }
                    part
                })
                .collect();
            if parts.is_empty() {
                return Ok(String::new());
            }
            let mut next = BTreeSet::new();
            for prefix in &codes {
                for part in &parts {
                    next.insert(format!("{prefix}{part}"));
                    // Bound ambiguous combinations without presenting a partial answer.
                    if next.len() > 4096 {
                        return Ok(String::new());
                    }
                }
            }
            codes = next;
        }
        Ok(render("generated", codes))
    }
}

fn render(kind: &str, codes: BTreeSet<String>) -> String {
    let mut out = String::new();
    for code in codes {
        writeln!(out, "{kind}\t{code}\t{}", array_labels(&code)).expect("String");
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn suggestions_follow_existing_and_official_rules_without_guessing() {
        let root =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../../_tmp/ime/rust/personal-core-tests");
        std::fs::create_dir_all(root.join("Array")).unwrap();
        let cin = |rows: &str| {
            format!("%keyname begin\na 1-\n%keyname end\n%chardef begin\n{rows}%chardef end\n")
        };
        for (name, rows) in [
            (
                "array30.cin",
                "ab 甲\naz 甲\ncd 乙\nef 丙\ngh 丁\nij 戊\nq 己\n",
            ),
            ("array-shortcode.cin", "x 甲\n"),
            ("array-special.cin", "y 甲\n"),
            ("array-phrase.cin", "zz 甲乙\nzy 甲乙\n"),
        ] {
            std::fs::write(root.join("Array").join(name), cin(rows)).unwrap();
        }
        let suggester = PhraseSuggester::load(&root).unwrap();
        let codes = |phrase| {
            suggester
                .suggest(phrase)
                .unwrap()
                .lines()
                .map(|row| row.split('\t').nth(1).unwrap().to_owned())
                .collect::<Vec<_>>()
        };
        assert_eq!(codes("甲乙"), ["zy", "zz"]);
        assert_eq!(codes("乙甲"), ["cdab", "cdaz"]);
        assert_eq!(codes("乙丙丁"), ["cdeg"]);
        assert_eq!(codes("乙丙丁戊"), ["cegi"]);
        assert_eq!(codes("乙丙丁戊甲"), ["cegi"]);
        assert_eq!(codes("甲乙丁"), ["abcg", "azcg"]);
        assert_eq!(codes("己甲"), ["qab", "qaz"]);
        assert_eq!(codes("己己"), ["qq"]);
        assert_eq!(codes("己丙丁"), ["qeg"]);
        for phrase in ["甲", "甲字", "甲 A", "甲💡"] {
            assert!(codes(phrase).is_empty());
        }
        assert!(suggester.suggest("甲乙").unwrap().starts_with("existing\t"));
        assert!(
            suggester
                .suggest("乙甲")
                .unwrap()
                .starts_with("generated\t")
        );
        assert!(suggester.suggest("").is_err());
    }

    #[test]
    fn validates_complete_book_and_preserves_personal_order() {
        let book = PhraseBook::parse("ab\t自訂乙\nab\t自訂甲\nx;cg\t台灣\na\t台灣\n").unwrap();
        assert_eq!(book.len(), 4);
        let mut builtin = OwnedCandidates::default();
        builtin.push("ab", "原詞一");
        builtin.push("ab", "原詞二");
        let merged = book.merge("ab", builtin);
        assert_eq!(
            merged.iter().map(|(_, value)| value).collect::<Vec<_>>(),
            ["自訂乙", "自訂甲", "原詞一", "原詞二"]
        );
        for text in [
            "ab\t重複\nab\t重複\n",
            "abcde\t太長\n",
            "a1\t數字\n",
            "A\t大寫\n",
            "a\t\n",
            "a\t前後空白 \n",
            "a\t中\t間\n",
            "a\t\0\n",
            "\n",
        ] {
            assert!(PhraseBook::parse(text).is_err(), "{text:?}");
        }
        assert!(PhraseBook::parse("").unwrap().is_empty());
    }

    #[test]
    fn merges_only_identical_pairs_and_keeps_builtin_order_and_duplicates() {
        let book = PhraseBook::parse("ab\t原詞二\nac\t原詞二\n").unwrap();
        let mut builtin = OwnedCandidates::default();
        builtin.push("ab", "原詞一");
        builtin.push("ab", "原詞二");
        builtin.push("ab", "原詞三");
        builtin.push("ab", "原詞三");
        let merged = book.merge("ab", builtin);
        assert_eq!(
            merged.iter().map(|(_, value)| value).collect::<Vec<_>>(),
            ["原詞二", "原詞一", "原詞三", "原詞三"]
        );
        let merged = book.merge("a?", OwnedCandidates::default());
        assert_eq!(
            merged.iter().collect::<Vec<_>>(),
            [("ab", "原詞二"), ("ac", "原詞二")]
        );
    }
}
