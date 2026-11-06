use array30_core::{
    Table,
    engine::{
        BACKSPACE, Context, DELETE, Data, ESC, Key, LEFT, PunctuationSettings, RIGHT, Settings,
        State,
    },
};
use std::{collections::HashSet, path::PathBuf};

fn root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../DataTables")
}
fn features() -> PunctuationSettings {
    PunctuationSettings {
        symbol_menu: true,
        direct: true,
    }
}
fn press(c: &mut Context, data: &Data, settings: &mut Settings, code: u8, shift: bool) {
    let mut key = Key::new(code).unwrap();
    key.shift = shift;
    assert!(
        c.handle_key_with_punctuation(data, settings, key, features())
            .unwrap()
    );
}
const DIRECT: [(u8, bool, &str); 15] = [
    (b'<', true, "，"),
    (b'>', true, "。"),
    (b':', true, "："),
    (b'[', false, "「"),
    (b']', false, "」"),
    (b'{', true, "『"),
    (b'}', true, "』"),
    (b'(', true, "（"),
    (b')', true, "）"),
    (b'!', true, "！"),
    (b'?', true, "？"),
    (b'*', true, "＊"),
    (b'#', true, "＃"),
    (b'$', true, "＄"),
    (b'%', true, "％"),
];

#[test]
fn every_symbol_has_source_evidence_and_every_page_can_be_selected_once() {
    let data = Data::load(root()).unwrap();
    let table = Table::load(root().join("array30.cin")).unwrap();
    let groups: Vec<String> = (0..10)
        .flat_map(|n| [format!("w{n}"), format!("hg{n}")])
        .collect();
    let source: Vec<_> = table
        .entries()
        .filter(|(key, _)| groups.iter().any(|g| g == key))
        .map(|(_, v)| v)
        .collect();
    let first = ["，", "。", "、", "？", "！", "：", "「", "」", "（", "）"];
    let mut seen = HashSet::new();
    let expected: Vec<_> = first
        .into_iter()
        .chain(source.iter().copied())
        .filter(|v| seen.insert(*v))
        .collect();
    assert!(first.iter().all(|v| source.contains(v)));
    assert!(expected.contains(&"＊"));
    let mut c = Context::new();
    let mut settings = Settings {
        special_hint: true,
        force_special: true,
    };
    for (index, value) in expected.iter().enumerate() {
        c.reset();
        press(&mut c, &data, &mut settings, b'`', false);
        assert_eq!(c.state(), State::Symbols);
        assert!(!c.is_composing());
        assert_eq!(c.view.pending, "符號");
        assert_eq!(c.view.sends, 0);
        for _ in 0..index / 10 {
            press(&mut c, &data, &mut settings, RIGHT, false);
        }
        press(
            &mut c,
            &data,
            &mut settings,
            b'0' + ((index % 10 + 1) % 10) as u8,
            false,
        );
        assert_eq!(&c.view.committed, value, "symbol {index}");
        assert_eq!(c.view.sends, 1);
        assert_eq!(c.view.beeps, 0);
        assert_eq!(c.state(), State::First);
        assert!(!c.view.visible);
        assert!(c.view.pending.is_empty());
    }
    c.reset();
    press(&mut c, &data, &mut settings, b'`', false);
    let first_page = c.view.candidates.clone();
    press(&mut c, &data, &mut settings, LEFT, false);
    assert_eq!(c.view.candidates, first_page);
    for _ in 0..expected.len().div_ceil(10) {
        press(&mut c, &data, &mut settings, b' ', false);
    }
    assert_eq!(c.view.candidates, first_page);
    press(&mut c, &data, &mut settings, 13, false);
    assert_eq!(c.view.committed, "，");
}

#[test]
fn direct_punctuation_and_literal_backtick_emit_once_without_special_code_enforcement() {
    let data = Data::load(root()).unwrap();
    for (code, shift, value) in DIRECT {
        let mut c = Context::new();
        let mut settings = Settings {
            special_hint: true,
            force_special: true,
        };
        press(&mut c, &data, &mut settings, code, shift);
        assert_eq!(c.view.committed, value);
        assert_eq!(c.view.sends, 1);
        assert_eq!(c.view.beeps, 0);
    }
    let mut c = Context::new();
    let mut settings = Settings::default();
    press(&mut c, &data, &mut settings, b'`', false);
    press(&mut c, &data, &mut settings, b'`', false);
    assert_eq!(c.view.committed, "`");
    assert_eq!(c.view.sends, 1);
    assert!(!c.view.visible);
    c.reset();
    press(&mut c, &data, &mut settings, b'`', false);
    press(&mut c, &data, &mut settings, ESC, false);
    assert!(c.view.committed.is_empty());
    assert!(!c.view.visible);
    assert!(c.view.pending.is_empty());
}

