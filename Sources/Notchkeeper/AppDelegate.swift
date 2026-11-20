import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = StatusStore()
    private var notchController: NotchController?
    private var settingsWindow: SettingsWindowController?
    private var statusItem: NSStatusItem?
    private var loginItem: NSMenuItem?
    private var launchedAsLoginItem = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Only the launch AppleEvent says whether macOS started us at login.
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAsLoginItem = event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                == OSType(keyAELaunchedAsLogInItem)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        notchController = NotchController(store: store)
        settingsWindow = SettingsWindowController(store: store)
        setUpMainMenu()
        setUpMenuBar()
        store.start()

        if !launchedAsLoginItem { showSettings() }
    }

    /// Opening the app again while it runs (Finder, Spotlight, Dock) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    private func setUpMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled",
            accessibilityDescription: "Notchkeeper"
        )

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(makeItem("Settings…", #selector(showSettings), key: ","))
        let login = makeItem("Open at Login", #selector(toggleLaunchAtLogin))
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(makeItem("Clear Finished Sessions", #selector(clearFinished)))
        menu.addItem(makeItem("Clear All Sessions", #selector(clearAll)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit Notchkeeper", #selector(quit), key: "q"))
        item.menu = menu
        statusItem = item
        loginItem = login
    }

    /// Invisible for an accessory app, but it gives the Settings window ⌘W, ⌘, and ⌘Q.
    private func setUpMainMenu() {
        let appMenu = NSMenu()
        appMenu.addItem(makeItem("Settings…", #selector(showSettings), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(makeItem("Quit Notchkeeper", #selector(quit), key: "q"))
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(
            title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"
        ))

        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        main.addItem(appItem)
        main.addItem(windowItem)
        NSApp.mainMenu = main
    }

    func menuWillOpen(_ menu: NSMenu) {
        AppSettings.shared.refreshLoginItem()
        loginItem?.state = AppSettings.shared.launchAtLogin ? .on : .off
    }

    private func makeItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func showSettings() { settingsWindow?.show() }
    @objc private func toggleLaunchAtLogin() {
        AppSettings.shared.setLaunchAtLogin(!AppSettings.shared.launchAtLogin)
    }
    @objc private func clearFinished() { store.clearFinished() }
    @objc private func clearAll() { store.clearAll() }
    @objc private func quit() { NSApp.terminate(nil) }
}
