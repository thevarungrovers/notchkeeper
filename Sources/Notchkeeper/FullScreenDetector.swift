import AppKit

/// Tells when another app is full screen (a presentation, a video, a full
/// screen window) on a given screen, so the notch can step aside.
///
/// macOS has no public "is this space full screen" call, so this reads the
/// window list, which needs no permission for sizes and layers. Another app's
/// window fills the screen below the menu bar strip, and either the menu
/// bar's status icons are gone from that screen, or the same app has a full
/// width strip above the menu bar (the title bar macOS keeps for a full
/// screen window). A window merely zoomed to fill the screen has neither.
enum FullScreenDetector {
    struct Window: Equatable {
        var layer: Int
        var pid: pid_t
        /// In window-list coordinates: origin at the primary screen's top left.
        var bounds: CGRect
    }

    /// The layer of menu bar status icons (Control Center, other apps' extras).
    static let statusItemLayer = Int(CGWindowLevelForKey(.statusWindow))

    /// `screen` is in window-list coordinates. `menuStrip` is how tall the
    /// band at its top may be that a full screen window leaves uncovered (the
    /// notch's safe area or the menu bar).
    static func isFullScreen(screen: CGRect, menuStrip: CGFloat, windows: [Window], ownPID: pid_t) -> Bool {
        let strip = CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: max(menuStrip, 1))
        let statusIcons = windows.contains { $0.layer == statusItemLayer && $0.bounds.intersects(strip) }
        let fillers = windows.filter { w in
            w.layer == 0 && w.pid != ownPID
                && abs(w.bounds.minX - screen.minX) <= 1
                && abs(w.bounds.width - screen.width) <= 1
                && abs(w.bounds.maxY - screen.maxY) <= 1
                && w.bounds.minY <= screen.minY + menuStrip + 1
        }
        return fillers.contains { filler in
            !statusIcons || windows.contains { w in
                w.pid == filler.pid && w.layer > statusItemLayer && w.layer < 100
                    && w.bounds.intersects(strip) && abs(w.bounds.width - screen.width) <= 1
            }
        }
    }

    /// Reads the on-screen windows.
    static func currentWindows() -> [Window] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return info.compactMap { w in
            guard let layer = w[kCGWindowLayer as String] as? Int,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict)
            else { return nil }
            return Window(layer: layer, pid: pid, bounds: bounds)
        }
    }

    /// Converts a screen frame from AppKit coordinates (origin at the primary
    /// screen's bottom left) to window-list coordinates.
    static func windowListRect(for frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }
}
