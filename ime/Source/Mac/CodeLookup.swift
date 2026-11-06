import Cocoa
import CandidateUI

/// All strings are copied through the Rust ABI; handles stay on the main thread.
final class CodeLookup {
    static let hints = CodeLookup(phonetic: false)
    static let hintPreference = "ArrayCodeHintsEnabled"
    static let resultFontPreference = "ArrayLookupResultFontSize"
    static let resultFontRange: ClosedRange<CGFloat> = 12...36

    static var resultFontSize: CGFloat {
        get {
            let value = (UserDefaults.standard.object(forKey: resultFontPreference) as? NSNumber)?.doubleValue ?? 18
            guard value.isFinite else { return 18 }
            return min(resultFontRange.upperBound, max(resultFontRange.lowerBound, CGFloat(value)))
        }
        set {
            guard newValue.isFinite else { return }
            UserDefaults.standard.set(NSNumber(value: Double(min(resultFontRange.upperBound, max(resultFontRange.lowerBound, newValue)))), forKey: resultFontPreference)
            UserDefaults.standard.synchronize()
        }
    }
    private var handle: UInt64 = 0
    private(set) var error: String?

    init(phonetic: Bool) {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("DataTables").path else {
            error = "找不到查碼資料。"; return
        }
        let reply = Array(root.utf8).withUnsafeBufferPointer {
            a30_lookup_create($0.baseAddress, UInt64($0.count), phonetic ? 1 : 0)
        }
        if reply.status == A30_OK { handle = reply.value }
        else { error = "無法載入查碼資料（\(reply.status)），請重新開啟視窗；若持續發生，請回報版本及此訊息。" }
    }
    deinit { if handle != 0 { _ = a30_lookup_release(handle) } }

    func query(_ text: String, mode: UInt32) -> String? {
        guard handle != 0, text.utf8.count <= 64 else { return nil }
        // A nonnull pointer is required even for an empty query.
        var bytes = Array(text.utf8); bytes.append(0)
        let result = bytes.withUnsafeBufferPointer {
            a30_lookup_query(handle, $0.baseAddress, UInt64($0.count - 1), mode)
        }
        guard result.status == A30_OK else { return nil }
        defer { _ = a30_result_release(result.value) }
        let size = a30_result_copy(result.value, 0, nil, 0)
        guard size.status == A30_OK || size.status == A30_BUFFER_TOO_SMALL,
              size.value <= 1_048_576 else { return nil }
        var buffer = [UInt8](repeating: 0, count: Int(size.value))
        let copy = buffer.withUnsafeMutableBufferPointer {
            a30_result_copy(result.value, 0, $0.baseAddress, UInt64($0.count))
        }
        guard copy.status == A30_OK else { return nil }
        return String(bytes: buffer, encoding: .utf8)
    }

    static var hintsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: hintPreference) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: hintPreference); UserDefaults.standard.synchronize() }
    }
}

@objc(ArrayCodeHints)
final class ArrayCodeHints: NSObject {
    @objc static var enabled: Bool { CodeLookup.hintsEnabled }
    @objc static func toggle() { CodeLookup.hintsEnabled.toggle() }
    @objc static func install() {
        CandidateController.annotationProvider = { candidate in
            guard CodeLookup.hintsEnabled, candidate.unicodeScalars.count == 1 else { return nil }
            let hint = CodeLookup.hints.query(candidate, mode: 1)
            return hint?.isEmpty == false ? hint : nil
        }
    }
}
