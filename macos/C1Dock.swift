// The blue tile controls one verified C1 process. Never target ChatGPT by bundle ID.
import AppKit
import Carbon

struct Identity {
    let binary: String
    let data: String
    var lock: String { data + "/SingletonLock" }

    func pid() -> pid_t? {
        guard let link = try? FileManager.default.destinationOfSymbolicLink(atPath: lock),
              let separator = link.lastIndex(of: "-"),
              let value = pid_t(link[link.index(after: separator)...]), value > 1
        else { return nil }
        return value
    }

    func matches(_ command: String) -> Bool {
        let expected = binary + " --user-data-dir=" + data
        return command == expected || command.hasPrefix(expected + " --")
    }

    func owner() -> NSRunningApplication? {
        guard let id = pid(), let app = NSRunningApplication(processIdentifier: id),
              app.executableURL?.path == binary else { return nil }
        let ps = Process(), pipe = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-ww", "-p", String(id), "-o", "command="]
        ps.standardOutput = pipe
        ps.standardError = FileHandle.nullDevice
        do { try ps.run() } catch { return nil }
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        guard ps.terminationStatus == 0,
              let command = String(data: bytes, encoding: .utf8),
              matches(command.trimmingCharacters(in: .newlines)),
              pid() == id, !app.isTerminated else { return nil }
        return app
    }
}

#if !TESTING
@main
final class Controller: NSObject, NSApplicationDelegate {
    private static let vendor = Bundle.main.object(forInfoDictionaryKey: "C1VendorApp") as? String ?? "/Applications/ChatGPT.app"
    private let identity = Identity(binary: Controller.vendor + "/Contents/MacOS/ChatGPT",
        data: NSHomeDirectory() + "/Library/Application Support/Codex-C1-Business")
    private var target: NSRunningApplication?
    private var ended: NSKeyValueObservation?
    private var startup: Timer?
    private var exiting = false

    static func main() {
        let app = NSApplication.shared
        let controller = Controller()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
               .contains(where: { $0.processIdentifier < getpid() && !$0.isTerminated && $0.bundleURL == Bundle.main.bundleURL }) {
            if let owner = identity.owner() { target = owner; show() }
            finish()
            return
        }
        let menu = NSMenu()
        let item = menu.addItem(withTitle: "C1", action: nil, keyEquivalent: "")
        let actions = NSMenu(title: "C1")
        actions.addItem(withTitle: "Show C1", action: #selector(show), keyEquivalent: "1").target = self
        actions.addItem(withTitle: "Quit C1 Business", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = actions
        NSApp.mainMenu = menu
        if let owner = identity.owner() { attach(owner); show(); return }

        // The existing isolated launcher owns startup, paths, and worker metadata.
        guard let script = Bundle.main.object(forInfoDictionaryKey: "C1LaunchScript") as? String,
              FileManager.default.isExecutableFile(atPath: script) else {
            fail("Reinstall the C1 launcher from its original checkout."); return
        }
        let launch = Process()
        launch.executableURL = URL(fileURLWithPath: script)
        var env = ProcessInfo.processInfo.environment
        env["CHATGPT_APP"] = Controller.vendor
        env["C1_DOCK_START_ONLY"] = "1"
        launch.environment = env
        launch.standardOutput = FileHandle.nullDevice
        launch.standardError = FileHandle.nullDevice
        do { try launch.run() } catch { fail("Could not run the C1 launcher."); return }
        let deadline = Date().addingTimeInterval(45)
        startup = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            if let owner = self.identity.owner(), owner.isFinishedLaunching {
                timer.invalidate()
                self.attach(owner)
                self.activate(owner)
            } else if Date() > deadline || (!launch.isRunning && launch.terminationStatus != 0) {
                timer.invalidate()
                self.fail("Could not verify a C1 window owner. Check the installed app and the C1 launcher. No other profile was selected.")
            }
        }
    }

    private func attach(_ app: NSRunningApplication) {
        target = app
        ended = app.observe(\.isTerminated, options: [.initial, .new]) { [weak self] app, _ in
            if app.isTerminated { DispatchQueue.main.async { self?.finish() } }
        }
    }

    private func finish() {
        exiting = true
        NSApp.terminate(nil)
    }

    private func fail(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Codex C1 Business"
        alert.informativeText = message
        alert.runModal()
        finish()
    }

    private func activate(_ app: NSRunningApplication) {
        app.unhide()
        if #available(macOS 14, *) {
            NSApp.yieldActivation(to: app)
            app.activate(options: [.activateAllWindows])
        } else {
            app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        }
    }

    @objc private func show() {
        guard let app = target, !app.isTerminated, app == identity.owner() else { return }
        activate(app)
        // Send the same reopen event as a Dock click, addressed to the C1 PID only.
        let reopen = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass),
            eventID: AEEventID(kAEReopenApplication),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: app.processIdentifier),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        do { _ = try reopen.sendEvent(options: [.noReply, .neverInteract], timeout: 2) }
        catch { NSLog("C1 reopen unavailable. Activation only.") }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Show C1 Business", action: #selector(show), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit C1 Business…", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "").target = NSApp
        return menu
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !exiting, let app = target, !app.isTerminated else { return .terminateNow }
        // No forced termination. If the user cancels in C1, keep the controller.
        guard app == identity.owner() else { return .terminateNow }
        _ = app.terminate()
        return .terminateCancel
    }
}
#endif
