// Keep AppKit preference resources out of the long-lived input server.
import Cocoa
import ModuleManager

final class PreferencesPresenter {
    private var process: Process?

    var processIdentifier: Int32 {
        guard let process, process.isRunning else { return 0 }
        return process.processIdentifier
    }

    func show() {
        if let process, process.isRunning {
            NSRunningApplication(processIdentifier: process.processIdentifier)?
                .activate(options: [.activateIgnoringOtherApps])
            return
        }
        guard let executable = Bundle.main.executableURL else { return }
        let created = Process()
        created.executableURL = executable
        created.arguments = [PreferencesApplication.argument]
        created.environment = ProcessInfo.processInfo.environment
        created.environment?[InputSourceShortcuts.statusEnvironmentKey] = InputSourceShortcuts.shared.statusDescription
        created.terminationHandler = { [weak self] terminated in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.process === terminated else { return }
                self.process = nil
                UserDefaults.standard.synchronize()
            }
        }
        do {
            try created.run()
            process = created
        } catch {
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("Unable to open preferences.", comment: "")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

final class PreferencesApplication: NSObject, NSApplicationDelegate {
    static let argument = "--array30-preferences"
    private var controller: PreferencesWindowController?
    private var closeObserver: NSObjectProtocol?

    static func run() -> Never {
        let application = NSApplication.shared
        var menuObjects: NSArray?
        guard let name = Bundle.main.infoDictionary?["NSMainNibFile"] as? String,
            Bundle.main.loadNibNamed(name, owner: application, topLevelObjects: &menuObjects)
        else { exit(1) }
        let delegate = PreferencesApplication()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime((delegate, menuObjects)) { application.run() }
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        OVModuleManager.default.reload()
        let created = PreferencesWindowController(windowNibName: "preferences")
        guard let window = created.window else {
            NSApp.terminate(nil)
            return
        }
        window.isReleasedWhenClosed = false
        controller = created
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let window = controller?.window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        UserDefaults.standard.synchronize()
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
        }
    }
}
