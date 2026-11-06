import Cocoa

@objc(ArrayPersonalPhrases)
final class ArrayPersonalPhrases: NSObject {
    static let changed = Notification.Name("local.array30.RustTrial.personalPhrasesChanged")
    private static let store = PersonalPhraseStore()
    private static var observing = false
    private static var signature: String?
    private(set) static var lastError: String?

    @objc static func activate() {
        if !observing {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(notified(_:)),
                                                                name: changed, object: nil)
            observing = true
        }
        refresh(force: false)
    }
    @objc private static func notified(_ notification: Notification) { refresh(force: true) }
    static func refresh(force: Bool) {
        var info = stat()
        let key = lstat(store.url.path, &info) == 0
            ? "\(info.st_ino):\(info.st_size):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec):\(info.st_ctimespec.tv_sec):\(info.st_ctimespec.tv_nsec)"
            : "missing:\(errno)"
        guard force || key != signature else { return }
        do {
            let text = PersonalPhraseStore.transport(try store.reload())
            let reply = Array(text.utf8).withUnsafeBufferPointer { a30_personal_phrases_set($0.baseAddress, UInt64($0.count)) }
            guard reply.status == A30_OK else { throw PhraseStoreError.invalid("輸入法無法載入個人詞庫（\(reply.status)）。") }
            lastError = nil
        } catch {
            // Keep the last valid Rust snapshot. Never interrupt normal typing.
            lastError = error.localizedDescription
        }
        signature = key
    }
    static func announceSaved() {
        refresh(force: true)
        DistributedNotificationCenter.default().postNotificationName(changed, object: nil, userInfo: nil, deliverImmediately: true)
    }
}

final class PhraseSuggestions {
    struct Suggestion { let code: String; let existing: Bool }
    private var handle: UInt64 = 0
    private(set) var error: String?
    init() {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("DataTables").path else {
            error = "找不到建議詞碼資料，仍可手動指定詞碼。"; return
        }
        let reply = Array(root.utf8).withUnsafeBufferPointer { a30_phrase_suggester_create($0.baseAddress, UInt64($0.count)) }
        if reply.status == A30_OK { handle = reply.value }
        else { error = "無法載入建議詞碼資料（\(reply.status)），仍可手動指定詞碼。" }
    }
    deinit { if handle != 0 { _ = a30_phrase_suggester_release(handle) } }
    func query(_ phrase: String) -> [Suggestion] {
        guard handle != 0, !phrase.isEmpty, phrase.utf8.count <= 4096 else { return [] }
        let result = Array(phrase.utf8).withUnsafeBufferPointer { a30_phrase_suggest(handle, $0.baseAddress, UInt64($0.count)) }
        guard result.status == A30_OK else { return [] }
        defer { _ = a30_result_release(result.value) }
        let count = a30_result_copy(result.value, 0, nil, 0)
        guard count.status == A30_OK || count.status == A30_BUFFER_TOO_SMALL, count.value <= 1_048_576 else { return [] }
        var bytes = [UInt8](repeating: 0, count: Int(count.value))
        let copy = bytes.withUnsafeMutableBufferPointer { a30_result_copy(result.value, 0, $0.baseAddress, UInt64($0.count)) }
        guard copy.status == A30_OK, let text = String(bytes: bytes, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap {
            let parts = $0.split(separator: "\t")
            guard parts.count == 3 else { return nil }
            return Suggestion(code: String(parts[1]), existing: parts[0] == "existing")
        }
    }
}
