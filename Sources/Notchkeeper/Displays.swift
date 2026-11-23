import AppKit
import Combine

/// Which screen the notch or pill appears on when more than one is connected.
enum DisplayChoice: String, CaseIterable {
    /// The laptop's notch; the primary display when the lid is closed.
    case builtInNotch
    /// The screen with the menu bar, as set in System Settings → Displays.
    case primary
    /// Whichever screen the pointer is on.
    case followMouse
}

/// What Notchkeeper needs to know about a connected screen.
struct ScreenInfo: Equatable {
    let id: UInt32
    /// In global screen coordinates (origin bottom-left of the primary screen).
    let frame: CGRect
    let isPrimary: Bool
    /// The Mac's own screen (absent from the list while the lid is closed).
    var isBuiltIn = false
    /// The notch, in global coordinates, when the screen has one.
    let notch: CGRect?
    /// The menu bar's height on this screen; 0 when it shows none.
    let menuBarHeight: CGFloat

    var hasNotch: Bool { notch != nil }
}

/// The pure decisions, kept apart from AppKit so tests can use made-up screens.
enum DisplayRules {
    /// The screen the notch or pill goes on.
    static func target(
        choice: DisplayChoice,
        screens: [ScreenInfo],
        mouse: CGPoint? = nil,
        current: UInt32? = nil
    ) -> ScreenInfo? {
        guard let primary = screens.first(where: \.isPrimary) ?? screens.first else { return nil }
        if screens.count == 1 { return primary }
        switch choice {
        case .builtInNotch:
            return screens.first(where: \.hasNotch) ?? primary
        case .primary:
            return primary
        case .followMouse:
            if let mouse, let under = screens.first(where: { $0.frame.insetBy(dx: 0, dy: -1).contains(mouse) }) {
                return under
            }
            return screens.first(where: { $0.id == current }) ?? primary
        }
    }

    /// Where the notch or pill sits on a screen and how big it is.
    struct Geometry: Equatable {
        /// Horizontal center and top edge, in global coordinates.
        var centerX: CGFloat
        var top: CGFloat
        var closedWidth: CGFloat
        var closedHeight: CGFloat
        var openWidth: CGFloat
    }

    /// The hardware notch sets the size on a screen that has one; elsewhere
    /// the pill's settings do.
    static func geometry(
        on screen: ScreenInfo,
        pillWidth: CGFloat,
        pillHeight: CGFloat?,
        pillOpenWidth: CGFloat,
        notchOpenWidth: CGFloat
    ) -> Geometry {
        if let notch = screen.notch {
            return Geometry(centerX: notch.midX, top: screen.frame.maxY,
                            closedWidth: notch.width, closedHeight: notch.height,
                            openWidth: notchOpenWidth)
        }
        let menuBar = screen.menuBarHeight > 0 ? screen.menuBarHeight : 24
        return Geometry(centerX: screen.frame.midX, top: screen.frame.maxY,
                        closedWidth: pillWidth, closedHeight: pillHeight ?? menuBar,
                        openWidth: pillOpenWidth)
    }

    /// Settings shows the "Show on" choice only with more than one screen.
    static func showsDisplayChoice(_ screens: [ScreenInfo]) -> Bool {
        screens.count > 1
    }

    /// The "Show on" options worth offering. "Built-in notch" needs a
    /// connected screen with a notch. "Primary display" is left out when the
    /// primary display is the one with the notch, since it would mean the
    /// same screen as "Built-in notch".
    static func displayChoices(_ screens: [ScreenInfo]) -> [DisplayChoice] {
        let primary = screens.first(where: \.isPrimary) ?? screens.first
        return DisplayChoice.allCases.filter { choice in
            switch choice {
            case .builtInNotch: return builtInNotchAvailable(screens)
            case .primary: return primary?.hasNotch != true
            case .followMouse: return true
            }
        }
    }

    /// The box shown as selected. A saved choice that's hidden right now
    /// shows as the option that picks the same screen, and comes back on its
    /// own when it's offered again (for example, when the lid opens).
    static func shownChoice(_ choice: DisplayChoice, screens: [ScreenInfo]) -> DisplayChoice {
        if displayChoices(screens).contains(choice) { return choice }
        switch choice {
        case .builtInNotch: return .primary
        case .primary: return .builtInNotch
        case .followMouse: return .followMouse
        }
    }

    /// "Built-in notch" can only be used while a screen with a notch is
    /// connected; with the lid closed there's none.
    static func builtInNotchAvailable(_ screens: [ScreenInfo]) -> Bool {
        screens.contains(where: \.hasNotch)
    }

    /// The pill's size settings are shown when, with the current choice, the
    /// notch could end up on a screen without one.
    static func showsPillSettings(choice: DisplayChoice, screens: [ScreenInfo]) -> Bool {
        guard !screens.isEmpty else { return false }
        if screens.count == 1 { return !screens[0].hasNotch }
        switch choice {
        case .builtInNotch, .primary:
            return target(choice: choice, screens: screens)?.hasNotch == false
        case .followMouse:
            return screens.contains { !$0.hasNotch }
        }
    }
}

/// The connected screens, kept up to date as monitors come and go.
final class Displays: ObservableObject {
    static let shared = Displays()

    @Published private(set) var screens: [ScreenInfo] = []

    private init() {
        refresh()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    /// A fixed set of made-up screens, for previews and tests.
    init(fixed screens: [ScreenInfo]) {
        self.screens = screens
    }

    func refresh() {
        let next = NSScreen.screens.enumerated().map { index, screen in Self.info(for: screen, isPrimary: index == 0) }
        if next != screens { screens = next }
    }

    func screen(withID id: UInt32) -> NSScreen? {
        NSScreen.screens.first { Self.displayID(of: $0) == id }
    }

    private static func displayID(of screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    private static func info(for screen: NSScreen, isPrimary: Bool) -> ScreenInfo {
        var notch: CGRect?
        let inset = screen.safeAreaInsets.top
        if inset > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = CGRect(x: left.maxX, y: screen.frame.maxY - inset,
                           width: right.minX - left.maxX, height: inset)
        }
        let id = displayID(of: screen)
        return ScreenInfo(
            id: id,
            frame: screen.frame,
            isPrimary: isPrimary,
            isBuiltIn: CGDisplayIsBuiltin(id) != 0,
            notch: notch,
            menuBarHeight: max(screen.frame.maxY - screen.visibleFrame.maxY, 0)
        )
    }
}
