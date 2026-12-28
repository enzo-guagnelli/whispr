import Combine
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        if let test = SelfTest(CommandLine.arguments) {
            app.setActivationPolicy(.accessory)
            Task { exit(await test.run() ? 0 : 1) }
            app.run()
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let loginItem = NSMenuItem(title: "Open at login", action: #selector(toggleLogin), keyEquivalent: "")
    private let meetingItem = NSMenuItem(title: "", action: #selector(toggleMeeting), keyEquivalent: "")
    private var recordingObserver: AnyCancellable?
    private lazy var window: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: MainView()))
        window.title = "Whispr"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 780, height: 580))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("Whispr")
        return window
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem

        NSApp.mainMenu = mainMenu()
        setUpStatusItem()
        Store.shared.enableLoginOnFirstLaunch()
        Permissions.refresh()
        // Les accords se donnent dans Réglages Système : on regarde régulièrement s'ils sont arrivés.
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            MainActor.assumeIsolated { Permissions.refreshIfMissing() }
        }
        Store.shared.prepareModel()
        Meetings.shared.resume()
        Updater.shared.start()
        atLogin ? hideFromDock() : showWindow()
    }

    func applicationDidBecomeActive(_ notification: Notification) { Permissions.refresh() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    /// Quitter pendant une réunion : on transcrit d'abord ce qui vient d'être dit.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Meetings.shared.recordingID != nil else { return .terminateNow }
        Task {
            await Meetings.shared.stop(writesNotes: false)
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Fenêtre fermée : Whispr reste actif dans la barre des menus, sans icône dans le Dock.
    func windowWillClose(_ notification: Notification) { hideFromDock() }

    private func hideFromDock() { NSApp.setActivationPolicy(.accessory) }

    @objc private func showWindow() {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleLogin() { Store.shared.setOpensAtLogin(!Store.shared.opensAtLogin) }

    @objc private func toggleMeeting() { Meetings.shared.toggle() }

    func menuWillOpen(_ menu: NSMenu) {
        meetingItem.title = Meetings.shared.recordingID == nil ? "Start meeting" : "Stop meeting"
        loginItem.state = Store.shared.opensAtLogin ? .on : .off
        Store.shared.refreshLogin()
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(LogoShape().path(in: rect).cgPath)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.setAccessibilityLabel("Whispr")

        // Le logo passe en orange pendant l'enregistrement d'une réunion.
        recordingObserver = Meetings.shared.$recordingID.sink { [weak self] id in
            self?.statusItem.button?.contentTintColor = id == nil ? nil : NSColor(srgbRed: 1, green: 0.36, blue: 0, alpha: 1)
        }

        let menu = NSMenu()
        menu.delegate = self
        let open = NSMenuItem(title: "Open Whispr", action: #selector(showWindow), keyEquivalent: "")
        for item in [open, meetingItem, loginItem] { item.target = self }
        menu.items = [open, meetingItem, loginItem, .separator(),
                      NSMenuItem(title: "Quit Whispr", action: #selector(NSApplication.terminate), keyEquivalent: "q")]
        statusItem.menu = menu
    }

    private func mainMenu() -> NSMenu {
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let menu = NSMenu(title: title)
            menu.items = items
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            return item
        }
        let main = NSMenu()
        main.items = [
            submenu("Whispr", [
                NSMenuItem(title: "Hide Whispr", action: #selector(NSApplication.hide), keyEquivalent: "h"),
                NSMenuItem(title: "Quit Whispr", action: #selector(NSApplication.terminate), keyEquivalent: "q"),
            ]),
            submenu("Edit", [
                NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
                NSMenuItem(title: "Cut", action: #selector(NSText.cut), keyEquivalent: "x"),
                NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
                NSMenuItem(title: "Paste", action: #selector(NSText.paste), keyEquivalent: "v"),
                NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a"),
            ]),
            submenu("Window", [
                NSMenuItem(title: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
            ]),
        ]
        return main
    }
}
