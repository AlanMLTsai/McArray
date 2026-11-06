import Cocoa

/// Handle zoom before the focused field or the input method can consume it.
final class LookupWindow: NSWindow {
    var changeResultFont: ((CGFloat) -> Void)?

    private func handleResultZoom(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.control, .option, .command, .shift])
        guard event.type == .keyDown, flags == .control || flags == [.control, .shift] else { return false }
        let key = event.charactersIgnoringModifiers ?? ""
        if key == "=" || key == "+" {
            changeResultFont?(2); return true
        }
        if key == "-" {
            changeResultFont?(-2); return true
        }
        return false
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleResultZoom(event) || super.performKeyEquivalent(with: event)
    }
    override func sendEvent(_ event: NSEvent) {
        if !handleResultZoom(event) { super.sendEvent(event) }
    }
}

/// This view deliberately has no input context: its keys never pass through
/// the active Array input method, and it never changes the system input source.
final class PhoneticInputView: NSView {
    static let keys = Array("1qaz2wsxedcrfv5tgbyhnujm8ik,9ol.0p;/-3467")
    static let symbols = Array("ㄅㄆㄇㄈㄉㄊㄋㄌㄍㄎㄏㄐㄑㄒㄓㄔㄕㄖㄗㄘㄙㄧㄨㄩㄚㄛㄜㄝㄞㄟㄠㄡㄢㄣㄤㄥㄦˇˋˊ˙")
    var keys = ""
    var firstTone = false
    var replaceOnType = false
    var changed: (() -> Void)?
    var navigate: ((UInt16) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override var inputContext: NSTextInputContext? { nil }
    var reading: String {
        keys.compactMap { c in Self.keys.firstIndex(of: c).map { String(Self.symbols[$0]) } }.joined()
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        let rect = bounds.insetBy(dx: 2, dy: 2)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        path.fill()
        (window?.firstResponder === self ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 2; path.stroke()
        let displayed = keys.isEmpty ? "在這裡按注音鍵" : reading + (firstTone ? "（一聲）" : "")
        (displayed as NSString).draw(at: NSPoint(x: 14, y: 10), withAttributes: [
            .font: NSFont.systemFont(ofSize: 22),
            .foregroundColor: keys.isEmpty ? NSColor.placeholderTextColor : NSColor.labelColor
        ])
    }
    func clear() { keys = ""; firstTone = false; replaceOnType = false; update() }
    private func update() {
        needsDisplay = true
        setAccessibilityValue(reading)
        changed?()
    }
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": selectAll(nil)
            case "v": paste(nil)
            case "c": copy(nil)
            default: super.keyDown(with: event)
            }
            return
        }
        switch event.keyCode {
        case 53: window?.performClose(nil)
        case 51, 117:
            if replaceOnType { clear() }
            else if firstTone { firstTone = false; update() }
            else if !keys.isEmpty { keys.removeLast(); update() }
        case 48: window?.selectNextKeyView(self)
        case 123, 124, 125, 126: navigate?(event.keyCode)
        case 36, 76, 49:
            guard !keys.isEmpty else { return }
            if let last = keys.last, "3467".contains(last) { keys.removeLast() }
            firstTone = true; update()
        default:
            guard !modifiers.contains(.control), !modifiers.contains(.option),
                let value = event.charactersIgnoringModifiers?.lowercased(), value.count == 1,
                let key = value.first, Self.keys.contains(key) else { NSSound.beep(); return }
            if replaceOnType { keys = ""; replaceOnType = false }
            if "3467".contains(key) {
                if let last = keys.last, "3467".contains(last) { keys.removeLast() }
                guard !keys.isEmpty else { NSSound.beep(); return }
            } else if let last = keys.last, "3467".contains(last) {
                // A new syllable starts after a completed tone.
                keys = ""
            } else if firstTone { keys = "" }
            guard keys.count < 5 else { NSSound.beep(); return }
            keys.append(key); firstTone = false; update()
        }
    }
    override func selectAll(_ sender: Any?) { replaceOnType = true; needsDisplay = true }
    @objc func copy(_ sender: Any?) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(reading, forType: .string)
    }
    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string), text.count <= 8 else { NSSound.beep(); return }
        var input = ""
        for c in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            if let index = Self.symbols.firstIndex(of: c) { input.append(Self.keys[index]) }
            else if Self.keys.contains(c) { input.append(c) }
            else { NSSound.beep(); return }
        }
        if input.first == "7" { input.removeFirst(); input.append("7") }
        guard input.count <= 5 else { NSSound.beep(); return }
        keys = input; firstTone = false; replaceOnType = false; update()
    }
}

