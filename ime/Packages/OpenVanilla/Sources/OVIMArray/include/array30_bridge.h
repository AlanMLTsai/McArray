#ifndef ARRAY30_BRIDGE_H
#define ARRAY30_BRIDGE_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* ABI 1. Integer handles belong to the creating thread; never reuse released handles.
 * All buffers are caller-owned and valid for the declared byte length. UTF-8 is
 * copied without a trailing NUL. No Rust pointer or allocation crosses this API. */
typedef struct { int32_t status; uint32_t reserved; uint64_t value; } A30Reply;
typedef struct {
    int32_t status;
    uint32_t handled, composing, visible, hint, force, beeps, sends, notices;
} A30Info;
enum { A30_OK=0, A30_INVALID_ARGUMENT=1, A30_BAD_HANDLE=2, A30_BAD_DATA=3,
       A30_BUFFER_TOO_SMALL=4, A30_PANIC=5, A30_FAULTED=6, A30_LIMIT=7 };
enum { A30_PENDING=0, A30_COMMITTED=1, A30_CANDIDATES=2, A30_NOTIFICATION=3 };
enum { A30_SHIFT=1, A30_CAPS=2, A30_CONTROL=4, A30_ALT=8, A30_NUM=16, A30_COMMAND=32 };
uint32_t a30_abi_version(void);
/* Optional Mac host configuration, before any data, lookup or phrase handles
 * are created. Newline-separated UTF-8 symbols, maximum 64 KiB. Omitting this
 * call uses the bundled dictionaries as-is. Applies to symbol codes only. */
A30Reply a30_configure_hidden_symbols(const uint8_t *bytes, uint64_t length);
/* Additive ABI 1 personal phrases. Set uses code TAB phrase LF, at most 16 MiB.
 * Zero length clears the book and permits a null buffer. Invalid data leaves the
 * old book intact. Existing compositions keep their snapshot until completion.
 * Suggestions use the bundled resource directory, return field 0 TSV rows:
 * existing/generated TAB ASCII code TAB Array labels. Empty output requires a
 * manually assigned code. Phrase input is bounded to 4096 UTF-8 bytes. */
A30Reply a30_personal_phrases_set(const uint8_t *bytes, uint64_t length);
A30Reply a30_phrase_suggester_create(const uint8_t *bytes, uint64_t length);
A30Reply a30_phrase_suggester_release(uint64_t handle);
A30Reply a30_phrase_suggest(uint64_t handle, const uint8_t *bytes, uint64_t length);
/* Additive ABI 1 lookup API. Uses the same result copy/release ownership rules.
 * Resources contains Array/ and LookupData/. Set phonetic=0 for candidate hints.
 * Query <=64 UTF-8 bytes; modes 0=details TSV, 1=hint, 2=exact phonetic,
 * 3=all tones when no tone specified, 4=one character's readings (one per line).
 * Mode 4 requires phonetic data. Returned text is result field 0. */
A30Reply a30_lookup_create(const uint8_t *bytes, uint64_t length, uint32_t phonetic);
A30Reply a30_lookup_release(uint64_t lookup);
A30Reply a30_lookup_query(uint64_t lookup, const uint8_t *bytes, uint64_t length, uint32_t mode);
A30Reply a30_data_create(const uint8_t *bytes, uint64_t length);
A30Reply a30_data_release(uint64_t data);
A30Reply a30_settings_set(uint64_t data, uint32_t hint, uint32_t force);
A30Reply a30_settings_get(uint64_t data);
/* Additive ABI 1; both features default off for existing callers. Values are 0/1.
 * Settings are shared by contexts; changing them never commits pending input. */
A30Reply a30_punctuation_settings_set(uint64_t data, uint32_t menu, uint32_t direct);
A30Reply a30_context_create(uint64_t data);
A30Reply a30_context_release(uint64_t context);
/* Read-only context state: value 1 only while the backtick symbol menu is open. */
A30Reply a30_context_is_symbol_menu(uint64_t context);
A30Reply a30_context_reset(uint64_t context);
A30Reply a30_key(uint64_t context, uint32_t code, uint32_t flags);
/* Additive ABI 1: side 0 unknown, 1 left, 2 right, 3 both. Flags unchanged. */
A30Reply a30_key_with_shift(uint64_t context, uint32_t code, uint32_t flags, uint32_t side);
/* Read-only key preview for hosts such as TSF OnTestKeyDown. Same validation and
 * Shift rules as a30_key_with_shift; value is 0/1 (not a result handle).
 * Does not change composition, shared settings, personal phrases or delivery
 * effects, and does not allocate a result handle. Process the actual key once. */
A30Reply a30_key_would_handle(uint64_t context, uint32_t code, uint32_t flags, uint32_t side);
A30Info a30_result_info(uint64_t result);
/* Owned structured candidates, additive ABI 1. Metadata fields: 0=count of all
 * candidates, 1=current page's start index, 2=selection keys per page.
 * Candidate index is global; key slot is page-local and returns ASCII.
 * Copy follows the same caller-owned UTF-8 rules as a30_result_copy. */
A30Reply a30_result_candidate_meta(uint64_t result, uint32_t field);
A30Reply a30_result_candidate_key(uint64_t result, uint32_t slot);
A30Reply a30_result_candidate_copy(uint64_t result, uint32_t index, uint8_t *destination, uint64_t capacity);
A30Reply a30_result_copy(uint64_t result, uint32_t field, uint8_t *destination, uint64_t capacity);
A30Reply a30_result_release(uint64_t result);
#ifdef ARRAY30_TEST_HOOKS
A30Reply a30_test_panic(uint64_t context);
#endif
#ifdef __cplusplus
}
static_assert(sizeof(A30Reply)==16, "Unexpected A30Reply ABI");
static_assert(sizeof(A30Info)==36, "Unexpected A30Info ABI");
#endif
#endif
