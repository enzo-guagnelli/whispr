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
    private let loginItem = NSMenuItem(title: "Ouvrir au démarrage du Mac", action: #selector(toggleLogin), keyEquivalent: "")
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
        atLogin ? hideFromDock() : showWindow()
    }

    func applicationDidBecomeActive(_ notification: Notification) { Permissions.refresh() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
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

    func menuWillOpen(_ menu: NSMenu) {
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

        let menu = NSMenu()
        menu.delegate = self
        let open = NSMenuItem(title: "Ouvrir Whispr", action: #selector(showWindow), keyEquivalent: "")
        for item in [open, loginItem] { item.target = self }
        menu.items = [open, loginItem, .separator(),
                      NSMenuItem(title: "Quitter Whispr", action: #selector(NSApplication.terminate), keyEquivalent: "q")]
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
                NSMenuItem(title: "Masquer Whispr", action: #selector(NSApplication.hide), keyEquivalent: "h"),
                NSMenuItem(title: "Quitter Whispr", action: #selector(NSApplication.terminate), keyEquivalent: "q"),
            ]),
            submenu("Édition", [
                NSMenuItem(title: "Annuler", action: Selector(("undo:")), keyEquivalent: "z"),
                NSMenuItem(title: "Couper", action: #selector(NSText.cut), keyEquivalent: "x"),
                NSMenuItem(title: "Copier", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
                NSMenuItem(title: "Coller", action: #selector(NSText.paste), keyEquivalent: "v"),
                NSMenuItem(title: "Tout sélectionner", action: #selector(NSText.selectAll), keyEquivalent: "a"),
            ]),
            submenu("Fenêtre", [
                NSMenuItem(title: "Fermer", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
            ]),
        ]
        return main
    }
}
