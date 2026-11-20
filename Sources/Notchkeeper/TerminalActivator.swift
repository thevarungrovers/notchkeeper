import AppKit

/// Brings a session's terminal back when its row is clicked: the exact tab in
/// cmux, iTerm2 and Terminal, otherwise the app the session runs in.
enum TerminalActivator {
    /// Used when the hook didn't record the app (older hook, other agents),
    /// most preferred first. The first one running is brought forward.
    static let fallbackBundleIdentifiers = [
        "com.cmuxterm.app",              // cmux
        "com.mitchellh.ghostty",         // Ghostty
        "com.googlecode.iterm2",         // iTerm2
        "dev.warp.Warp-Stable",          // Warp
        "com.microsoft.VSCode",          // Visual Studio Code
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.apple.Terminal",            // Terminal
    ]

    static func focus(_ session: Session) {
        DispatchQueue.global(qos: .userInitiated).async {
            switch session.terminalApp {
            case "com.cmuxterm.app":
                selectCmuxSurface(workspace: session.cmuxWorkspace, surface: session.cmuxSurface)
            case "com.googlecode.iterm2":
                if let tty = validTTY(session.tty) { runAppleScript(iTermScript(tty: tty)) }
            case "com.apple.Terminal":
                if let tty = validTTY(session.tty) { runAppleScript(terminalScript(tty: tty)) }
            default:
                break
            }
            DispatchQueue.main.async {
                if !activate(session.terminalApp) { activateFirstRunning() }
            }
        }
    }

    // MARK: Apps

    @discardableResult
    private static func activate(_ bundleIdentifier: String) -> Bool {
        guard
            !bundleIdentifier.isEmpty,
            !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty,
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

    /// Uses the cmux command line tool that ships inside the app.
    private static func selectCmuxSurface(workspace: String, surface: String) {
        guard
            isID(workspace),
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.cmuxterm.app")
        else { return }
        let cli = app.appendingPathComponent("Contents/Resources/bin/cmux").path
        guard FileManager.default.isExecutableFile(atPath: cli) else { return }
        run(cli, ["select-workspace", "--workspace", workspace])
        if isID(surface) {
            run(cli, ["focus-panel", "--panel", surface, "--workspace", workspace])
        }
    }

    private static func isID(_ value: String) -> Bool {
        !value.isEmpty && value.allSatisfy { $0.isHexDigit || $0 == "-" }
    }

    // MARK: iTerm2 and Terminal

    /// Only device paths like /dev/ttys003 go into a script.
    private static func validTTY(_ value: String) -> String? {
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
                            activate
                            return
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
                        activate
                        return
                    end if
                end repeat
            end repeat
        end tell
        """
    }

    /// The first time, macOS asks whether Notchkeeper may control the terminal.
    private static func runAppleScript(_ source: String) {
        run("/usr/bin/osascript", ["-e", source])
    }

    // MARK: Processes

    private static func run(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["CMUX_QUIET"] = "1"
        process.environment = env
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return
        }
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
        process.waitUntilExit()
        timeout.cancel()
    }
}
