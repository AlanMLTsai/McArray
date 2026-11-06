import Cocoa
import UniformTypeIdentifiers

/// AppKit sheets do not use the normal title-bar close path.
final class PhraseImportPanel: NSPanel {
    var onClose: (() -> Void)?
    override func performClose(_ sender: Any?) { onClose?() }
    override func cancelOperation(_ sender: Any?) { onClose?() }
}

final class PhraseImportWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let store: PersonalPhraseStore
    let suggestions: PhraseSuggestions
    let input = NSTextView()
    let table = NSTableView()
    let phraseField = NSTextField()
    let codeInput = PhraseCodeInput(frame: .zero)
    let suggestionMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    let detail = NSTextField(wrappingLabelWithString: "")
    let status = NSTextField(wrappingLabelWithString: "")
    let previewButton = NSButton(title: "預覽詞碼", target: nil, action: nil)
    let importButton = NSButton(title: "匯入", target: nil, action: nil)
    let fileButton = NSButton(title: "選取文字檔…", target: nil, action: nil)
    private let inputView = NSView()
    private let previewView = NSView()
    private let backButton = NSButton(title: "返回文字", target: nil, action: nil)
    private(set) var rows: [PhraseImportRow] = []
    private(set) var plan = PhraseImportPlan()
    private(set) var generating = false
    private var task: Task<Void, Never>?
    private var finishing = false
    private var refreshingTable = false
    var onFinish: ((PhraseImportPlan?) -> Void)?

    init(store: PersonalPhraseStore, suggestions: PhraseSuggestions) {
        self.store = store; self.suggestions = suggestions
        let panel = PhraseImportPanel(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "批次匯入個人詞庫"; panel.isReleasedWhenClosed = false
        super.init(window: panel)
        panel.delegate = self
        panel.onClose = { [weak self] in self?.cancelImport() }
        let content = panel.contentView!
        func put(_ view: NSView, _ rect: NSRect, in parent: NSView? = nil) {
            view.frame = rect; (parent ?? content).addSubview(view)
        }
        let title = NSTextField(labelWithString: "批次匯入個人詞庫")
        title.font = .systemFont(ofSize: 24, weight: .semibold)
        put(title, NSRect(x: 24, y: 626, width: 952, height: 32))
        let intro = NSTextField(labelWithString: "每行一個詞句。先預覽並調整，按「匯入」才加入詞庫；既有詞句會保留。")
        intro.textColor = .secondaryLabelColor
        put(intro, NSRect(x: 24, y: 594, width: 952, height: 24))
        put(inputView, NSRect(x: 24, y: 140, width: 952, height: 438))
        let inputLabel = NSTextField(labelWithString: "貼上多行詞句，或選取 UTF-8 純文字 .txt 檔（最多 10,000 個詞句／16 MiB）。")
        put(inputLabel, NSRect(x: 0, y: 408, width: 952, height: 24), in: inputView)
        input.isRichText = false; input.isAutomaticQuoteSubstitutionEnabled = false
        input.isAutomaticDashSubstitutionEnabled = false; input.isAutomaticTextReplacementEnabled = false
        input.font = .systemFont(ofSize: 18); input.textContainerInset = NSSize(width: 10, height: 10)
        input.isVerticallyResizable = true; input.isHorizontallyResizable = false
        input.autoresizingMask = [.width]; input.textContainer?.widthTracksTextView = true
        input.setAccessibilityLabel("待匯入詞句，每行一個")
        let inputScroll = NSScrollView(); inputScroll.documentView = input
        inputScroll.hasVerticalScroller = true; inputScroll.borderType = .bezelBorder
        put(inputScroll, NSRect(x: 0, y: 0, width: 952, height: 396), in: inputView)
        put(previewView, NSRect(x: 24, y: 140, width: 952, height: 438))
        for (id, title, width) in [("include", "匯入", 40.0), ("line", "行", 40.0), ("phrase", "詞句", 202.0),
                                    ("code", "詞碼", 150.0), ("state", "結果", 122.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title; column.width = width; column.minWidth = width; column.maxWidth = width
            column.resizingMask = []; table.addTableColumn(column)
        }
        table.dataSource = self; table.delegate = self; table.rowHeight = 36
        table.usesAlternatingRowBackgroundColors = true; table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .noColumnAutoresizing
        let tableScroll = NSScrollView(); tableScroll.documentView = table; tableScroll.hasVerticalScroller = true
        tableScroll.borderType = .bezelBorder
        put(tableScroll, NSRect(x: 0, y: 0, width: 584, height: 438), in: previewView)
        let editorTitle = NSTextField(labelWithString: "調整選取的詞句")
        editorTitle.font = .systemFont(ofSize: 18, weight: .semibold)
        put(editorTitle, NSRect(x: 608, y: 404, width: 344, height: 28), in: previewView)
        put(NSTextField(labelWithString: "詞句"), NSRect(x: 608, y: 367, width: 344, height: 22), in: previewView)
        phraseField.font = .systemFont(ofSize: 18); phraseField.delegate = self
        put(phraseField, NSRect(x: 608, y: 327, width: 344, height: 34), in: previewView)
        put(NSTextField(labelWithString: "建議詞碼"), NSRect(x: 608, y: 291, width: 344, height: 22), in: previewView)
        suggestionMenu.target = self; suggestionMenu.action = #selector(selectSuggestion)
        put(suggestionMenu, NSRect(x: 604, y: 252, width: 352, height: 30), in: previewView)
        put(NSTextField(labelWithString: "詞碼（可自行修改）"), NSRect(x: 608, y: 217, width: 344, height: 22), in: previewView)
        put(codeInput, NSRect(x: 606, y: 163, width: 348, height: 48), in: previewView)
        detail.font = .systemFont(ofSize: 13)
        put(detail, NSRect(x: 608, y: 0, width: 344, height: 150), in: previewView)
        status.font = .systemFont(ofSize: 13)
        put(status, NSRect(x: 24, y: 70, width: 952, height: 56))
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelImport))
        for button in [fileButton, backButton, cancel, previewButton, importButton] { button.bezelStyle = .rounded }
        fileButton.target = self; fileButton.action = #selector(chooseFile)
        backButton.target = self; backButton.action = #selector(backToText)
        previewButton.target = self; previewButton.action = #selector(preview)
        importButton.target = self; importButton.action = #selector(importRows)
        put(fileButton, NSRect(x: 24, y: 24, width: 156, height: 34))
        put(backButton, NSRect(x: 24, y: 24, width: 124, height: 34))
        put(cancel, NSRect(x: 756, y: 24, width: 100, height: 34))
        put(previewButton, NSRect(x: 868, y: 24, width: 108, height: 34))
        put(importButton, NSRect(x: 868, y: 24, width: 108, height: 34))
        codeInput.onChange = { [weak self] in
            guard let self, self.rows.indices.contains(self.table.selectedRow) else { return }
            let index = self.table.selectedRow
            self.rows[index].code = self.codeInput.code; self.rows[index].manualCode = true
            self.suggestionMenu.selectItem(at: 0); self.refreshPlan()
        }
        codeInput.onInvalid = { [weak self] in self?.setStatus("詞碼只能使用 1–4 個行列鍵；按 ⌘A 可重填，不用加單引號。", error: true) }
        showPreview(false)
        setStatus("空白行會略過。前後有空白或無法確認詞碼的項目，會在預覽中列出供修正。")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setStatus(_ message: String, error: Bool = false) {
        status.stringValue = message; status.textColor = error ? .systemRed : .secondaryLabelColor
    }
    private func showPreview(_ value: Bool) {
        previewView.isHidden = !value; inputView.isHidden = value
        backButton.isHidden = !value; fileButton.isHidden = value
        importButton.isHidden = !value; previewButton.isHidden = value
    }
    @objc func chooseFile() {
        guard let window, !generating else { return }
        let panel = NSOpenPanel(); panel.title = "選取詞句文字檔"
        panel.allowedContentTypes = [.init(filenameExtension: "txt")!]
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.loadTextFile(url)
        }
    }
    func loadTextFile(_ url: URL) {
        do {
            let text = try PhraseImport.readTextFile(url)
            input.string = text
            setStatus("已載入「\(url.lastPathComponent)」。按「預覽詞碼」檢查，詞庫尚未變更。")
        } catch { setStatus(error.localizedDescription, error: true) }
    }
    @objc func preview() {
        guard !generating else { return }
        let draft: [PhraseImportRow]
        do { draft = try PhraseImport.parse(input.string) }
        catch { setStatus(error.localizedDescription, error: true); return }
        generating = true; input.isEditable = false; fileButton.isEnabled = false; previewButton.isEnabled = false
        setStatus("正在產生 \(draft.count) 筆詞碼；可以按「取消」，詞庫不會變更。")
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            var generated = draft
            for index in generated.indices {
                guard !Task.isCancelled else { return }
                generated[index].suggest(self.suggestions.query(generated[index].phrase).map(\.code))
                if index % 32 == 0 { await Task.yield() }
            }
            guard !Task.isCancelled else { return }
            self.rows = generated; self.generating = false
            self.input.isEditable = true; self.fileButton.isEnabled = true; self.previewButton.isEnabled = true
            self.showPreview(true); self.refreshPlan()
            self.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            self.updateEditor(); self.window?.makeFirstResponder(self.table)
        }
    }
    @objc func backToText() {
        rows = []; plan = PhraseImportPlan(); showPreview(false)
        setStatus("已返回原始文字；先前的預覽調整已放棄，詞庫未變更。")
        window?.makeFirstResponder(input)
    }
    @objc func cancelImport() { finish(nil) }
    func windowShouldClose(_ sender: NSWindow) -> Bool { cancelImport(); return false }
    private func finish(_ result: PhraseImportPlan?) {
        guard !finishing else { return }; finishing = true
        task?.cancel(); task = nil
        if let window {
            window.sheetParent?.endSheet(window); window.orderOut(nil)
        }
        onFinish?(result)
    }
    @objc func importRows() {
        guard !generating, !previewView.isHidden else { return }
        do {
            let result = try PhraseImport.commit(rows, to: store)
            if !result.additions.isEmpty { ArrayPersonalPhrases.announceSaved() }
            finish(result)
        } catch { setStatus(error.localizedDescription, error: true) }
    }
    func refreshPlan() {
        plan = PhraseImport.plan(rows, existing: store.entries)
        importButton.isEnabled = plan.canImport
        let selected = table.selectedRow
        refreshingTable = true
        table.reloadData()
        if rows.indices.contains(selected) { table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false) }
        refreshingTable = false
        setStatus("預覽 \(rows.count) 筆：" + plan.summary + "\n請修正或取消選取有問題的項目；按「匯入」前不會改動詞庫。", error: plan.invalid > 0)
        updateDetail()
    }
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = rows[row]
        if tableColumn?.identifier.rawValue == "include" {
            let checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleRow(_:)))
            checkbox.tag = row; checkbox.state = item.included ? .on : .off
            checkbox.setAccessibilityLabel("匯入第 \(item.line) 行：\(item.phrase)")
            return checkbox
        }
        let text: String
        switch tableColumn?.identifier.rawValue {
        case "line": text = String(item.line)
        case "code": text = PersonalPhraseStore.labels(item.code)
        case "state": text = plan.states[row].label
        default: text = item.phrase
        }
        let label = NSTextField(labelWithString: text); label.font = .systemFont(ofSize: 15)
        label.lineBreakMode = .byTruncatingTail; label.toolTip = text
        if case .invalid = plan.states[row] { label.textColor = .systemRed }
        return label
    }
    @objc func toggleRow(_ sender: NSButton) {
        guard rows.indices.contains(sender.tag) else { return }
        rows[sender.tag].included = sender.state == .on; refreshPlan()
    }
    func tableViewSelectionDidChange(_ notification: Notification) { if !refreshingTable { updateEditor() } }
    private func updateEditor() {
        let index = table.selectedRow
        guard rows.indices.contains(index) else { phraseField.isEnabled = false; codeInput.enabled = false; suggestionMenu.isEnabled = false; return }
        let row = rows[index]
        phraseField.isEnabled = true; codeInput.enabled = true
        phraseField.stringValue = row.phrase; codeInput.code = row.code
        updateSuggestions(); updateDetail()
    }
    private func updateSuggestions() {
        guard rows.indices.contains(table.selectedRow) else { return }
        let row = rows[table.selectedRow]
        suggestionMenu.removeAllItems(); suggestionMenu.addItem(withTitle: "選擇建議詞碼…")
        for code in row.suggestions { suggestionMenu.addItem(withTitle: PersonalPhraseStore.labels(code)) }
        suggestionMenu.isEnabled = !row.suggestions.isEmpty
        if !row.manualCode, let index = row.suggestions.firstIndex(of: row.code) { suggestionMenu.selectItem(at: index + 1) }
    }
    private func updateDetail() {
        let index = table.selectedRow
        guard rows.indices.contains(index), plan.states.indices.contains(index) else { detail.stringValue = "請選取左側一行。"; return }
        let message: String
        switch plan.states[index] {
        case .invalid(let problem): message = problem
        case .duplicate: message = "相同詞句與詞碼已在個人詞庫或本次較前面的選取項目中；匯入時會略過。"
        case .excluded: message = "這一行未選取，不會匯入；可勾選左側方框重新納入。"
        case .ready: message = "此項可匯入。可在上方修改詞句、選擇其他建議詞碼，或自行指定。"
        }
        detail.stringValue = message + "\n\n點詞碼欄後直接按 1–4 個行列鍵；⌘A 重填，⌫ 刪除，不用加單引號。"
        detail.textColor = .secondaryLabelColor
    }
    func controlTextDidChange(_ obj: Notification) {
        let index = table.selectedRow
        guard rows.indices.contains(index) else { return }
        rows[index].phrase = phraseField.stringValue
        rows[index].suggest(suggestions.query(rows[index].phrase).map(\.code))
        codeInput.code = rows[index].code; updateSuggestions(); refreshPlan()
    }
    @objc func selectSuggestion() {
        let row = table.selectedRow, choice = suggestionMenu.indexOfSelectedItem - 1
        guard rows.indices.contains(row), rows[row].suggestions.indices.contains(choice) else { return }
        rows[row].code = rows[row].suggestions[choice]; rows[row].manualCode = false
        codeInput.code = rows[row].code; refreshPlan()
    }
}