#[test]
fn shifted_question_commits_immediately_when_no_roots_are_pending() {
    let data = Data::load(root()).unwrap();
    let mut c = Context::new();
    let mut settings = Settings {
        special_hint: true,
        force_special: true,
    };
    for count in 1..=2 {
        press(&mut c, &data, &mut settings, b'?', true);
        assert_eq!(c.view.committed, "？".repeat(count));
        assert_eq!(c.view.sends, count as u64);
        assert_eq!(c.state(), State::First);
        assert!(c.sequence().is_empty());
        assert!(c.view.pending.is_empty());
        assert!(!c.view.visible);
        assert_eq!(c.view.beeps, 0);
    }
}

fn assert_same_input(actual: &Context, expected: &Context) {
    assert_eq!(actual.sequence(), expected.sequence());
    assert_eq!(actual.state(), expected.state());
    assert_eq!(actual.view.pending, expected.view.pending);
    assert_eq!(actual.view.committed, expected.view.committed);
    assert_eq!(actual.view.candidates, expected.view.candidates);
    assert_eq!(actual.view.visible, expected.view.visible);
    assert_eq!(actual.view.notification, expected.view.notification);
    assert_eq!(actual.view.sends, expected.view.sends);
    assert_eq!(actual.view.beeps, expected.view.beeps);
    assert_eq!(actual.view.notices, expected.view.notices);
}

#[test]
fn legacy_research_engine_deleting_all_wildcards_restores_first_key_candidates() {
    let data = Data::load(root()).unwrap();
    for query in ["*", "**", "?", "??", "?*"] {
        for deletion in [BACKSPACE, DELETE] {
            let mut c = Context::new();
            let mut settings = Settings::default();
            for code in query.bytes() {
                c.handle_key(&data, &mut settings, Key::new(code).unwrap())
                    .unwrap();
            }
            assert!(c.view.committed.is_empty());
            for _ in query.bytes() {
                press(&mut c, &data, &mut settings, deletion, false);
            }
            assert!(c.sequence().is_empty());
            assert!(c.view.pending.is_empty());
            assert!(!c.view.visible);
            assert_eq!(c.state(), State::First, "{query}, deletion {deletion}");

            let mut fresh = Context::new();
            let mut fresh_settings = Settings::default();
            for code in *b"h2" {
                press(&mut c, &data, &mut settings, code, false);
                press(&mut fresh, &data, &mut fresh_settings, code, false);
                assert_same_input(&c, &fresh);
            }
            assert_eq!(c.view.committed, "病");
            assert_eq!(c.view.sends, 1);
        }
    }
}

#[test]
fn former_wildcards_emit_literals_with_either_setting_and_allow_next_character() {
    let data = Data::load(root()).unwrap();
    for direct in [false, true] {
        for symbol_menu in [false, true] {
            for shift in [false, true] {
                for (code, fullwidth) in [(b'*', "＊"), (b'?', "？")] {
                    let mut c = Context::new();
                    let mut settings = Settings::default();
                    let punctuation = PunctuationSettings {
                        symbol_menu,
                        direct,
                    };
                    let mut key = Key::new(code).unwrap();
                    key.shift = shift;
                    let expected = if direct && shift {
                        fullwidth.to_string()
                    } else {
                        char::from(code).to_string()
                    };
                    for count in 1..=2 {
                        assert!(
                            c.handle_key_with_punctuation(&data, &mut settings, key, punctuation)
                                .unwrap()
                        );
                        assert_eq!(c.view.committed, expected.repeat(count));
                        assert_eq!(c.view.sends, count as u64);
                        assert_eq!(c.state(), State::First);
                        assert!(c.sequence().is_empty());
                        assert!(c.view.pending.is_empty());
                        assert!(!c.view.visible);
                    }
                    for code in *b"h2" {
                        press(&mut c, &data, &mut settings, code, false);
                    }
                    assert_eq!(c.view.committed, expected.repeat(2) + "病");
                    assert_eq!(c.view.sends, 3);
                }
            }
        }
    }
}

#[test]
fn former_wildcards_never_extend_pending_roots_with_any_modifier_or_setting() {
    let data = Data::load(root()).unwrap();
    for prefix in ["h", "ha", "k ", "w1"] {
        for direct in [false, true] {
            for code in *b"*?" {
                for modifier in 0..6 {
                    let mut c = Context::new();
                    let mut settings = Settings::default();
                    for root in prefix.bytes() {
                        press(&mut c, &data, &mut settings, root, false);
                    }
                    let before = (
                        c.sequence().to_owned(),
                        c.state(),
                        c.view.pending.clone(),
                        c.view.candidates.clone(),
                        c.view.visible,
                        c.view.committed.clone(),
                        c.view.sends,
                    );
                    let mut key = Key::new(code).unwrap();
                    key.shift = modifier != 5;
                    match modifier {
                        1 => key.control = true,
                        2 => key.alt = true,
                        3 => key.caps = true,
                        4 => key.num = true,
                        _ => {}
                    }
                    let handled = c
                        .handle_key_with_punctuation(
                            &data,
                            &mut settings,
                            key,
                            PunctuationSettings {
                                symbol_menu: true,
                                direct,
                            },
                        )
                        .unwrap();
                    assert_eq!(handled, modifier != 1 && modifier != 2);
                    assert_eq!(
                        before,
                        (
                            c.sequence().to_owned(),
                            c.state(),
                            c.view.pending.clone(),
                            c.view.candidates.clone(),
                            c.view.visible,
                            c.view.committed.clone(),
                            c.view.sends
                        )
                    );
                    if handled {
                        assert!(c.view.notification.starts_with("請先完成輸入"));
                    }
                    press(&mut c, &data, &mut settings, ESC, false);
                    for root in *b"h2" {
                        press(&mut c, &data, &mut settings, root, false);
                    }
                    assert_eq!(c.view.committed, "病");
                }
            }
        }
    }
}

