import Foundation
import Darwin

struct SymbolCategory {
    let code: String
    let name: String
    let symbols: [String]
}

struct FavoriteSymbols: Codable, Equatable {
    var version = 1
    var slots: [String?] = ["※", "★", "→", "←", "↑", "↓", "±", "×", "÷", "℃"]
    var pointSize = 32
}

enum SymbolStoreError: LocalizedError {
    case invalid, changed, io(String)
    var errorDescription: String? {
        switch self {
        case .invalid: return "常用符號設定無法讀取，原檔未變更。請保留原檔並回報此訊息。"
        case .changed: return "常用符號已在其他視窗變更。請取消後重開面板，再進行修改。"
        case .io(let reason): return "常用符號尚未儲存：\(reason)。請確認資料夾可寫入且磁碟仍有空間。"
        }
    }
}

/// Reads never create a file. Saves compare the loaded bytes under a lock and
/// atomically replace only this store's document; malformed data is preserved.
final class FavoriteSymbolStore {
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Array30Rust/favorite-symbols.json")
    }
    let url: URL
    private let allowed: Set<String>
    private let retired: Set<String>
    private var original: Data?
    private var loaded = false
    private(set) var document = FavoriteSymbols()
    init(url: URL = FavoriteSymbolStore.defaultURL, categories: [SymbolCategory],
         retired: Set<String> = SymbolCatalog.retiredSymbols) {
        self.url = url
        self.retired = retired
        allowed = Set(categories.flatMap(\.symbols))
    }
    private func validate(_ next: FavoriteSymbols, allowRetired: Bool = false) throws {
        let filled = next.slots.compactMap { $0 }
        guard next.version == 1, next.slots.count == 10,
              (24...40).contains(next.pointSize), Set(filled).count == filled.count,
              filled.allSatisfy({ allowed.contains($0) || (allowRetired && retired.contains($0)) })
        else { throw SymbolStoreError.invalid }
    }
    private func failure() -> SymbolStoreError { .io(String(cString: strerror(errno))) }
    private func bytes() throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        if fd < 0 { if errno == ENOENT { return nil }; throw failure() }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw failure() }
        guard (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= 65536 else { throw SymbolStoreError.invalid }
        var result = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let size = read(fd, &buffer, buffer.count)
            if size < 0 { if errno == EINTR { continue }; throw failure() }
            if size == 0 { break }
            result.append(contentsOf: buffer.prefix(size))
            guard result.count <= 65536 else { throw SymbolStoreError.invalid }
        }
        return result
    }
    func visibleFavorites(_ saved: FavoriteSymbols) -> FavoriteSymbols {
        var next = saved
        for index in next.slots.indices {
            if let value = next.slots[index], retired.contains(value) { next.slots[index] = nil }
        }
        return next
    }
    @discardableResult func reload() throws -> FavoriteSymbols {
        loaded = false
        let raw = try bytes()
        var next: FavoriteSymbols
        if let raw {
            do { next = try JSONDecoder().decode(FavoriteSymbols.self, from: raw) }
            catch { throw SymbolStoreError.invalid }
        } else { next = FavoriteSymbols() }
        try validate(next, allowRetired: true)
        // Keep digit assignments and the original bytes for conflict detection until a normal save.
        next = visibleFavorites(next)
        original = raw; document = next; loaded = true
        return next
    }
    func save(_ next: FavoriteSymbols) throws {
        guard loaded else { throw SymbolStoreError.invalid }
        try validate(next)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(next)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let lock = open(directory.appendingPathComponent(".favorite-symbols.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw failure() }
        defer { flock(lock, LOCK_UN); close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw SymbolStoreError.changed }
        guard try bytes() == original else { throw SymbolStoreError.changed }
        let temporary = directory.appendingPathComponent(".favorite-symbols-\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw failure() }
        defer { close(fd); unlink(temporary.path) }
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let size = write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if size < 0 { if errno == EINTR { continue }; throw failure() }
                guard size > 0 else { throw SymbolStoreError.io("寫入未完成") }
                offset += size
            }
        }
        guard fsync(fd) == 0 else { throw failure() }
        guard try bytes() == original else { throw SymbolStoreError.changed }
        guard rename(temporary.path, url.path) == 0 else { throw failure() }
        original = data; document = next
        let dir = open(directory.path, O_RDONLY)
        if dir >= 0 { _ = fsync(dir); close(dir) }
    }
}

