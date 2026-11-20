import AppKit
import Combine
import SwiftUI

/// Terminals to bring to the front when a session row is clicked, most preferred first.
enum TerminalActivator {
    static let bundleIdentifiers = [
        "com.mitchellh.ghostty",         // Ghostty
        "com.googlecode.iterm2",         // iTerm2
        "dev.warp.Warp-Stable",          // Warp
        "com.microsoft.VSCode",          // Visual Studio Code
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.apple.Terminal",            // Terminal
    ]

    static func activateFirstRunning() {
        for identifier in bundleIdentifiers {
            if let app = NSRunningApplication
                .runningApplications(withBundleIdentifier: identifier).first {
                app.activate()
                return
            }
        }
    }
}

final class NotchUIState: ObservableObject {
    @Published var expanded = false
    @Published var notchWidth: CGFloat = 160
    @Published var notchHeight: CGFloat = 32
    @Published var hoveredSessionID: String?
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Lets the first click on the panel land on a control instead of only focusing it.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchController {
    private let store: StatusStore
    private let ui = NotchUIState()
    private var panel: NotchPanel!
    private var screenTop: CGFloat = 0
    private var notchCenterX: CGFloat = 0
    private var mouseTimer: Timer?
    private var collapseAt: Date?
    private var holdUntil = Date.distantPast
    private var cancellables: Set<AnyCancellable> = []

    init(store: StatusStore) {
        self.store = store
        makePanel()
        measure()
        layout()

        store.$sessions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &cancellables)

        AppSettings.shared.$maxVisibleRows
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &cancellables)

        store.onAttention = { [weak self] in
            let settings = AppSettings.shared
            guard settings.autoExpand else { return }
            self?.expand(holdFor: TimeInterval(settings.autoExpandSeconds))
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.measure()
            self?.layout()
        }

        mouseTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func makePanel() {
        let panel = NotchPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = FirstMouseHostingView(rootView: NotchView(store: store, ui: ui))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// Finds the notch (preferring a screen that has one) or falls back to a
    /// pill the height of the menu bar on notchless screens.
    private func measure() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
            ?? NSScreen.main else { return }

        screenTop = screen.frame.maxY
        let inset = screen.safeAreaInsets.top

        if inset > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            ui.notchWidth = right.minX - left.maxX
            ui.notchHeight = inset
            notchCenterX = (left.maxX + right.minX) / 2
        } else {
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            ui.notchWidth = 160
            ui.notchHeight = menuBar > 0 ? menuBar : 24
            notchCenterX = screen.frame.midX
        }
    }

    private var collapsedFrame: NSRect {
        let width = ui.notchWidth + (store.sessions.isEmpty ? 0 : 2 * NotchStyle.earWidth)
        return NSRect(
            x: notchCenterX - width / 2, y: screenTop - ui.notchHeight,
            width: width, height: ui.notchHeight
        )
    }

    private var expandedFrame: NSRect {
        let rows = CGFloat(min(max(store.sessions.count, 1), AppSettings.shared.maxVisibleRows))
        let height = ui.notchHeight + rows * NotchStyle.rowHeight + NotchStyle.listBottomPadding
        return NSRect(
            x: notchCenterX - NotchStyle.expandedWidth / 2, y: screenTop - height,
            width: NotchStyle.expandedWidth, height: height
        )
    }

    private func layout() {
        panel.setFrame(ui.expanded ? expandedFrame : collapsedFrame, display: true)
    }

    private func expand(holdFor seconds: TimeInterval = 0) {
        holdUntil = max(holdUntil, Date().addingTimeInterval(seconds))
        collapseAt = nil
        guard !ui.expanded else { return }
        panel.setFrame(expandedFrame, display: true) // grow first so the content has room
        withAnimation(.easeOut(duration: 0.2)) { ui.expanded = true }
    }

    private func collapse() {
        guard ui.expanded else { return }
        collapseAt = nil
        withAnimation(.easeOut(duration: 0.2)) { ui.expanded = false }
        // Shrink the panel only after the content animation has finished.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, !self.ui.expanded else { return }
            self.layout()
        }
    }

    private func tick() {
        var hover = panel.frame
        hover.size.height += 2 // the pointer stops just short of the screen's top edge
        if !ui.expanded && !store.sessions.isEmpty {
            // The left ear area is empty, so it should not trigger expansion.
            hover.origin.x += NotchStyle.earWidth
            hover.size.width -= NotchStyle.earWidth
        }
        let inside = hover.contains(NSEvent.mouseLocation)

        if !ui.expanded {
            if inside { expand() }
        } else if inside || Date() < holdUntil {
            collapseAt = nil
        } else if let at = collapseAt {
            if Date() >= at { collapse() }
        } else {
            collapseAt = Date().addingTimeInterval(0.35)
        }
    }
}
