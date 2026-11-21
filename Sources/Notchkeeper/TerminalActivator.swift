import AppKit

/// Brings a session's terminal back when its row is clicked: the exact tab in
/// cmux, iTerm2 and Terminal, otherwise the app the session runs in.
enum TerminalActivator {
    /// Used when the app can't be worked out, most preferred first. The first
    /// one running is brought forward.
    static let fallbackBundleIdentifiers = [
        "com.cmuxterm.app",              // cmux
        "com.mitchellh.ghostty",         // Ghostty
        "com.googlecode.iterm2",         // iTerm2
        "dev.warp.Warp-Stable",          // Warp
        "com.microsoft.VSCode",          // Visual Studio Code
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.apple.Terminal",            // Terminal
    ]

    static let cmux = "com.cmuxterm.app"
    static let iTerm = "com.googlecode.iterm2"
    static let terminal = "com.apple.Terminal"

    /// `others` are the remaining sessions, so a session whose details are
    /// missing isn't matched to a tab another session owns.
    static func focus(_ session: Session, others: [Session]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let app = selectTab(of: session, others: others)
            DispatchQueue.main.async {
                if !activate(app) { activateFirstRunning() }
            }
        }
    }

    /// Selects the session's tab where possible and returns the app to bring forward.
    private static func selectTab(of session: Session, others: [Session]) -> String {
        let app = session.terminalApp
        var tty = session.tty

        if app == cmux || app.isEmpty, isID(session.cmuxWorkspace) {
            selectCmuxSurface(workspace: session.cmuxWorkspace, surface: session.cmuxSurface)
            return cmux
        }

        // A session that hasn't run a hook since the update has no details:
        // find its Claude Code process instead.
        if tty.isEmpty {
            tty = TerminalLocator.tty(for: session, others: others) ?? ""
        }
        guard let device = validTTY(tty) else { return app }

        if app == cmux || app.isEmpty, isRunning(cmux), let cli = cmuxCLI(),
           let pane = TerminalLocator.cmuxPane(tty: device, cli: cli) {
            selectCmuxSurface(workspace: pane.workspace, surface: pane.surface)
            return cmux
        }
        if app == iTerm || app.isEmpty, isRunning(iTerm), runAppleScript(iTermScript(tty: device)) {
            return iTerm
        }
        if app == terminal || app.isEmpty, isRunning(terminal), runAppleScript(terminalScript(tty: device)) {
            return terminal
        }
        return app
    }

    // MARK: Apps

    private static func isRunning(_ bundleIdentifier: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    @discardableResult
    private static func activate(_ bundleIdentifier: String) -> Bool {
        guard
            !bundleIdentifier.isEmpty,
            isRunning(bundleIdentifier),
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
        else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        return true
    }

    private static func activateFirstRunning() {
        for identifier in fallbackBundleIdentifiers where activate(identifier) { return }
    }

    // MARK: cmux

    /// The cmux command line tool that ships inside the app.
    private static func cmuxCLI() -> String? {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: cmux) else { return nil }
        let cli = app.appendingPathComponent("Contents/Resources/bin/cmux").path
        return FileManager.default.isExecutableFile(atPath: cli) ? cli : nil
    }

    private static func selectCmuxSurface(workspace: String, surface: String) {
        guard isID(workspace), let cli = cmuxCLI() else { return }
        _ = TerminalLocator.output(cli, ["select-workspace", "--workspace", workspace])
        if isID(surface) {
            _ = TerminalLocator.output(cli, ["focus-panel", "--panel", surface, "--workspace", workspace])
        }
    }

    static func isID(_ value: String) -> Bool {
        !value.isEmpty && value.allSatisfy { $0.isHexDigit || $0 == "-" }
    }

    // MARK: iTerm2 and Terminal

    /// Only device paths like /dev/ttys003 go into a script.
    static func validTTY(_ value: String) -> String? {
        let name = value.hasPrefix("/dev/") ? value.dropFirst(5) : ""
        guard name.hasPrefix("tty"), name.count > 3,
              name.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return value
    }

    static func iTermScript(tty: String) -> String {
        """
        tell application "iTerm2"
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        if tty of s is "\(tty)" then
                            select w
                            select t
                            select s
                            return "found"
                        end if
                    end repeat
                end repeat
            end repeat
        end tell
        """
    }

    static func terminalScript(tty: String) -> String {
        """
        tell application "Terminal"
            repeat with w in windows
                repeat with t in tabs of w
                    if tty of t is "\(tty)" then
                        set selected tab of w to t
                        set index of w to 1
                        return "found"
                    end if
                end repeat
            end repeat
        end tell
        """
    }

    /// True when the script found the tab. The first time, macOS asks
    /// whether Notchkeeper may control the terminal.
    private static func runAppleScript(_ source: String) -> Bool {
        TerminalLocator.output("/usr/bin/osascript", ["-e", source])?
            .trimmingCharacters(in: .whitespacesAndNewlines) == "found"
    }
}
