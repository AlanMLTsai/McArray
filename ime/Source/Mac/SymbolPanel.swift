import AppKit
import CoreText

enum SymbolGlyph {
    private static var availability: [String: Bool] = [:]
    static func isAvailable(_ value: String) -> Bool {
        if let cached = availability[value] { return cached }
        let font = CTFontCreateForString(NSFont.systemFont(ofSize: 32), value as CFString,
                                        CFRange(location: 0, length: (value as NSString).length))
        let codes = Array(value.unicodeScalars.filter { $0.value != 0xFE0E && $0.value != 0xFE0F }
            .map(String.init).joined().utf16)
        var glyphs = [CGGlyph](repeating: 0, count: codes.count)
        let available = !(CTFontCopyPostScriptName(font) as String).contains("LastResort") &&
            CTFontGetGlyphsForCharacters(font, codes, &glyphs, codes.count)
        availability[value] = available
        return available
    }
    static func code(_ value: String) -> String {
        value.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
    }
}

private final class SymbolSurface: NSVisualEffectView {
    weak var owner: SymbolPanel?
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        DispatchQueue.main.async { [weak self] in self?.owner?.appearanceChanged() }
    }
}

private final class SymbolWindow: NSPanel {
    weak var owner: SymbolPanel?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        if owner?.routeWindowEvent(event) != true { super.sendEvent(event) }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        owner?.routeWindowEvent(event) == true || super.performKeyEquivalent(with: event)
    }
    override func resignKey() {
        super.resignKey()
        owner?.cancel()
    }
}

private final class SymbolDragHandle: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func draw(_ dirtyRect: NSRect) {
        ("麥香行列 ／ 符號" as NSString).draw(at: NSPoint(x: 0, y: 6), withAttributes: [
            .font: NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor.labelColor])
    }
}

@objc(A30SymbolPanel)
final class SymbolPanel: NSObject {
    @objc private(set) var panel: NSPanel?
    @objc var isOpen: Bool { panel?.isVisible == true }
    private(set) var model: SymbolPanelModel?
    private var selected: ((String) -> Void)?
    private var dateAction: (() -> Void)?
    private var workspaceObserver: NSObjectProtocol?
    private var buttons: [String: NSButton] = [:]
    private var focus = "grid"
    private var order: [String] = []
    private var anchor = NSRect.zero
    private var renderedTheme: NSAppearance.Name?
    private var originalPID: pid_t?
    private var takingFocus = false

    // Nonactivating panels take keyboard focus without activating the IME app.
    // IMK can deactivate the text client during this temporary focus transfer.
    @objc var ownsKeyboardFocus: Bool {
        isOpen && (takingFocus || panel?.isKeyWindow == true) &&
            NSWorkspace.shared.frontmostApplication?.processIdentifier == originalPID
    }