final class SymbolPanelModel {
    let categories: [SymbolCategory]
    let store: FavoriteSymbolStore
    private(set) var saved = FavoriteSymbols()
    private(set) var draft = FavoriteSymbols()
    private(set) var canSave = true
    private(set) var editing = false
    private(set) var replacement: String?
    var category = 0
    var page = 0
    var selection = 0
    var status = ""
    var pointSize: Int { draft.pointSize }
    var title: String { category == 0 ? "常用首頁" : categories[category - 1].name }
    var values: [String?] { category == 0 ? draft.slots : categories[category - 1].symbols.map(Optional.some) }
    var pageCount: Int { max(1, (values.count + 29) / 30) }
    var pageValues: [String?] { Array(values.dropFirst(page * 30).prefix(30)) }
    var selectedValue: String? { pageValues.indices.contains(selection) ? pageValues[selection] : nil }
    init(categories: [SymbolCategory], store: FavoriteSymbolStore) {
        self.categories = categories; self.store = store
        do { saved = try store.reload(); draft = saved }
        catch {
            saved = store.visibleFavorites(FavoriteSymbols()); draft = saved
            canSave = false; status = error.localizedDescription
        }
    }
    func chooseCategory(_ index: Int) {
        guard (0...categories.count).contains(index) else { return }
        category = index; page = 0; selection = 0
    }
    func changePage(_ delta: Int, wrap: Bool = false) {
        let next = page + delta
        page = wrap ? (next + pageCount) % pageCount : min(max(0, next), pageCount - 1)
        selection = 0
    }
    func move(_ delta: Int) { selection = min(max(0, selection + delta), max(0, pageValues.count - 1)) }
    func beginEditing() {
        guard canSave else { return }
        editing = true; draft = saved; replacement = nil
        status = "選分類加入符號；在首頁選格移除或交換位置。完成後按「儲存」。"
    }
    func cancelEditing() {
        draft = saved; editing = false; replacement = nil; chooseCategory(0); status = "已取消修改。"
    }
    func addSelected() {
        guard editing, category > 0, let value = selectedValue else { return }
        guard !draft.slots.contains(value) else { status = "這個符號已在常用首頁。"; return }
        if let slot = draft.slots.firstIndex(of: nil) {
            draft.slots[slot] = value; status = "已加入第 \((slot + 1) % 10) 格；按「儲存」後生效。"
        } else {
            replacement = value; chooseCategory(0)
            status = "十格已滿：請選要替換的位置，再按「替換此格」；尚未儲存。"
        }
    }
    func replaceSelected() {
        guard editing, category == 0, let value = replacement, draft.slots.indices.contains(selection) else { return }
        draft.slots[selection] = value; replacement = nil; status = "已替換；按「儲存」後生效。"
    }
    func removeSelected() {
        guard editing, category == 0, replacement == nil, draft.slots.indices.contains(selection) else { return }
        draft.slots[selection] = nil; status = "此格已留空；按「儲存」後生效。"
    }
    func swapSelected(_ delta: Int) {
        let other = selection + delta
        guard editing, category == 0, replacement == nil,
              draft.slots.indices.contains(selection), draft.slots.indices.contains(other) else { return }
        draft.slots.swapAt(selection, other); selection = other; status = "已交換位置；按「儲存」後生效。"
    }
    @discardableResult func save() -> Bool {
        guard editing, replacement == nil else { status = "請先選擇替換位置，或取消修改。"; return false }
        do {
            try store.save(draft); saved = draft; editing = false
            chooseCategory(0); status = "常用符號已儲存。"; return true
        } catch { status = error.localizedDescription; return false }
    }
    func resize(_ delta: Int) {
        draft.pointSize = min(40, max(24, pointSize + delta))
        if !editing, canSave {
            do { try store.save(draft); saved = draft }
            catch { status = error.localizedDescription }
        }
    }
}
