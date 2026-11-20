import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = StatusStore()
    private var notchController: NotchController?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        notchController = NotchController(store: store)
        setUpMenuBar()
        store.start()
    }

    private func setUpMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled",
            accessibilityDescription: "Notchkeeper"
        )

        let menu = NSMenu()
        menu.addItem(makeItem("Clear Finished Sessions", #selector(clearFinished)))
        menu.addItem(makeItem("Clear All Sessions", #selector(clearAll)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit Notchkeeper", #selector(quit), key: "q"))
        item.menu = menu
        statusItem = item
    }

    private func makeItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func clearFinished() { store.clearFinished() }
    @objc private func clearAll() { store.clearAll() }
    @objc private func quit() { NSApp.terminate(nil) }
}
