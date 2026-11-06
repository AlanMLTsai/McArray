import AppKit

final class AboutPresenter {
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
        // Report the running input server's compiled version, even after an
        // installer has replaced the bundle and its Info.plist on disk.
        created.arguments = [AboutApplication.argument, BuildVersion.version, BuildVersion.build]
        created.environment = ProcessInfo.processInfo.environment
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            created.environment?["A30_ABOUT_RETURN_PID"] = String(app.processIdentifier)
        }
        created.terminationHandler = { [weak self] terminated in
            DispatchQueue.main.async {
                guard self?.process === terminated else { return }
                self?.process = nil
            }
        }
        do { try created.run(); process = created }
        catch {
            let alert = NSAlert()
            alert.messageText = "無法開啟關於麥香行列"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

final class AboutApplication: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let argument = "--array30-about"
    private var controller: AboutWindowController?

    static func run() -> Never {
        let app = NSApplication.shared
        let delegate = AboutApplication()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        let main = NSMenu()
        let fileItem = NSMenuItem(); main.addItem(fileItem)
        let file = NSMenu(title: "檔案"); fileItem.submenu = file
        let close = file.addItem(withTitle: "關閉", action: #selector(closeAbout(_:)), keyEquivalent: "w")
        close.target = delegate
        app.mainMenu = main
        withExtendedLifetime(delegate) { app.run() }
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        let version = args.count > 2 ? args[2] : BuildVersion.version
        let build = args.count > 3 ? args[3] : BuildVersion.build
        let created = AboutWindowController(version: version, build: build)
        controller = created
        created.window?.delegate = self
        created.window?.center()
        created.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        controller?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func closeAbout(_ sender: Any?) { controller?.window?.performClose(sender) }

    func windowWillClose(_ notification: Notification) {
        if let raw = ProcessInfo.processInfo.environment["A30_ABOUT_RETURN_PID"], let pid = Int32(raw) {
            NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateIgnoringOtherApps])
        }
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
