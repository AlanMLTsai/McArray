import Cocoa

extension ArrayPreferencesViewController {
    func loadPunctuationPreferences() {
        let tag = 31031
        let toggle: NSButton
        if let existing = view.viewWithTag(tag) as? NSButton {
            toggle = existing
        } else {
            toggle = NSButton(checkboxWithTitle: "直接輸入中文標點", target: self,
                              action: #selector(updatePunctuationPreference(_:)))
            toggle.tag = tag
            toggle.identifier = NSUserInterfaceItemIdentifier("Array30DirectChinesePunctuation")
            toggle.frame = NSRect(x: 18, y: 234, width: 404, height: 24)
            toggle.autoresizingMask = [.maxXMargin, .minYMargin]
            view.addSubview(toggle)
            let help = NSTextField(wrappingLabelWithString:
                "Shift＋逗號／句號 → ，。；Shift＋分號 → ：\n中括號 → 「」；Shift＋中括號 → 『』\nShift＋9／0／1 → （）！\nShift＋8／斜線 → ＊？\nShift＋3／4／5 → ＃＄％")
            help.font = .systemFont(ofSize: 12)
            help.textColor = .secondaryLabelColor
            help.frame = NSRect(x: 38, y: 144, width: 384, height: 84)
            help.autoresizingMask = [.maxXMargin, .minYMargin]
            view.addSubview(help)
            let symbols = NSTextField(wrappingLabelWithString:
                "反引號開分類面板；首頁 1–0，方向鍵選字、Enter 輸入。管理常用可收藏十個符號。\n已有字根時，請先選字或按 Esc 取消。")
            symbols.font = .systemFont(ofSize: 12)
            symbols.textColor = .secondaryLabelColor
            symbols.frame = NSRect(x: 20, y: 70, width: 400, height: 66)
            symbols.autoresizingMask = [.maxXMargin, .minYMargin]
            view.addSubview(symbols)
        }
        toggle.state = (unsignedIntegerValue(forKey: "DirectChinesePunctuation") ?? 1) != 0 ? .on : .off
    }

    @objc private func updatePunctuationPreference(_ sender: NSButton) {
        setBoolValue(sender.state == .on, forKey: "DirectChinesePunctuation")
    }
}
