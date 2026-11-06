import AppKit

private final class AboutWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

final class AboutWindowController: NSWindowController {
    init(version: String, build: String) {
        let window = AboutWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 360),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "關於麥香行列"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        guard let view = window.contentView else { return }
        func label(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) {
            let field = NSTextField(labelWithString: text)
            field.frame = NSRect(x: 20, y: y, width: 360, height: size + 12)
            field.font = .systemFont(ofSize: size, weight: weight)
            field.alignment = .center
            field.textColor = color
            field.setAccessibilityLabel(text)
            view.addSubview(field)
        }
        label("行", y: 270, size: 54, weight: .medium)
        label("麥香行列", y: 219, size: 25, weight: .semibold)
        label("版本 \(version)（build \(build)）", y: 178, size: 17)
        label("目前執行的輸入法版本", y: 148, size: 13, color: .secondaryLabelColor)
        label("以 OpenVanilla 為基礎，使用 Rust 核心。", y: 81, size: 13, color: .secondaryLabelColor)
        label("注音查字資料：小麥注音（McBopomofo）。", y: 56, size: 13, color: .secondaryLabelColor)
        label("感謝行列碼表及相關開源專案的貢獻。", y: 31, size: 13, color: .secondaryLabelColor)
        if version != BuildVersion.version || build != BuildVersion.build {
            label("新版已安裝，重新登入後生效。", y: 123, size: 13, color: .secondaryLabelColor)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