#[test]
fn former_wildcards_preserve_open_symbol_menu() {
    let data = Data::load(root()).unwrap();
    for code in *b"*?" {
        let mut c = Context::new();
        let mut settings = Settings::default();
        press(&mut c, &data, &mut settings, b'`', false);
        let page = c.view.candidates.clone();
        press(&mut c, &data, &mut settings, code, true);
        assert_eq!(c.state(), State::Symbols);
        assert_eq!(c.view.pending, "符號");
        assert_eq!(c.view.candidates, page);
        assert_eq!(c.view.sends, 0);
        press(&mut c, &data, &mut settings, b'4', false);
        assert_eq!(c.view.committed, "？");
        assert_eq!(c.view.sends, 1);
    }
}

#[test]
fn new_entries_preserve_reading_candidates_and_page_without_committing() {
    let data = Data::load(root()).unwrap();
    for prefix in ["h", "ha", "k ", "w1"] {
        for (code, shift, _) in DIRECT.into_iter().chain([(b'`', false, "")]) {
            let mut c = Context::new();
            let mut settings = Settings::default();
            for key in prefix.bytes() {
                c.handle_key(&data, &mut settings, Key::new(key).unwrap())
                    .unwrap();
            }
            assert!(!c.sequence().is_empty(), "{prefix}");
            let before = (
                c.sequence().to_owned(),
                c.state(),
                c.view.pending.clone(),
                c.view.candidates.clone(),
                c.view.visible,
                c.view.sends,
            );
            press(&mut c, &data, &mut settings, code, shift);
            assert_eq!(
                before,
                (
                    c.sequence().to_owned(),
                    c.state(),
                    c.view.pending.clone(),
                    c.view.candidates.clone(),
                    c.view.visible,
                    c.view.sends
                ),
                "{prefix}: {code}"
            );
            assert!(c.view.notification.starts_with("請先完成輸入"));
        }
    }
}

#[test]
fn shortcuts_caps_and_disabled_setting_keep_the_original_behavior() {
    let data = Data::load(root()).unwrap();
    for (code, shift, _) in DIRECT.into_iter().chain([(b'`', false, "")]) {
        for modifier in 0..4 {
            let mut key = Key::new(code).unwrap();
            key.shift = shift;
            match modifier {
                0 => key.control = true,
                1 => key.alt = true,
                2 => key.caps = true,
                _ => key.num = true,
            }
            let mut old = Context::new();
            let mut new = Context::new();
            let mut settings = Settings::default();
            let expected = old.handle_key(&data, &mut settings, key).unwrap();
            assert_eq!(
                new.handle_key_with_punctuation(&data, &mut settings, key, features())
                    .unwrap(),
                expected
            );
            assert_eq!(new.view.committed, old.view.committed);
            assert_eq!(new.view.visible, old.view.visible);
        }
        let mut key = Key::new(code).unwrap();
        key.shift = shift;
        let mut c = Context::new();
        let mut settings = Settings::default();
        c.handle_key_with_punctuation(&data, &mut settings, key, PunctuationSettings::default())
            .unwrap();
        assert_eq!(c.view.committed, (code as char).to_string());
    }
    // An open menu never turns a modifier shortcut or punctuation into a selection.
    let mut c = Context::new();
    let mut settings = Settings::default();
    press(&mut c, &data, &mut settings, b'`', false);
    for mut key in [Key::new(b'1').unwrap(), Key::new(b'[').unwrap()] {
        key.control = true;
        assert!(
            !c.handle_key_with_punctuation(&data, &mut settings, key, features())
                .unwrap()
        );
        assert_eq!(c.state(), State::Symbols);
        assert_eq!(c.view.sends, 0);
    }
    press(&mut c, &data, &mut settings, b'[', false);
    assert_eq!(c.state(), State::Symbols);
    assert_eq!(c.view.sends, 0);
    c.reset();
    assert!(!c.view.visible);
    assert!(c.view.committed.is_empty());
}