    @objc func cancel() {
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceObserver = nil
        }
        (panel as? SymbolWindow)?.owner = nil
        panel?.orderOut(nil); panel?.close(); panel = nil
        selected = nil; dateAction = nil; buttons = [:]; model = nil
        originalPID = nil; takingFocus = false
    }
    deinit { cancel() }

    @objc(openAt:selected:date:)
    func open(at anchor: NSRect, selected: @escaping (String) -> Void, date: @escaping () -> Void) {
        cancel(); self.anchor = anchor
        self.selected = selected; dateAction = date; focus = "grid"
        model = SymbolPanelModel(categories: SymbolCatalog.categories,
                                 store: FavoriteSymbolStore(categories: SymbolCatalog.categories))
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
        let frame = DateTimeMenu.frame(size: NSSize(width: 760, height: 600), anchor: anchor, visible: visible)
        let window = SymbolWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.hidesOnDeactivate = false
        window.level = .popUpMenu; window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = true
        window.isMovable = true; window.isMovableByWindowBackground = false
        window.becomesKeyOnlyIfNeeded = false; window.owner = self
        window.title = "麥香行列 符號"
        panel = window
        originalPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.processIdentifier != self?.originalPID { self?.cancel() }
            }
        render()
        takingFocus = true
        window.makeKeyAndOrderFront(nil)
        takingFocus = false
    }

    fileprivate func routeWindowEvent(_ event: NSEvent) -> Bool {
        guard isOpen else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .capsLock])
        if event.type == .flagsChanged {
            // Release focus before the next shortcut key reaches the host app.
            if !modifiers.intersection([.command, .option, .capsLock]).isEmpty { cancel() }
            return true
        }
        guard event.type == .keyDown else { return false }
        let chars = event.charactersIgnoringModifiers ?? ""
        let resize = modifiers == .control && ["=", "+", "-"].contains(chars)
        if !modifiers.isEmpty && !resize { cancel(); return true }
        return handleKeyEvent(event)
    }

    private func finish(_ value: String) {
        let action = selected; cancel(); action?(value)
    }
    private func date() {
        let action = dateAction; cancel(); action?()
    }
    @objc private func clicked(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        activate(id)
    }
    private func activate(_ id: String) {
        guard isOpen, let model else { return }
        if id.hasPrefix("category-"), let index = Int(id.dropFirst(9)) {
            model.chooseCategory(index); focus = "categories"
        } else if id.hasPrefix("symbol-"), let index = Int(id.dropFirst(7)) {
            model.selection = index; focus = "grid"
            if !model.editing {
                if let value = model.selectedValue { finish(value); return }
                model.status = "這格尚未放入符號，可按「管理常用」加入。"
            }
        } else {
            switch id {
            case "manage": model.beginEditing(); focus = "grid"
            case "save": _ = model.save(); focus = "grid"
            case "cancel": model.cancelEditing(); focus = "grid"
            case "add": model.addSelected(); focus = "grid"
            case "replace": model.replaceSelected(); focus = "grid"
            case "remove": model.removeSelected()
            case "back": model.swapSelected(-1)
            case "forward": model.swapSelected(1)
            case "previous": model.changePage(-1)
            case "next": model.changePage(1)
            case "smaller": model.resize(-2)
            case "larger": model.resize(2)
            case "date": if !model.editing { date(); return }
            case "close": cancel(); return
            default: break
            }
        }
        render()
    }

    @objc(handleKeyEvent:)
    func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard isOpen, let model else { return false }
        let chars = event.charactersIgnoringModifiers ?? event.characters ?? ""
        let flags = event.modifierFlags
        if flags.contains(.control), ["=", "+", "-"].contains(chars) {
            model.resize(chars == "-" ? -2 : 2); render(); return true
        }
        if event.keyCode == 53 || chars == "\u{1b}" {
            if model.editing { model.cancelEditing(); focus = "grid"; render() } else { cancel() }
            return true
        }
        if event.keyCode == 48 || chars == "\t" || chars == "\u{19}" {
            let index = order.firstIndex(of: focus) ?? 0
            let offset = flags.contains(.shift) ? -1 : 1
            focus = order[(index + offset + order.count) % order.count]; render(); return true
        }
        let code = chars.unicodeScalars.first?.value ?? 0
        let arrow: Int? = [0xF700: -5, 0xF701: 5, 0xF702: -1, 0xF703: 1][Int(code)]
        if let delta = arrow {
            if focus == "categories" {
                if delta == 1 { focus = "grid" }
                else if delta == -5 || delta == 5 { model.chooseCategory(min(max(0, model.category + (delta < 0 ? -1 : 1)), model.categories.count)) }
            } else if focus == "grid" { model.move(delta) }
            render(); return true
        }
        if code == 0xF72C || code == 0xF72D {
            model.changePage(code == 0xF72C ? -1 : 1); render(); return true
        }
        if chars == " " {
            if focus == "grid" { model.changePage(1, wrap: true); render() }
            else if focus != "categories", !event.isARepeat { activate(focus) }
            return true
        }
        if event.isARepeat { return true }
        if chars == "\r" || chars == "\u{3}" {
            if focus == "categories" { focus = "grid"; render() }
            else if focus == "grid" { activate("symbol-\(model.selection)") }
            else { activate(focus) }
            return true
        }
        if !model.editing, !flags.contains(.shift), chars == "`" { finish("`"); return true }
        if !model.editing, !flags.contains(.shift), chars.lowercased() == "d" { date(); return true }
        if model.category == 0, !flags.contains(.shift), chars.count == 1,
           let digit = Int(chars), (0...9).contains(digit) {
            activate("symbol-\((digit + 9) % 10)"); return true
        }
        model.status = model.editing ? "目前正在管理常用符號；請儲存或取消修改。" : "請選取符號，或按 Esc 取消後繼續打字。"
        render(); return true
    }

    private func render() {
        guard let window = panel else { return }
        renderedTheme = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        window.effectiveAppearance.performAsCurrentDrawingAppearance { renderContents(window) }
    }

    fileprivate func appearanceChanged() {
        guard let window = panel,
              window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != renderedTheme else { return }
        render()
    }

    private func renderContents(_ window: NSPanel) {
        guard let model else { return }
        let width = max(760, window.frame.width), height = max(600, window.frame.height)
        let surface = SymbolSurface(frame: NSRect(origin: .zero, size: window.frame.size))
        surface.owner = self
        surface.bounds = NSRect(x: 0, y: 0, width: width, height: height)
        surface.material = .popover; surface.blendingMode = .behindWindow; surface.state = .active
        surface.wantsLayer = true; surface.layer?.cornerRadius = 10; surface.layer?.masksToBounds = true
        window.contentView = surface; buttons = [:]; order = ["categories", "grid"]
        func label(_ text: String, _ frame: NSRect, size: CGFloat = 13, color: NSColor = .labelColor) {
            let view = NSTextField(wrappingLabelWithString: text)
            view.font = .systemFont(ofSize: size); view.textColor = color; view.frame = frame
            view.setAccessibilityLabel(text); surface.addSubview(view)
        }
        func button(_ id: String, _ text: String, _ frame: NSRect, enabled: Bool = true,
                    size: CGFloat = 13, highlighted: Bool = false, tab: Bool = false) {
            let view = NSButton(title: text, target: self, action: #selector(clicked(_:)))
            view.identifier = NSUserInterfaceItemIdentifier(id); view.frame = frame
            view.font = .systemFont(ofSize: size); view.bezelStyle = .regularSquare
            view.isBordered = false; view.isEnabled = enabled; view.wantsLayer = true
            view.layer?.cornerRadius = 5
            view.layer?.backgroundColor = (highlighted ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.24) : NSColor.controlBackgroundColor.withAlphaComponent(0.6)).cgColor
            view.layer?.borderColor = (focus == id || (highlighted && ((id.hasPrefix("symbol-") && focus == "grid") || (id.hasPrefix("category-") && focus == "categories")))) ? NSColor.keyboardFocusIndicatorColor.cgColor : NSColor.separatorColor.cgColor
            view.layer?.borderWidth = highlighted || focus == id ? 2 : 0.5
            view.setAccessibilityLabel(text); surface.addSubview(view); buttons[id] = view
            if tab && enabled { order.append(id) }
        }
        let handle = SymbolDragHandle(frame: NSRect(x: 16, y: height - 48, width: 160, height: 36))
        handle.identifier = NSUserInterfaceItemIdentifier("drag-title")
        handle.toolTip = "拖曳標題可移動視窗"
        handle.setAccessibilityLabel("麥香行列 符號，拖曳標題可移動視窗")
        surface.addSubview(handle)
        let mainX: CGFloat = min(182, width * 0.25)
        let mainWidth = width - mainX - 16
        label(model.title + (model.editing ? " · 管理中" : ""), NSRect(x: mainX, y: height - 80, width: mainWidth, height: 25), size: 16)
        let categoryStep = min(26, (height - 150) / 16)
        for index in 0...model.categories.count {
            let title = index == 0 ? "常用首頁" : model.categories[index - 1].name
            button("category-\(index)", title, NSRect(x: 12, y: height - 86 - CGFloat(index) * categoryStep,
                                                    width: mainX - 26, height: categoryStep - 2),
                   size: 12, highlighted: model.category == index)
        }
        let gridHeight = max(180, height - 270)
        let cellWidth = (mainWidth - 24) / 5, cellHeight = (gridHeight - 30) / 6
        for (index, value) in model.pageValues.enumerated() {
            let frame = NSRect(x: mainX + CGFloat(index % 5) * (cellWidth + 6),
                               y: height - 94 - CGFloat(index / 5 + 1) * (cellHeight + 6),
                               width: cellWidth, height: cellHeight)
            let glyph = value ?? "空"
            let missing = value.map { !SymbolGlyph.isAvailable($0) } ?? false
            button("symbol-\(index)", missing ? SymbolGlyph.code(glyph) : glyph, frame,
                   size: missing ? 12 : min(CGFloat(model.pointSize), cellHeight - 13),
                   highlighted: model.selection == index)
            if missing, let view = buttons["symbol-\(index)"] {
                let caption = NSTextField(labelWithString: "字型未支援")
                caption.frame = NSRect(x: 2, y: 2, width: cellWidth - 4, height: 13)
                caption.font = .systemFont(ofSize: 10); caption.textColor = .secondaryLabelColor
                caption.alignment = .center; view.addSubview(caption)
                view.toolTip = "目前字型無法顯示 \(SymbolGlyph.code(glyph))，仍可選取並輸入原符號。"
                view.setAccessibilityLabel(view.toolTip!)
            }
            if model.category == 0, let view = buttons["symbol-\(index)"] {
                let number = NSTextField(labelWithString: "\((index + 1) % 10)")
                number.frame = NSRect(x: 4, y: max(0, cellHeight - 17), width: 12, height: 14)
                number.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
                number.textColor = .secondaryLabelColor; view.addSubview(number)
                view.setAccessibilityLabel("第 \((index + 1) % 10) 格：\(glyph)")
            }
        }
        label("\(model.values.compactMap { $0 }.count) 個符號　\(model.page + 1) / \(model.pageCount) 頁",
              NSRect(x: mainX, y: 132, width: mainWidth - 190, height: 22), color: .secondaryLabelColor)
        button("previous", "上一頁", NSRect(x: width - 190, y: 130, width: 80, height: 26), enabled: model.page > 0, tab: true)
        button("next", "下一頁", NSRect(x: width - 100, y: 130, width: 80, height: 26), enabled: model.page + 1 < model.pageCount, tab: true)
        if model.editing {
            let actions: [(String, String, Bool)]
            if model.category == 0 {
                actions = model.replacement != nil ? [("replace", "替換此格", true)] : [
                    ("remove", "移除", model.selectedValue != nil), ("back", "往前", model.selection > 0),
                    ("forward", "往後", model.selection < 9)]
            } else { actions = [("add", "加入常用", model.selectedValue != nil)] }
            for (index, action) in actions.enumerated() {
                button(action.0, action.1, NSRect(x: mainX + CGFloat(index) * 84, y: 90, width: 78, height: 28), enabled: action.2, tab: true)
            }
            button("save", "儲存", NSRect(x: width - 164, y: height - 44, width: 68, height: 28), enabled: model.replacement == nil, tab: true)
            button("cancel", "取消", NSRect(x: width - 88, y: height - 44, width: 68, height: 28), tab: true)
        } else {
            button("manage", "管理常用", NSRect(x: width - 238, y: height - 44, width: 100, height: 28), enabled: model.canSave, tab: true)
            button("date", "D 日期／時間", NSRect(x: width - 130, y: height - 44, width: 114, height: 28), tab: true)
        }
        button("smaller", "字－", NSRect(x: mainX, y: height - 44, width: 48, height: 28), enabled: model.pointSize > 24, tab: true)
        button("larger", "字＋", NSRect(x: mainX + 54, y: height - 44, width: 48, height: 28), enabled: model.pointSize < 40, tab: true)
        button("close", "關閉", NSRect(x: width - 88, y: 90, width: 68, height: 28), tab: true)
        label(model.status, NSRect(x: 16, y: 39, width: width - 32, height: 40), size: 12, color: .secondaryLabelColor)
        let hint = model.editing ? "Tab 切換操作區　方向鍵選取　Enter 操作　Esc 取消修改" : "首頁 1–0　方向鍵選字／Enter 輸入　Tab 切換操作區　空白換頁　Esc 取消"
        label(hint + "　拖曳標題移動", NSRect(x: 16, y: 10, width: width - 32, height: 22), size: 11, color: .secondaryLabelColor)
        if !order.contains(focus) { focus = "grid" }
        window.displayIfNeeded()
    }
}
