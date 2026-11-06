import Cocoa

/// Direct root-key input, independent of the currently selected input method.
final class PhraseCodeInput: NSView {
    var code = "" { didSet { needsDisplay = true; setAccessibilityValue(PersonalPhraseStore.labels(code)) } }
    var onChange: (() -> Void)?
    var onInvalid: (() -> Void)?
    var enabled = true { didSet { needsDisplay = true } }
    private var allSelected = false
    override var acceptsFirstResponder: Bool { enabled }
    override var inputContext: NSTextInputContext? { nil }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.textField); setAccessibilityLabel("詞碼，直接按 1 至 4 個行列鍵")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { allSelected = false; needsDisplay = true; return true }
    override func mouseDown(with event: NSEvent) { if enabled { window?.makeFirstResponder(self) } }
    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6)
        (enabled ? NSColor.textBackgroundColor : NSColor.controlBackgroundColor).setFill(); box.fill()
        (window?.firstResponder === self ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        box.lineWidth = window?.firstResponder === self ? 2 : 1; box.stroke()
        let text = code.isEmpty ? "請直接按行列鍵" : PersonalPhraseStore.labels(code)
        if allSelected && !code.isEmpty {
            NSColor.selectedTextBackgroundColor.setFill()
            NSBezierPath(rect: bounds.insetBy(dx: 8, dy: 6)).fill()
        }
        let color = code.isEmpty ? NSColor.placeholderTextColor : allSelected ? NSColor.selectedTextColor : NSColor.labelColor
        (text as NSString).draw(in: bounds.insetBy(dx: 12, dy: 9), withAttributes: [.font: NSFont.systemFont(ofSize: 21), .foregroundColor: color])
    }
    override func keyDown(with event: NSEvent) {
        guard enabled else { return }
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": selectAll(nil)
            case "c": copy(nil)
            case "v": paste(nil)
            case "x": cut(nil)
            default: super.keyDown(with: event)
            }
            return
        }
        if event.keyCode == 48 { window?.selectNextKeyView(self); return }
        if event.keyCode == 51 || event.keyCode == 117 {
            if allSelected { code = "" } else if !code.isEmpty { code.removeLast() }
            allSelected = false; onChange?(); return
        }
        guard !event.modifierFlags.contains(.control), !event.modifierFlags.contains(.option),
              let text = event.charactersIgnoringModifiers?.lowercased(), text.count == 1,
              text.allSatisfy({ PersonalPhraseStore.rootKeys.contains($0) }),
              allSelected || code.count < 4 else { onInvalid?(); return }
        code = (allSelected ? "" : code) + text; allSelected = false; onChange?()
    }
    override func selectAll(_ sender: Any?) { allSelected = true; needsDisplay = true }
    @objc func copy(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(PersonalPhraseStore.labels(code), forType: .string)
    }
    @objc func cut(_ sender: Any?) { guard enabled else { return }; copy(sender); code = ""; allSelected = false; onChange?() }
    @objc func paste(_ sender: Any?) {
        guard enabled, let raw = NSPasteboard.general.string(forType: .string) else { return }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var value = text
        if !text.allSatisfy({ PersonalPhraseStore.rootKeys.contains($0) }) {
            let labels = Dictionary(uniqueKeysWithValues: PersonalPhraseStore.rootKeys.map { (PersonalPhraseStore.labels(String($0)), String($0)) })
            let parts = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard !parts.isEmpty, parts.allSatisfy({ labels[$0] != nil }) else { onInvalid?(); return }
            value = parts.compactMap { labels[$0] }.joined()
        }
        guard (1...4).contains(value.count) else { onInvalid?(); return }
        code = value; allSelected = false; onChange?()
    }
}
