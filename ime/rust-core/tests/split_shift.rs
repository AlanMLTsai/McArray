use array30_core::engine::{Context, Data, Key, PunctuationSettings, Settings};
use std::path::PathBuf;
fn data() -> Data {
    Data::load(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../DataTables")).unwrap()
}
fn punctuation() -> PunctuationSettings {
    PunctuationSettings {
        symbol_menu: true,
        direct: true,
    }
}
fn settings() -> Settings {
    Settings {
        special_hint: true,
        force_special: false,
    }
}

#[test]
fn every_letter_uses_this_events_side_without_changing_caps_or_old_api() {
    let data = data();
    for side in 0..4 {
        for code in (b'a'..=b'z').chain(b'A'..=b'Z') {
            let mut c = Context::new();
            let mut s = settings();
            let mut key = Key::new(code).unwrap();
            key.shift = true;
            c.handle_key_with_shift(&data, &mut s, key, punctuation(), side)
                .unwrap();
            let expected = if side & 2 != 0 {
                code.to_ascii_uppercase()
            } else {
                code.to_ascii_lowercase()
            };
            assert_eq!(c.view.committed, char::from(expected).to_string());
            assert_eq!(c.view.sends, 1);
            assert!(c.view.pending.is_empty());
            c.reset();
            key.caps = true;
            c.handle_key_with_shift(&data, &mut s, key, punctuation(), side)
                .unwrap();
            assert_eq!(
                c.view.committed,
                char::from(code.to_ascii_uppercase()).to_string()
            );
            c.reset();
            key.caps = false;
            c.handle_key_with_punctuation(&data, &mut s, key, punctuation())
                .unwrap();
            assert_eq!(
                c.view.committed,
                char::from(code.to_ascii_lowercase()).to_string()
            );
        }
    }
}
#[test]
fn pending_roots_and_candidates_survive_both_character_cases_and_all_sides() {
    let data = data();
    for sequence in ["h", "k ", "w1", "ha", "aaax", "'ab"] {
        for side in 0..4 {
            for code in *b"aA" {
                let mut c = Context::new();
                let mut s = settings();
                for code in sequence.bytes() {
                    c.handle_key_with_punctuation(
                        &data,
                        &mut s,
                        Key::new(code).unwrap(),
                        punctuation(),
                    )
                    .unwrap();
                }
                let pending = c.view.pending.clone();
                let candidates = c.view.candidates.clone();
                let committed = c.view.committed.clone();
                let sends = c.view.sends;
                let mut key = Key::new(code).unwrap();
                key.shift = true;
                c.handle_key_with_shift(&data, &mut s, key, punctuation(), side)
                    .unwrap();
                assert_eq!(c.view.pending, pending, "{sequence}");
                assert_eq!(c.view.candidates, candidates);
                assert_eq!(c.view.committed, committed);
                assert_eq!(c.view.sends, sends);
                assert!(c.view.notification.contains("先完成"));
            }
        }
    }
}
#[test]
fn shortcuts_symbols_and_shift_release_keep_their_own_rules() {
    let data = data();
    let mut s = settings();
    let mut c = Context::new();
    for modifier in 0..3 {
        let mut key = Key::new(b'A').unwrap();
        key.shift = true;
        key.control = modifier == 0;
        key.alt = modifier == 1;
        key.num = modifier == 2;
        assert!(
            !c.handle_key_with_shift(&data, &mut s, key, punctuation(), 2)
                .unwrap()
        );
        assert_eq!(c.view.sends, 0);
    }
    let mut letter = Key::new(b'A').unwrap();
    letter.shift = true;
    c.handle_key_with_shift(&data, &mut s, letter, punctuation(), 2)
        .unwrap();
    c.drain_effects();
    c.handle_key_with_shift(&data, &mut s, Key::new(b'h').unwrap(), punctuation(), 0)
        .unwrap();
    assert!(c.view.committed.is_empty());
    assert!(!c.view.pending.is_empty());
    c.reset();
    let mut star = Key::new(b'*').unwrap();
    star.shift = true;
    c.handle_key_with_shift(&data, &mut s, star, punctuation(), 2)
        .unwrap();
    assert_eq!(c.view.committed, "＊");
    assert!(
        c.handle_key_with_shift(&data, &mut s, letter, punctuation(), 4)
            .is_err()
    );
}
