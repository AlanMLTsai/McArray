import Cocoa

@objc(A30ShiftPreferences)
final class ShiftPreferences: NSObject {
    @objc static var enabled: Bool {
        (PreferencesHelper.unsignedIntegerValue(moduleIdentifier: "local.array30.RustTrial.Array",
                                               forKey: "RightShiftUppercase") ?? 1) != 0
    }
}

extension ArrayPreferencesViewController {
    func loadSplitShiftPreferences() {
        let toggle: NSButton
        if let existing = view.viewWithTag(31060) as? NSButton { toggle = existing }
        else {
            toggle = NSButton(checkboxWithTitle: "右 Shift 輸入大寫英文", target: self,
                              action: #selector(updateSplitShiftPreference(_:)))
            toggle.tag = 31060
            toggle.identifier = NSUserInterfaceItemIdentifier("Array30RightShiftUppercase")
            toggle.frame = NSRect(x: 18, y: 42, width: 404, height: 24)
            view.addSubview(toggle)
            let help = NSTextField(labelWithString: "左 Shift 小寫；兩邊同按大寫。已有字根時先完成或取消。")
            help.font = .systemFont(ofSize: 11); help.textColor = .secondaryLabelColor
            help.frame = NSRect(x: 38, y: 20, width: 384, height: 18); view.addSubview(help)
        }
        toggle.state = ShiftPreferences.enabled ? .on : .off
    }
    @objc private func updateSplitShiftPreference(_ sender: NSButton) {
        setBoolValue(sender.state == .on, forKey: "RightShiftUppercase")
    }
}
