import AppKit

private final class DateTimePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@objc(A30DateTimeMenu)
final class DateTimeMenu: NSObject {
    @objc private(set) var entries: [String] = []
    @objc private(set) var panel: NSPanel?
    @objc var isOpen: Bool { panel?.isVisible == true }

    @objc func cancel() {
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        entries = []
    }

    @objc func takeSelection(_ index: Int) -> String? {
        guard isOpen, entries.indices.contains(index) else { return nil }
        let value = entries[index]
        cancel()
        return value
    }

    static func frame(size: NSSize, anchor: NSRect, visible: NSRect) -> NSRect {
        let bounds = visible.insetBy(dx: 8, dy: 8)
        let width = min(size.width, bounds.width), height = min(size.height, bounds.height)
        let x = min(max(anchor.minX, bounds.minX), bounds.maxX - width)
        let below = anchor.minY - height - 4
        let preferred = below >= bounds.minY ? below : anchor.maxY + 4
        let y = min(max(preferred, bounds.minY), bounds.maxY - height)
        return NSRect(x: x, y: y, width: width, height: height)
    }

    @objc func open(at date: Date, timeZone: TimeZone, anchor: NSRect) {
        cancel()
        entries = DateTimeFormats.entries(at: date, timeZone: timeZone)
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        var pointSize: CGFloat = 22
        func textWidth() -> CGFloat {
            entries.map { ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: pointSize)]).width }.max() ?? 0
        }
        while pointSize > 10 && (textWidth() + 80 > visible.width - 16 || (pointSize + 12) * 8 + 72 > visible.height - 16) {
            pointSize -= 1
        }
        let rowHeight = pointSize + 12
        let size = NSSize(width: max(320, ceil(textWidth()) + 80), height: rowHeight * 8 + 72)
        let panel = DateTimePanel(contentRect: Self.frame(size: size, anchor: anchor, visible: visible),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.title = "日期／時間"
        let view = NSVisualEffectView(frame: NSRect(origin: .zero, size: panel.frame.size))
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        view.layer?.masksToBounds = true
        panel.contentView = view
        func label(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, font: NSFont, color: NSColor = .labelColor) {
            let field = NSTextField(labelWithString: text)
            field.frame = NSRect(x: x, y: y, width: width, height: font.pointSize + 6)
            field.font = font
            field.textColor = color
            field.setAccessibilityLabel(text)
            view.addSubview(field)
        }
        label("日期／時間", x: 18, y: view.bounds.height - 36, width: view.bounds.width - 36,
              font: .systemFont(ofSize: 15, weight: .semibold))
        for (index, text) in entries.enumerated() {
            let y = view.bounds.height - 42 - rowHeight * CGFloat(index + 1)
            label("\(index + 1)", x: 18, y: y, width: 26,
                  font: .monospacedDigitSystemFont(ofSize: pointSize, weight: .medium), color: .secondaryLabelColor)
            label(text, x: 52, y: y, width: view.bounds.width - 66, font: .systemFont(ofSize: pointSize))
        }
        label("按 1–8 插入　Esc 取消", x: 18, y: 7, width: view.bounds.width - 36,
              font: .systemFont(ofSize: 12), color: .secondaryLabelColor)
        self.panel = panel
        panel.orderFrontRegardless()
    }
}
