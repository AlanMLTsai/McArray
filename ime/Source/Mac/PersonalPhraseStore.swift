import Foundation
import Darwin

struct PersonalPhrase: Codable, Equatable {
    var id: UUID
    var phrase: String
    var code: String
    init(phrase: String, code: String, id: UUID = UUID()) {
        self.id = id; self.phrase = phrase; self.code = code
    }
}

enum PhraseStoreError: LocalizedError {
    case invalid(String), changed, io(String)
    var errorDescription: String? {
        switch self {
        case .invalid(let detail): return detail
        case .changed: return "詞庫已在其他視窗或程式中變更。請按「重新載入」後再修改；這次沒有覆寫檔案。"
        case .io(let detail): return "無法保存或讀取個人詞庫：\(detail)。請確認資料夾可寫入且磁碟仍有空間。"
        }
    }
}

/// A read does not create any files. A write locks, compares the loaded bytes,
/// then atomically replaces the file. Invalid or externally changed data is kept.
final class PersonalPhraseStore {
    static let rootKeys = Array("qwertyuiopasdfghjkl;zxcvbnm,./")
    static let byteLimit = 16 * 1024 * 1024
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Array30Rust/user-phrases.json")
    }
    private struct Document: Codable {
        let version: Int
        let revision: UUID
        let entries: [PersonalPhrase]
    }
    let url: URL
    private var original: Data?
    private var loaded = false
    private(set) var entries: [PersonalPhrase] = []
    #if A30_PERSONAL_TESTS
    var beforeReplace: (() throws -> Void)?
    #endif

    init(url: URL = PersonalPhraseStore.defaultURL) { self.url = url }

    static func labels(_ code: String) -> String {
        code.compactMap { rootKeys.firstIndex(of: $0) }.map {
            "\(($0 + 1) % 10)\(["↑", "−", "↓"][$0 / 10])"
        }.joined(separator: " ")
    }

    static func validate(_ entries: [PersonalPhrase]) throws {
        guard entries.count <= 100_000 else { throw PhraseStoreError.invalid("個人詞庫最多可保存 100,000 筆。") }
        var ids = Set<UUID>(), pairs = Set<String>()
        for entry in entries {
            guard !entry.phrase.isEmpty, entry.phrase.utf8.count <= 4096,
                  entry.phrase.trimmingCharacters(in: .whitespacesAndNewlines) == entry.phrase,
                  !entry.phrase.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                throw PhraseStoreError.invalid("詞句不可空白、含換行或控制字元，前後不能有空白，長度最多為 4,096 個 UTF-8 位元組。")
            }
            guard (1...4).contains(entry.code.utf8.count), entry.code.allSatisfy({ rootKeys.contains($0) }) else {
                throw PhraseStoreError.invalid("詞碼須為 1–4 個行列鍵；請在詞碼欄直接按行列鍵，不必加單引號。")
            }
            guard ids.insert(entry.id).inserted else { throw PhraseStoreError.invalid("詞庫有重複的紀錄編號，請先修復檔案。") }
            guard pairs.insert(entry.code + "\t" + entry.phrase).inserted else {
                throw PhraseStoreError.invalid("相同詞句及詞碼已經存在，沒有重複新增。")
            }
        }
        guard transport(entries).utf8.count <= byteLimit else { throw PhraseStoreError.invalid("個人詞庫超過 16 MiB，請減少詞句數量。") }
    }

    static func transport(_ entries: [PersonalPhrase]) -> String {
        entries.map { $0.code + "\t" + $0.phrase + "\n" }.joined()
    }

    /// Prevent symlink traversal and bound allocation before reading untrusted JSON.
    private func readBytes() throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        if fd < 0 {
            if errno == ENOENT { return nil }
            throw systemError()
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw systemError() }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_size <= Self.byteLimit else {
            throw PhraseStoreError.invalid("詞庫必須是小於 16 MiB 的一般 JSON 檔案。")
        }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0 { if errno == EINTR { continue }; throw systemError() }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
            guard data.count <= Self.byteLimit else { throw PhraseStoreError.invalid("詞庫超過 16 MiB。") }
        }
        return data
    }

    @discardableResult func reload() throws -> [PersonalPhrase] {
        let bytes = try readBytes()
        var next: [PersonalPhrase] = []
        if let bytes {
            let document: Document
            do { document = try JSONDecoder().decode(Document.self, from: bytes) }
            catch { throw PhraseStoreError.invalid("個人詞庫格式無法辨識，沒有覆寫檔案。請保留原檔並回報此訊息。") }
            guard document.version == 1 else { throw PhraseStoreError.invalid("個人詞庫版本不支援，請使用相容的麥香行列。原檔未變更。") }
            try Self.validate(document.entries)
            next = document.entries
        }
        original = bytes; entries = next; loaded = true
        return next
    }

    func save(_ next: [PersonalPhrase]) throws {
        guard loaded else { throw PhraseStoreError.invalid("請先成功載入詞庫，再進行修改。") }
        try Self.validate(next)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(Document(version: 1, revision: UUID(), entries: next))
        guard bytes.count <= Self.byteLimit else { throw PhraseStoreError.invalid("個人詞庫超過 16 MiB，沒有變更原檔。") }
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let lock = open(directory.appendingPathComponent(".user-phrases.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw systemError() }
        defer { flock(lock, LOCK_UN); close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            throw PhraseStoreError.invalid("另一個視窗正在保存詞庫，請稍候再試。")
        }
        guard try readBytes() == original else { throw PhraseStoreError.changed }
        let temporary = directory.appendingPathComponent(".user-phrases-\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw systemError() }
        defer { close(fd); unlink(temporary.path) }
        try bytes.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0 { if errno == EINTR { continue }; throw systemError() }
                guard count > 0 else { throw PhraseStoreError.io("寫入未完成") }
                offset += count
            }
        }
        guard fsync(fd) == 0 else { throw systemError() }
        #if A30_PERSONAL_TESTS
        try beforeReplace?()
        #endif
        // A non-cooperating editor might have changed the file while we wrote.
        guard try readBytes() == original else { throw PhraseStoreError.changed }
        guard rename(temporary.path, url.path) == 0 else { throw systemError() }
        original = bytes; entries = next
        let directoryFD = open(directory.path, O_RDONLY)
        if directoryFD >= 0 { _ = fsync(directoryFD); close(directoryFD) }
    }

    private func systemError() -> PhraseStoreError { .io(String(cString: strerror(errno))) }
}
