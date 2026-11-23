import AppKit
import Combine
import SwiftUI

final class NotchUIState: ObservableObject {
    @Published var expanded = false
    /// The closed notch or pill.
    @Published var notchWidth: CGFloat = 160
    @Published var notchHeight: CGFloat = 32
    /// The opened panel's width: fixed on a notch, the pill setting elsewhere.
    @Published var expandedWidth: CGFloat = NotchStyle.expandedWidth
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
    private var collapsing = false
    private var cancellables: Set<AnyCancellable> = []
    private let displays = Displays.shared
    private let settings = AppSettings.shared
    /// The screen currently showing the notch or pill.
    private var currentScreenID: UInt32?
    /// With "Follow the mouse": the screen the pointer moved to, and since when.
    private var pendingScreen: (id: UInt32, since: Date)?
    /// How long the pointer must rest on another screen before the notch follows.
    private static let followDelay: TimeInterval = 0.3
    /// Stepped aside because another app is full screen on the notch's screen.
    private var hiddenForFullScreen = false
    private var fullScreenTimer: Timer?

    init(store: StatusStore) {
        self.store = store
        makePanel()
        measure()
        layout()

        store.$sessions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &cancellables)

        settings.$maxVisibleRows
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &cancellables)

        // Re-measure when monitors come or go, or the screen or pill settings change.
        Publishers.MergeMany(
            displays.$screens.map { _ in () }.eraseToAnyPublisher(),
            settings.$displayChoice.map { _ in () }.eraseToAnyPublisher(),
            settings.$pillWidth.map { _ in () }.eraseToAnyPublisher(),
            settings.$pillMatchesMenuBar.map { _ in () }.eraseToAnyPublisher(),
            settings.$pillHeight.map { _ in () }.eraseToAnyPublisher(),
            settings.$pillOpenWidth.map { _ in () }.eraseToAnyPublisher()
        )
        .dropFirst(6)
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            self?.measure()
            self?.layout()
        }
        .store(in: &cancellables)

        store.onAttention = { [weak self] in
            guard let self, self.settings.autoExpand, !self.hiddenForFullScreen else { return }
            self.expand(holdFor: TimeInterval(self.settings.autoExpandSeconds))
        }

        mouseTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.tick()
        }
        fullScreenTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkFullScreen()
        }
    }

    /// Steps aside while another app is full screen on the notch's screen
    /// (a presentation, a video, a full screen window), and comes back after.
    private func checkFullScreen() {
        guard let id = currentScreenID,
              let info = displays.screens.first(where: { $0.id == id }),
              let primary = NSScreen.screens.first
        else { return }
        let hide = FullScreenDetector.isFullScreen(
            screen: FullScreenDetector.windowListRect(for: info.frame, primaryHeight: primary.frame.height),
            menuStrip: max(info.menuBarHeight, info.notch?.height ?? 0, 24),
            windows: FullScreenDetector.currentWindows(),
            ownPID: ProcessInfo.processInfo.processIdentifier
        )
        guard hide != hiddenForFullScreen else { return }
        hiddenForFullScreen = hide
        if hide {
            ui.expanded = false
            collapsing = false
            collapseAt = nil
            holdUntil = .distantPast
            layout()
        }
        panel.ignoresMouseEvents = hide
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = hide ? 0 : 1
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
        // Left out of screen sharing, recordings and screenshots where macOS
        // honors it, so session names don't end up in a meeting.
        panel.sharingType = .none
        panel.contentView = FirstMouseHostingView(rootView: NotchView(store: store, ui: ui))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// Picks the screen (per the "Show on" choice) and sizes the notch, or
    /// the pill on a screen without a notch.
    private func measure() {
        guard let screen = DisplayRules.target(
            choice: settings.displayChoice, screens: displays.screens,
            mouse: NSEvent.mouseLocation, current: currentScreenID
        ) else { return }
        currentScreenID = screen.id
        pendingScreen = nil

        let geometry = DisplayRules.geometry(
            on: screen,
            pillWidth: settings.pillWidth,
            pillHeight: settings.pillMatchesMenuBar ? nil : settings.pillHeight,
            pillOpenWidth: settings.pillOpenWidth,
            notchOpenWidth: NotchStyle.expandedWidth
        )
        screenTop = geometry.top
        notchCenterX = geometry.centerX
        ui.notchWidth = geometry.closedWidth
        ui.notchHeight = geometry.closedHeight
        ui.expandedWidth = geometry.openWidth
    }

    /// With "Follow the mouse", moves to the pointer's screen once it has
    /// rested there briefly, and only while closed, never mid-animation.
    private func followMouse(_ mouse: CGPoint) {
        guard settings.displayChoice == .followMouse, displays.screens.count > 1,
              !ui.expanded, !collapsing,
              let under = DisplayRules.target(choice: .followMouse, screens: displays.screens, mouse: mouse),
              under.id != currentScreenID
        else {
            pendingScreen = nil
            return
        }
        if let pending = pendingScreen, pending.id == under.id {
            if Date().timeIntervalSince(pending.since) >= Self.followDelay {
                measure()
                layout()
                checkFullScreen()
            }
        } else {
            pendingScreen = (under.id, Date())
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
        let height = NotchStyle.expandedHeight(
            notchHeight: ui.notchHeight, sessions: store.sessions.count,
            maxRows: AppSettings.shared.maxVisibleRows
        )
        return NSRect(
            x: notchCenterX - ui.expandedWidth / 2, y: screenTop - height,
            width: ui.expandedWidth, height: height
        )
    }

    private func layout() {
        // While the shape shrinks, the window keeps its expanded size so the
        // animation isn't cut off; it shrinks once the morph has settled.
        panel.setFrame(ui.expanded || collapsing ? expandedFrame : collapsedFrame, display: true)
    }

    private func expand(holdFor seconds: TimeInterval = 0) {
        holdUntil = max(holdUntil, Date().addingTimeInterval(seconds))
        collapseAt = nil
        guard !ui.expanded else { return }
        collapsing = false
        panel.setFrame(expandedFrame, display: true) // grow first so the shape has room
        withAnimation(NotchStyle.morph) { ui.expanded = true }
    }

    private func collapse() {
        guard ui.expanded else { return }
        collapseAt = nil
        collapsing = true
        withAnimation(NotchStyle.morph) { ui.expanded = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchStyle.morphSettle) { [weak self] in
            guard let self, self.collapsing, !self.ui.expanded else { return }
            self.collapsing = false
            self.layout()
        }
    }

    private func tick() {
        if hiddenForFullScreen { return }
        var hover = panel.frame
        hover.size.height += 2 // the pointer stops just short of the screen's top edge
        if !ui.expanded && !store.sessions.isEmpty {
            // The left ear area is empty, so it should not trigger expansion.
            hover.origin.x += NotchStyle.earWidth
            hover.size.width -= NotchStyle.earWidth
        }
        let mouse = NSEvent.mouseLocation
        let inside = hover.contains(mouse)
        followMouse(mouse)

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
