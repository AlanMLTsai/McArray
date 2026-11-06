// The trial exposes the existing association setting without adding a menu item.
import Cocoa
import ModuleManager

extension AssociatedPhrasesPreferencesViewController {
    func loadEnableToggle() {
        let tag = 31030
        let toggle: NSButton
        if let existing = view.viewWithTag(tag) as? NSButton {
            toggle = existing
        } else {
            toggle = NSButton(
                checkboxWithTitle: NSLocalizedString("Enable associated phrases", comment: ""),
                target: self,
                action: #selector(updateEnableToggle(_:))
            )
            toggle.tag = tag
            toggle.identifier = NSUserInterfaceItemIdentifier("Array30RustAssociatedPhrasesEnabled")
            toggle.frame = NSRect(x: 20, y: 120, width: 390, height: 24)
            toggle.autoresizingMask = [.maxXMargin, .minYMargin]
            view.addSubview(toggle)
        }
        toggle.state = OVModuleManager.default.associatedPhrasesAroundFilterEnabled ? .on : .off
    }

    @objc private func updateEnableToggle(_ sender: NSButton) {
        OVModuleManager.default.associatedPhrasesAroundFilterEnabled = sender.state == .on
    }
}
