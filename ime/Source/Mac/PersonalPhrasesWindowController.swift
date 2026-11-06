import Cocoa

final class PersonalPhrasesWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let store = PersonalPhraseStore()
    let suggestions = PhraseSuggestions()
    let table = NSTableView()
    let phraseField = NSTextField()
    let codeInput = PhraseCodeInput(frame: .zero)
    let suggestionMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    let suggestionHelp = NSTextField(wrappingLabelWithString: "")
    let status = NSTextField(wrappingLabelWithString: "")
    let countLabel = NSTextField(labelWithString: "")
    let editorTitle = NSTextField(labelWithString: "新增詞句")
    let saveButton = NSButton(title: "儲存", target: nil, action: nil)
    let deleteButton = NSButton(title: "刪除此詞", target: nil, action: nil)
    private(set) var dirty = false
    private(set) var editable = false
    private var editingID: UUID?
    private var manualCode = false
    private var choices: [PhraseSuggestions.Suggestion] = []
    private var changingSelection = false
    private(set) var importController: PhraseImportWindowController?
    let importButton = NSButton(title: "批次匯入…", target: nil, action: nil)

    @objc func openImport() {
        guard editable, importController == nil, allowDiscard(), let window else { return }
        changingSelection = true; table.deselectAll(nil); changingSelection = false
        resetEditor()
        let sheet = PhraseImportWindowController(store: store, suggestions: suggestions)
        importController = sheet
        sheet.onFinish = { [weak self] result in
            guard let self else { return }
            self.importController = nil
            if let result {
                self.load()
                self.setStatus("已匯入 \(result.additions.count) 筆，重複略過 \(result.duplicates) 筆，未選取 \(result.excluded) 筆。既有詞句保留。")
            } else { self.setStatus("已取消批次匯入，詞庫未變更。") }
        }
        window.beginSheet(sheet.window!)
        sheet.window?.makeFirstResponder(sheet.input)
    }

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 600),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "個人詞庫"; window.isReleasedWhenClosed = false
        super.init(window: window)
        let content = window.contentView!
        func put(_ view: NSView, _ rect: NSRect) { view.frame = rect; content.addSubview(view) }
        let title = NSTextField(labelWithString: "個人詞庫")
        title.font = .systemFont(ofSize: 24, weight: .semibold); put(title, NSRect(x: 24, y: 546, width: 400, height: 32))
        let intro = NSTextField(labelWithString: "保存自己的常用詞句。輸入詞碼後按單引號，即可選取個人詞。")
        intro.textColor = .secondaryLabelColor; put(intro, NSRect(x: 24, y: 518, width: 830, height: 22))
        for (id, title, width) in [("phrase", "詞句", 250.0), ("code", "詞碼", 158.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id)); column.title = title; column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self; table.delegate = self; table.rowHeight = 36
        table.usesAlternatingRowBackgroundColors = true; table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
        put(scroll, NSRect(x: 24, y: 116, width: 420, height: 382))
        put(countLabel, NSRect(x: 24, y: 86, width: 200, height: 22))
        let add = NSButton(title: "新增詞句", target: self, action: #selector(newPhrase)); add.bezelStyle = .rounded
        put(add, NSRect(x: 218, y: 78, width: 108, height: 32))
        let reload = NSButton(title: "重新載入", target: self, action: #selector(reloadFromDisk)); reload.bezelStyle = .rounded
        put(reload, NSRect(x: 334, y: 78, width: 110, height: 32))
        editorTitle.font = .systemFont(ofSize: 18, weight: .semibold); put(editorTitle, NSRect(x: 472, y: 467, width: 380, height: 28))
        put(NSTextField(labelWithString: "詞句"), NSRect(x: 472, y: 433, width: 380, height: 22))
        phraseField.font = .systemFont(ofSize: 20); phraseField.placeholderString = "輸入或貼上詞句"; phraseField.delegate = self
        put(phraseField, NSRect(x: 472, y: 395, width: 380, height: 34))
        put(NSTextField(labelWithString: "建議詞碼"), NSRect(x: 472, y: 359, width: 380, height: 22))
        suggestionMenu.target = self; suggestionMenu.action = #selector(selectSuggestion)
        put(suggestionMenu, NSRect(x: 468, y: 322, width: 388, height: 30))
        suggestionHelp.font = .systemFont(ofSize: 12); suggestionHelp.textColor = .secondaryLabelColor
        put(suggestionHelp, NSRect(x: 472, y: 273, width: 380, height: 42))
        put(NSTextField(labelWithString: "詞碼（可自行修改）"), NSRect(x: 472, y: 243, width: 380, height: 22))
        put(codeInput, NSRect(x: 470, y: 191, width: 384, height: 48))
        let codeHelp = NSTextField(wrappingLabelWithString: "點詞碼欄後直接按 1–4 個行列鍵，會顯示行列編號。按 ⌘A 可重填，⌫ 可刪除；這裡不用按單引號。")
        codeHelp.font = .systemFont(ofSize: 12); codeHelp.textColor = .secondaryLabelColor
        put(codeHelp, NSRect(x: 472, y: 134, width: 380, height: 48))
        saveButton.target = self; saveButton.action = #selector(save); saveButton.bezelStyle = .rounded
        put(saveButton, NSRect(x: 756, y: 82, width: 96, height: 34))
        let cancel = NSButton(title: "取消編輯", target: self, action: #selector(cancelEdit)); cancel.bezelStyle = .rounded
        put(cancel, NSRect(x: 638, y: 82, width: 108, height: 34))
        deleteButton.target = self; deleteButton.action = #selector(confirmDelete); deleteButton.bezelStyle = .rounded
        put(deleteButton, NSRect(x: 472, y: 82, width: 108, height: 34))
        status.font = .systemFont(ofSize: 12); put(status, NSRect(x: 24, y: 16, width: 828, height: 48))
        phraseField.nextKeyView = suggestionMenu; suggestionMenu.nextKeyView = codeInput; codeInput.nextKeyView = saveButton
        codeInput.onChange = { [weak self] in
            self?.manualCode = true; self?.dirty = true; self?.suggestionMenu.selectItem(at: 0)
            self?.setStatus("詞碼已修改；按「儲存」後才會生效。")
        }
        codeInput.onInvalid = { [weak self] in self?.setStatus("詞碼只能使用 1–4 個行列鍵，不能包含單引號、空白或數字。", error: true) }
        importButton.target = self; importButton.action = #selector(openImport); importButton.bezelStyle = .rounded
        put(importButton, NSRect(x: 700, y: 544, width: 152, height: 34))
        load()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    func focusInput() { window?.makeFirstResponder(phraseField) }
    func setStatus(_ text: String, error: Bool = false) { status.stringValue = text; status.textColor = error ? .systemRed : .secondaryLabelColor }
    func allowDiscard() -> Bool {
        guard dirty else { return true }
        let alert = NSAlert(); alert.messageText = "放棄尚未儲存的修改？"
        alert.informativeText = "已保存的詞庫不會變更。"; alert.addButton(withTitle: "繼續編輯"); alert.addButton(withTitle: "放棄修改")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func load() {
        do {
            try store.reload(); editable = true
            dirty = false; changingSelection = true; table.reloadData(); table.deselectAll(nil); changingSelection = false
            resetEditor(); setStatus("已載入 \(store.entries.count) 筆個人詞。內建詞庫保留，個人詞會排在同碼候選前面。")
            ArrayPersonalPhrases.refresh(force: true)
        } catch { editable = false; setStatus(error.localizedDescription + " 內建輸入仍可使用。", error: true) }
        updateControls()
    }
    private func updateControls() {
        countLabel.stringValue = "共 \(store.entries.count) 筆個人詞"
        phraseField.isEnabled = editable; codeInput.enabled = editable; saveButton.isEnabled = editable
        deleteButton.isEnabled = editable && editingID != nil
        importButton.isEnabled = editable
    }
    private func resetEditor() {
        editingID = nil; phraseField.stringValue = ""; codeInput.code = ""; manualCode = false; dirty = false
        editorTitle.stringValue = "新增詞句"; updateSuggestions(); updateControls()
    }
    @objc func newPhrase() {
        guard allowDiscard() else { return }
        changingSelection = true; table.deselectAll(nil); changingSelection = false
        resetEditor(); focusInput(); setStatus("輸入詞句後會提供建議詞碼，也可以自行指定。")
    }
    @objc func reloadFromDisk() { if allowDiscard() { load() } }
    @objc func cancelEdit() {
        guard allowDiscard() else { return }
        if let id = editingID, let entry = store.entries.first(where: { $0.id == id }) { edit(entry) }
        else { resetEditor() }
        setStatus("已取消尚未儲存的修改。")
    }
    func numberOfRows(in tableView: NSTableView) -> Int { store.entries.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = store.entries[row]
        let text = tableColumn?.identifier.rawValue == "phrase" ? entry.phrase : PersonalPhraseStore.labels(entry.code)
        let cell = NSTextField(labelWithString: text); cell.font = .systemFont(ofSize: 16); cell.lineBreakMode = .byTruncatingTail
        cell.toolTip = text; return cell
    }
    func selectionShouldChange(in tableView: NSTableView) -> Bool { changingSelection || allowDiscard() }
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !changingSelection, store.entries.indices.contains(table.selectedRow) else { return }
        edit(store.entries[table.selectedRow])
    }
    private func edit(_ entry: PersonalPhrase) {
        editingID = entry.id; phraseField.stringValue = entry.phrase; codeInput.code = entry.code
        manualCode = true; dirty = false; editorTitle.stringValue = "修改詞句"; updateSuggestions(); updateControls()
        setStatus("修改詞句或詞碼後按「儲存」；同碼詞的既有順序會保留。")
    }
    func controlTextDidChange(_ obj: Notification) { dirty = true; updateSuggestions() }
    func updateSuggestions() {
        choices = suggestions.query(phraseField.stringValue)
        suggestionMenu.removeAllItems(); suggestionMenu.addItem(withTitle: "選擇建議詞碼…")
        for choice in choices { suggestionMenu.addItem(withTitle: PersonalPhraseStore.labels(choice.code)) }
        suggestionMenu.isEnabled = editable && !choices.isEmpty
        if let error = suggestions.error { suggestionHelp.stringValue = error }
        else if phraseField.stringValue.isEmpty { suggestionHelp.stringValue = "先填詞句；有既有詞碼時優先沿用。" }
        else if choices.isEmpty { suggestionHelp.stringValue = "無法確認建議詞碼，請在下方自行指定。" }
        else {
            suggestionHelp.stringValue = (choices[0].existing ? "沿用內建詞庫的詞碼。" : "依一般字碼與官方詞彙規則產生。")
                + (choices.count > 1 ? "有 \(choices.count) 種可能，請選擇或自行指定。" : "可採用或自行修改。")
        }
        if !manualCode {
            codeInput.code = choices.count == 1 ? choices[0].code : ""
            if choices.count == 1 { suggestionMenu.selectItem(at: 1) }
        }
    }
    @objc func selectSuggestion() {
        let index = suggestionMenu.indexOfSelectedItem - 1
        guard choices.indices.contains(index) else { return }
        codeInput.code = choices[index].code; manualCode = false; dirty = true
        setStatus("已採用建議詞碼，按「儲存」後生效。")
    }
    @objc func save() {
        guard editable else { return }
        var next = store.entries
        let entry = PersonalPhrase(phrase: phraseField.stringValue, code: codeInput.code, id: editingID ?? UUID())
        if let index = next.firstIndex(where: { $0.id == entry.id }) { next[index] = entry }
        else { next.append(entry) }
        do {
            try store.save(next); dirty = false; table.reloadData()
            table.selectRowIndexes(IndexSet(integer: next.firstIndex(where: { $0.id == entry.id })!), byExtendingSelection: false)
            edit(entry); ArrayPersonalPhrases.announceSaved()
            setStatus("已儲存「\(entry.phrase)」。輸入 \(PersonalPhraseStore.labels(entry.code)) 後按單引號；正在選字時會在完成或取消後更新。")
        } catch { setStatus(error.localizedDescription, error: true) }
    }
    @objc func confirmDelete() {
        guard editable, let id = editingID, let entry = store.entries.first(where: { $0.id == id }) else { return }
        let alert = NSAlert(); alert.messageText = "刪除「\(entry.phrase)」？"
        alert.informativeText = "只刪除此筆個人詞（\(PersonalPhraseStore.labels(entry.code))），不會刪除內建詞。"
        alert.addButton(withTitle: "取消"); alert.addButton(withTitle: "刪除")
        if alert.runModal() == .alertSecondButtonReturn { deleteSelected() }
    }
    func deleteSelected() {
        guard editable, let id = editingID else { return }
        do {
            try store.save(store.entries.filter { $0.id != id }); dirty = false
            changingSelection = true; table.reloadData(); table.deselectAll(nil); changingSelection = false
            resetEditor(); ArrayPersonalPhrases.announceSaved(); setStatus("已刪除此筆個人詞，內建詞保留。")
        } catch { setStatus(error.localizedDescription, error: true) }
    }
}
