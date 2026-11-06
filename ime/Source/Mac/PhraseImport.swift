import Foundation
import Darwin

/// Preview records remain separate from the saved dictionary until commit.
struct PhraseImportRow {
    let id = UUID()
    let line: Int
    var phrase: String
    var code = ""
    var suggestions: [String] = []
    var included = true
    var manualCode = false

    var entry: PersonalPhrase { PersonalPhrase(phrase: phrase, code: code, id: id) }
    mutating func suggest(_ choices: [String]) {
        suggestions = choices
        if !manualCode { code = choices.count == 1 ? choices[0] : "" }
    }
}

enum PhraseImportState: Equatable {
    case ready, excluded, duplicate, invalid(String)
    var label: String {
        switch self {
        case .ready: return "可匯入"
        case .excluded: return "未選取"
        case .duplicate: return "重複略過"
        case .invalid: return "需修正"
        }
    }
}

struct PhraseImportPlan {
    var states: [PhraseImportState] = []
    var additions: [PersonalPhrase] = []
    var duplicates = 0
    var invalid = 0
    var excluded = 0
    var canImport: Bool { invalid == 0 && (!additions.isEmpty || duplicates > 0) }
    var summary: String {
        "可匯入 \(additions.count) 筆，重複略過 \(duplicates) 筆，需修正 \(invalid) 筆，未選取 \(excluded) 筆。"
    }
}

enum PhraseImport {
    static let rowLimit = 10_000

    static func decode(_ data: Data) throws -> String {
        guard data.count <= PersonalPhraseStore.byteLimit else {
            throw PhraseStoreError.invalid("一次匯入的文字最多為 16 MiB，請分批匯入。")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw PhraseStoreError.invalid("請選擇 UTF-8 編碼的純文字 .txt 檔；檔案內容沒有載入，詞庫未變更。")
        }
        return text.hasPrefix("\u{feff}") ? String(text.dropFirst()) : text
    }

    static func readTextFile(_ url: URL) throws -> String {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw PhraseStoreError.invalid("無法讀取文字檔：\(String(cString: strerror(errno)))。") }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size <= PersonalPhraseStore.byteLimit else {
            throw PhraseStoreError.invalid("請選擇不超過 16 MiB 的一般純文字 .txt 檔。")
        }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                throw PhraseStoreError.invalid("文字檔讀取未完成，請重新選取檔案。")
            }
            if count == 0 { break }
            guard data.count + count <= PersonalPhraseStore.byteLimit else {
                throw PhraseStoreError.invalid("文字檔超過 16 MiB，請分批匯入。")
            }
            data.append(contentsOf: buffer.prefix(count))
        }
        return try decode(data)
    }

    static func parse(_ text: String) throws -> [PhraseImportRow] {
        let decoded = try decode(Data(text.utf8))
        let lines = decoded.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var rows: [PhraseImportRow] = []
        for (offset, phrase) in lines.enumerated() {
            if phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            guard rows.count < rowLimit else {
                throw PhraseStoreError.invalid("每次最多匯入 10,000 個詞句，請分批貼上或分成較小的文字檔。")
            }
            rows.append(PhraseImportRow(line: offset + 1, phrase: phrase))
        }
        guard !rows.isEmpty else { throw PhraseStoreError.invalid("請先貼上詞句，或選取有內容的純文字檔；每行一個詞句。") }
        return rows
    }

    static func plan(_ rows: [PhraseImportRow], existing: [PersonalPhrase]) -> PhraseImportPlan {
        var plan = PhraseImportPlan()
        var pairs = Set(existing.map { $0.code + "\t" + $0.phrase })
        for row in rows {
            if !row.included {
                plan.excluded += 1; plan.states.append(.excluded); continue
            }
            do {
                // Validate text separately so an invalid phrase is not hidden by a missing code.
                try PersonalPhraseStore.validate([PersonalPhrase(phrase: row.phrase, code: "a")])
                if row.code.isEmpty {
                    throw PhraseStoreError.invalid(row.suggestions.count > 1
                        ? "有多個建議詞碼，請在右側選擇一個，或自行指定。"
                        : "無法確認建議詞碼，請在右側自行指定 1–4 個行列鍵，或取消選取此項。")
                }
                try PersonalPhraseStore.validate([row.entry])
                if pairs.insert(row.code + "\t" + row.phrase).inserted {
                    plan.additions.append(row.entry); plan.states.append(.ready)
                } else {
                    plan.duplicates += 1; plan.states.append(.duplicate)
                }
            } catch {
                plan.invalid += 1; plan.states.append(.invalid(error.localizedDescription))
            }
        }
        return plan
    }

    @discardableResult static func commit(_ rows: [PhraseImportRow], to store: PersonalPhraseStore) throws -> PhraseImportPlan {
        let result = plan(rows, existing: store.entries)
        guard result.canImport else {
            throw PhraseStoreError.invalid("請先修正或取消選取有問題的項目，並選取至少一個有效詞句。詞庫未變更。")
        }
        // One atomic save; no partially imported batch and no rewrite for duplicates alone.
        if !result.additions.isEmpty { try store.save(store.entries + result.additions) }
        return result
    }
}
