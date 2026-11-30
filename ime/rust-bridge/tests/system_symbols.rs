use array30_bridge::*;

// Each integration test executable has its own process-wide font configuration.
#[test]
fn mac_font_exclusion_reaches_keyboard_candidates() {
    let configure = |value: &str| {
        // SAFETY: value stays alive for the entire call.
        unsafe { a30_configure_hidden_symbols(value.as_ptr(), value.len() as u64) }
    };
    assert_eq!(configure("\n").status, INVALID_ARGUMENT);
    assert_eq!(configure("☑").status, OK);
    assert_eq!(configure("☑").value, 1);
    assert_eq!(configure("☒").status, INVALID_ARGUMENT);

    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../DataTables");
    // SAFETY: the path is a static UTF-8 string.
    let data = unsafe { a30_data_create(path.as_ptr(), path.len() as u64) };
    assert_eq!(data.status, OK);
    let context = a30_context_create(data.value);
    assert_eq!(context.status, OK);
    for key in b"hg1" {
        let result = a30_key(context.value, u32::from(*key), 0);
        assert_eq!(result.status, OK);
        if *key == b'1' {
            for (index, expected) in ["☐", "☒"].into_iter().enumerate() {
                let mut buffer = [0u8; 16];
                // SAFETY: buffer supplies the stated writable capacity.
                let reply = unsafe {
                    a30_result_candidate_copy(
                        result.value,
                        index as u32,
                        buffer.as_mut_ptr(),
                        buffer.len() as u64,
                    )
                };
                assert_eq!(reply.status, OK);
                assert_eq!(&buffer[..reply.value as usize], expected.as_bytes());
            }
        }
        assert_eq!(a30_result_release(result.value).status, OK);
    }
    assert_eq!(a30_context_release(context.value).status, OK);
    assert_eq!(a30_data_release(data.value).status, OK);
}
