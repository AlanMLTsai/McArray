import Cocoa

final class LookupPresenter {
    private var process: Process?
    var processIdentifier: Int32 { process?.isRunning == true ? process!.processIdentifier : 0 }

    func show() {
        if let process, process.isRunning {
            NSRunningApplication(processIdentifier: process.processIdentifier)?.activate(options: [.activateIgnoringOtherApps])
            return
        }
        guard let executable = Bundle.main.executableURL else { return }
        let created = Process()
        created.executableURL = executable
        created.arguments = [LookupApplication.argument]
        created.environment = ProcessInfo.processInfo.environment
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            created.environment?["A30_LOOKUP_RETURN_PID"] = String(app.processIdentifier)
        }
        created.terminationHandler = { [weak self] terminated in
            DispatchQueue.main.async {
                guard self?.process === terminated else { return }
                self?.process = nil
            }
        }
        do { try created.run(); process = created }
        catch {
            let alert = NSAlert(); alert.messageText = "無法開啟行列查碼視窗"
            alert.informativeText = error.localizedDescription; alert.runModal()
        }
    }
}

final class LookupApplication: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let argument = "--array30-lookup"
    private var controller: LookupWindowController?

    static func run() -> Never {
        let app = NSApplication.shared
        let delegate = LookupApplication()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        // Native Edit commands work in the paste field without loading preferences.
        let main = NSMenu(); let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "編輯"); editItem.submenu = edit
        for (title, action, key) in [("剪下", "cut:", "x"), ("複製", "copy:", "c"), ("貼上", "paste:", "v"), ("全選", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let fileItem = NSMenuItem(); main.insertItem(fileItem, at: 0)
        let fileMenu = NSMenu(title: "檔案"); fileItem.submenu = fileMenu
        fileMenu.addItem(withTitle: "關閉", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.mainMenu = main
        withExtendedLifetime(delegate) { app.run() }
        exit(0)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let created = LookupWindowController()
        controller = created
        created.window?.delegate = self
        created.window?.center()
        created.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        created.focusInput()
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        controller?.window?.deminiaturize(nil)
        controller?.window?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        if let raw = ProcessInfo.processInfo.environment["A30_LOOKUP_RETURN_PID"], let pid = Int32(raw) {
            NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateIgnoringOtherApps])
        }
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
