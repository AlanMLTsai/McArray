import AppKit
import CoreText

enum SymbolGlyph {
    private static var availability: [String: Bool] = [:]

    private static func fallback(_ value: String) -> CTFont {
        CTFontCreateForString(NSFont.systemFont(ofSize: 32), value as CFString,
                              CFRange(location: 0, length: (value as NSString).length))
    }

    private static func hasGlyph(_ value: String, in font: CTFont) -> Bool {
        guard !(CTFontCopyPostScriptName(font) as String).contains("LastResort") else { return false }
        let codes = Array(value.unicodeScalars.filter { $0.value != 0xFE0E && $0.value != 0xFE0F }
            .map(String.init).joined().utf16)
        var glyphs = [CGGlyph](repeating: 0, count: codes.count)
        return !codes.isEmpty && CTFontGetGlyphsForCharacters(font, codes, &glyphs, codes.count)
    }

    static func isSystemSymbol(_ value: String) -> Bool {
        guard value.unicodeScalars.allSatisfy({ $0.properties.generalCategory != .unassigned }) else { return false }
        let font = fallback(value)
        guard let url = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL,
              url.path.hasPrefix("/System/Library/") else { return false }
        return hasGlyph(value, in: font)
    }

    static func isAvailable(_ value: String) -> Bool {
        if let cached = availability[value] { return cached }
        let available = hasGlyph(value, in: fallback(value))
        availability[value] = available
        return available
    }

    static func code(_ value: String) -> String {
        value.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
    }
}

struct SystemSymbolSelection {
    let categories: [SymbolCategory]
    let unavailableOnThisMac: Set<String>

    init(published: [SymbolCategory], supports: (String) -> Bool = SymbolGlyph.isSystemSymbol) {
        var missing = Set<String>()
        categories = published.map { group in
            let visible = group.symbols.filter { value in
                if supports(value) { return true }
                missing.insert(value)
                return false
            }
            return SymbolCategory(code: group.code, name: group.name, symbols: visible)
        }
        unavailableOnThisMac = missing
    }
}