final class LookupWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    struct Match { let character: String; let reading: String }
    let lookup = CodeLookup(phonetic: true)
    let mode = NSSegmentedControl(labels: ["注音查字", "貼字查碼"], trackingMode: .selectOne, target: nil, action: nil)
    let phonetic = PhoneticInputView()
    let pasteField = NSTextField()
    let table = NSTableView()
    let detail = NSTextView()
    let status = NSTextField(wrappingLabelWithString: "")
    let instructions = NSTextField(wrappingLabelWithString: "")
    let pageLabel = NSTextField(labelWithString: "")
    let previous = NSButton(title: "上一頁", target: nil, action: nil)
    let next = NSButton(title: "下一頁", target: nil, action: nil)
    let smaller = NSButton(title: "縮小", target: nil, action: nil)
    let larger = NSButton(title: "放大", target: nil, action: nil)
    let fontSizeLabel = NSTextField(labelWithString: "")
    private(set) var resultFontSize = CodeLookup.resultFontSize
    var matches: [Match] = []
    var page = 0
    let pageSize = 10
    private let inputStack = NSStackView()

    init() {
        let window = LookupWindow(contentRect: NSRect(x: 0, y: 0, width: 730, height: 600),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "行列查碼"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.changeResultFont = { [weak self] amount in self?.changeResultFont(by: amount) }
        buildInterface(window)
        refreshMode()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildInterface(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        let root = NSStackView(); root.orientation = .vertical; root.alignment = .leading; root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            root.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18)
        ])
        mode.selectedSegment = 0; mode.target = self; mode.action = #selector(modeChanged)
        root.addArrangedSubview(mode)
        instructions.font = .systemFont(ofSize: 12); instructions.textColor = .secondaryLabelColor
        root.addArrangedSubview(instructions)
        inputStack.orientation = .vertical; inputStack.alignment = .leading; inputStack.spacing = 0
        phonetic.translatesAutoresizingMaskIntoConstraints = false
        phonetic.setAccessibilityElement(true); phonetic.setAccessibilityRole(.textField)
        phonetic.setAccessibilityLabel("標準注音鍵盤查字")
        phonetic.heightAnchor.constraint(equalToConstant: 52).isActive = true
        pasteField.placeholderString = "輸入或貼上要查的字，例如：病她哈𠀀"
        pasteField.font = .systemFont(ofSize: 22); pasteField.delegate = self
        pasteField.setAccessibilityLabel("貼字查碼")
        inputStack.addArrangedSubview(phonetic); inputStack.addArrangedSubview(pasteField)
        root.addArrangedSubview(inputStack)
        phonetic.widthAnchor.constraint(equalTo: inputStack.widthAnchor).isActive = true
        pasteField.widthAnchor.constraint(equalTo: inputStack.widthAnchor).isActive = true
        let clear = NSButton(title: "清除", target: self, action: #selector(clearInput))
        let commandRow = NSStackView(views: [clear, status]); commandRow.spacing = 12
        status.font = .systemFont(ofSize: 12); status.textColor = .secondaryLabelColor
        root.addArrangedSubview(commandRow)
        let body = NSStackView(); body.orientation = .horizontal; body.alignment = .top; body.spacing = 18
        let candidateScroll = NSScrollView(); candidateScroll.borderType = .bezelBorder
        candidateScroll.hasVerticalScroller = true; candidateScroll.documentView = table
        for (identifier, title, width) in [("character", "字", 52.0), ("reading", "讀音", 126.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title; column.width = width; table.addTableColumn(column)
        }
        table.rowHeight = 28; table.headerView = NSTableHeaderView(); table.dataSource = self; table.delegate = self
        table.allowsEmptySelection = false; table.allowsMultipleSelection = false
        table.setAccessibilityLabel("查字結果")
        let detailScroll = NSScrollView(); detailScroll.borderType = .bezelBorder; detailScroll.hasVerticalScroller = true
        detail.isEditable = false; detail.isSelectable = true; detail.drawsBackground = true
        detail.textContainerInset = NSSize(width: 12, height: 12)
        detail.isHorizontallyResizable = false; detail.isVerticallyResizable = true
        detail.autoresizingMask = [.width]; detail.textContainer?.widthTracksTextView = true
        detail.setAccessibilityLabel("行列碼查詢結果")
        detailScroll.documentView = detail
        smaller.target = self; smaller.action = #selector(shrinkResultFont)
        larger.target = self; larger.action = #selector(enlargeResultFont)
        smaller.toolTip = "縮小結果字體（Control＋－）"
        larger.toolTip = "放大結果字體（Control＋＝）"
        let fontControls = NSStackView(views: [fontSizeLabel, smaller, larger]); fontControls.spacing = 8
        let resultColumn = NSStackView(views: [fontControls, detailScroll])
        resultColumn.orientation = .vertical; resultColumn.alignment = .leading; resultColumn.spacing = 8
        detailScroll.widthAnchor.constraint(equalTo: resultColumn.widthAnchor).isActive = true
        updateFontControls()
        body.addArrangedSubview(candidateScroll); body.addArrangedSubview(resultColumn)
        candidateScroll.widthAnchor.constraint(equalToConstant: 210).isActive = true
        resultColumn.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -228).isActive = true
        candidateScroll.heightAnchor.constraint(equalTo: body.heightAnchor).isActive = true
        resultColumn.heightAnchor.constraint(equalTo: body.heightAnchor).isActive = true
        body.heightAnchor.constraint(greaterThanOrEqualToConstant: 290).isActive = true
        root.addArrangedSubview(body)
        previous.target = self; previous.action = #selector(previousPage)
        next.target = self; next.action = #selector(nextPage)
        let paging = NSStackView(views: [previous, pageLabel, next]); paging.spacing = 12
        root.addArrangedSubview(paging)
        let footer = NSTextField(wrappingLabelWithString: "查詢在本機完成，不會自動送字或保存查詢紀錄。看完可按 Esc 關閉，再回原文件輸入。")
        footer.font = .systemFont(ofSize: 11); footer.textColor = .secondaryLabelColor
        root.addArrangedSubview(footer)
        for view in [instructions, inputStack, commandRow, body, footer] {
            view.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        }
        phonetic.nextKeyView = table; table.nextKeyView = detail; detail.nextKeyView = phonetic
        phonetic.changed = { [weak self] in self?.search() }
        phonetic.navigate = { [weak self] key in self?.navigate(key) }
    }

    func focusInput() {
        let target: NSView = mode.selectedSegment == 0 ? phonetic : pasteField
        window?.initialFirstResponder = target
        window?.makeFirstResponder(target)
    }
    @objc func modeChanged() { refreshMode() }
    func refreshMode() {
        let phoneticMode = mode.selectedSegment == 0
        phonetic.isHidden = !phoneticMode; pasteField.isHidden = phoneticMode
        instructions.stringValue = phoneticMode
            ? "直接按標準注音鍵。空白＝一聲；未加聲調會列出各聲調。↑↓選字，←→換頁。"
            : "可一次貼入多個字，再從左側選字。最多 64 個不同字；查不到時會明確標示。"
        search(); focusInput()
    }
    @objc func clearInput() { pasteField.stringValue = ""; phonetic.clear(); search(); focusInput() }
    func controlTextDidChange(_ obj: Notification) { search() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { window?.performClose(nil); return true }
        return false
    }
    override func cancelOperation(_ sender: Any?) { window?.performClose(sender) }

    func search() {
        matches = []; page = 0
        if let error = lookup.error { status.stringValue = error; reloadPage(); return }
        if mode.selectedSegment == 0 {
            if let raw = lookup.query(phonetic.keys, mode: phonetic.firstTone ? 2 : 3) {
                matches = raw.split(separator: "\n").compactMap { line in
                    let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
                    return fields.count == 3 ? Match(character: String(fields[0]), reading: String(fields[1])) : nil
                }
            }
            status.stringValue = phonetic.keys.isEmpty ? "例如「病」：按 1、U、／、4（ㄅㄧㄥˋ）。"
                : matches.isEmpty ? "此讀音查不到字，請檢查注音與聲調。" : "找到 \(matches.count) 個讀音與漢字組合。"
        } else {
            var seen = Set<String>()
            for char in pasteField.stringValue.prefix(4096) where !char.isWhitespace {
                let value = String(char)
                if seen.insert(value).inserted {
                    let readings = lookup.query(value, mode: 4)?.split(separator: "\n").map(String.init) ?? []
                    matches.append(Match(character: value, reading: readings.isEmpty ? "未收錄讀音" : readings.joined(separator: "、")))
                }
                if matches.count == 64 { break }
            }
            status.stringValue = matches.isEmpty ? "貼字查碼不需要知道讀音。" : "列出 \(matches.count) 個不同字\(matches.count == 64 ? "（最多 64 個；其餘請分批查詢）" : "")。"
        }
        reloadPage()
    }
    var pageCount: Int { max(1, (matches.count + pageSize - 1) / pageSize) }
    func reloadPage() {
        page = min(max(0, page), pageCount - 1)
        table.reloadData()
        previous.isEnabled = page > 0; next.isEnabled = page + 1 < pageCount
        pageLabel.stringValue = matches.isEmpty ? "沒有查詢結果" : "第 \(page + 1)／\(pageCount) 頁"
        if numberOfRows(in: table) > 0 { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        showDetail()
    }
    @objc func previousPage() { page -= 1; reloadPage() }
    @objc func nextPage() { page += 1; reloadPage() }
    func navigate(_ key: UInt16) {
        switch key {
        case 123: previousPage()
        case 124: nextPage()
        case 125, 126:
            let index = page * pageSize + max(0, table.selectedRow) + (key == 125 ? 1 : -1)
            guard matches.indices.contains(index) else { return }
            let newPage = index / pageSize
            if page != newPage { page = newPage; reloadPage() }
            table.selectRowIndexes(IndexSet(integer: index % pageSize), byExtendingSelection: false)
            showDetail()
        default: break
        }
    }
    func numberOfRows(in tableView: NSTableView) -> Int { min(pageSize, max(0, matches.count - page * pageSize)) }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        let index = page * pageSize + row
        guard matches.indices.contains(index) else { return 28 }
        let width = max(20, (table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("reading"))?.width ?? 126) - 4)
        let text = matches[index].reading.replacingOccurrences(of: "、", with: "\n")
        let bounds = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: NSFont.systemFont(ofSize: 15)])
        return max(28, ceil(bounds.height) + 8)
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let index = page * pageSize + row
        guard matches.indices.contains(index) else { return nil }
        let characterColumn = tableColumn?.identifier.rawValue == "character"
        let field = characterColumn ? NSTextField(labelWithString: matches[index].character)
            : NSTextField(wrappingLabelWithString: matches[index].reading.replacingOccurrences(of: "、", with: "\n"))
        field.font = .systemFont(ofSize: characterColumn ? 22 : 15)
        field.toolTip = field.stringValue
        return field
    }
    func tableViewSelectionDidChange(_ notification: Notification) { showDetail() }
    func showDetail() {
        let index = page * pageSize + table.selectedRow
        guard table.selectedRow >= 0, matches.indices.contains(index) else {
            setDetail("從左側選一個字，就會顯示一般碼、簡碼及特別碼。")
            return
        }
        let match = matches[index]
        guard let raw = lookup.query(match.character, mode: 0), !raw.isEmpty else {
            setDetail("\(match.character)　\(match.reading)\n\n目前行列碼表查不到此字。\n\n讀音與行列碼分別依現有資料列出；本工具不推測字碼或讀音。")
            return
        }
        let rows = raw.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }.filter { $0.count == 4 }
        var text = "\(match.character)\(match.reading.isEmpty ? "" : "　" + match.reading)\n"
        for (kind, title) in [("0", "一般碼"), ("1", "簡碼"), ("2", "特別碼"), ("3", "符號選單")] {
            let group = rows.filter { $0[0] == kind }
            if kind == "3" && group.isEmpty { continue }
            text += "\n\(title)\n"
            if group.isEmpty { text += "未收錄\n" }
            for row in group {
                text += row[3]
                if kind == "1" { text += "　第 \(row[2]) 位（按 \(row[2] == "10" ? "0" : row[2])）" }
                if kind == "3", let position = Int(row[2]) {
                    text += "　第 \((position - 1) / 10 + 1) 頁第 \((position - 1) % 10 + 1) 位"
                }
                text += "\n"
            }
        }
        text += "\n↑ 上排　− 中排　↓ 下排\n同一組碼可能同時列於一般碼與特別碼。"
        setDetail(text)
    }
    private func setDetail(_ text: String) {
        let style = NSMutableParagraphStyle(); style.lineSpacing = 3
        detail.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: resultFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: style
        ]))
        detail.scrollToBeginningOfDocument(nil)
    }

    @objc func shrinkResultFont() { changeResultFont(by: -2) }
    @objc func enlargeResultFont() { changeResultFont(by: 2) }
    func changeResultFont(by amount: CGFloat) {
        let value = min(CodeLookup.resultFontRange.upperBound, max(CodeLookup.resultFontRange.lowerBound, resultFontSize + amount))
        guard value != resultFontSize else { return }
        resultFontSize = value
        CodeLookup.resultFontSize = value
        if let storage = detail.textStorage {
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: value), range: NSRange(location: 0, length: storage.length))
        }
        updateFontControls()
    }
    private func updateFontControls() {
        fontSizeLabel.stringValue = "結果字體：\(Int(resultFontSize))"
        smaller.isEnabled = resultFontSize > CodeLookup.resultFontRange.lowerBound
        larger.isEnabled = resultFontSize < CodeLookup.resultFontRange.upperBound
    }
}
