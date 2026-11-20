import Foundation

/// Installs, updates and removes the Claude Code side: the hook script in
/// ~/.notchkeeper/hooks and the hook entries in ~/.claude/settings.json.
/// The script and the hook list ship inside the app (copied there by build.sh).
final class ClaudeCodeConnector: ObservableObject {
    enum Status: Equatable {
        case connected
        case needsUpdate(String)
        case notConnected
        case unavailable(String)
    }

    @Published private(set) var status: Status = .notConnected
    @Published private(set) var jqMissing = false
    /// Outcome of the last Connect or Disconnect, shown under the buttons.
    @Published private(set) var lastResult: (ok: Bool, text: String)?

    static let scriptName = "notchkeeper-status.sh"

    private let fm = FileManager.default
    private let home: URL
    private let resources: URL?

    init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        resources: URL? = Bundle.main.resourceURL
    ) {
        self.home = home
        self.resources = resources
    }

    private var installedScript: URL { home.appendingPathComponent(".notchkeeper/hooks/\(Self.scriptName)") }
    private var settingsFile: URL { home.appendingPathComponent(".claude/settings.json") }
    private var bundledScript: URL? { existing(resources?.appendingPathComponent(Self.scriptName)) }
    private var bundledSnippet: URL? { existing(resources?.appendingPathComponent("settings-snippet.json")) }

    private func existing(_ url: URL?) -> URL? {
        guard let url, fm.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// The hook entries Notchkeeper needs, keyed by event name.
    private func snippetHooks() -> [String: [[String: Any]]]? {
        guard
            let url = bundledSnippet,
            let data = try? Data(contentsOf: url),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return json["hooks"] as? [String: [[String: Any]]]
    }

    var requiredEvents: [String] { snippetHooks()?.keys.sorted() ?? [] }

    // MARK: Checking

    func check() {
        jqMissing = !Self.jqAvailable()
        guard let wanted = snippetHooks(), let bundled = bundledScript else {
            status = .unavailable("Run the app built by build.sh to connect from here.")
            return
        }

        let scriptInstalled = fm.isExecutableFile(atPath: installedScript.path)
        let scriptCurrent = scriptInstalled
            && fm.contentsEqual(atPath: installedScript.path, andPath: bundled.path)

        let settings: [String: Any]
        do {
            settings = try readSettings()
        } catch {
            status = .unavailable("~/.claude/settings.json isn't valid JSON, so it was left alone.")
            return
        }
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        let missing = wanted.keys.sorted().filter { event in
            !Self.groups(hooks[event]).contains { Self.handlers($0).contains(where: Self.isOurHandler) }
        }

        if !scriptInstalled && missing.count == wanted.count {
            status = .notConnected
        } else if !missing.isEmpty {
            status = .needsUpdate("Missing hooks: \(missing.joined(separator: ", "))")
        } else if !scriptCurrent {
            status = .needsUpdate(scriptInstalled ? "The hook script is out of date" : "The hook script is missing")
        } else {
            status = .connected
        }
    }

    // MARK: Connecting

    func connect() {
        guard let wanted = snippetHooks(), let bundled = bundledScript else { return }
        do {
            try fm.createDirectory(at: installedScript.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: installedScript.path) { try fm.removeItem(at: installedScript) }
            try fm.copyItem(at: bundled, to: installedScript)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installedScript.path)

            var settings = try readSettings()
            let backup = try backUpSettings()
            var hooks = Self.removingOurs(from: settings["hooks"] as? [String: Any] ?? [:])
            for (event, groups) in wanted {
                hooks[event] = Self.groups(hooks[event]) + groups
            }
            settings["hooks"] = hooks
            try writeSettings(settings)

            var text = "Connected. Restart any running Claude Code sessions to start seeing them."
            if let backup { text += " Your previous settings were saved as \(backup)." }
            lastResult = (true, text)
        } catch {
            lastResult = (false, "Couldn't connect: \(error.localizedDescription)")
        }
        check()
    }

    func disconnect() {
        do {
            var settings = try readSettings()
            let backup = try backUpSettings()
            let hooks = Self.removingOurs(from: settings["hooks"] as? [String: Any] ?? [:])
            if hooks.isEmpty { settings.removeValue(forKey: "hooks") } else { settings["hooks"] = hooks }
            try writeSettings(settings)
            if fm.fileExists(atPath: installedScript.path) { try fm.removeItem(at: installedScript) }

            var text = "Disconnected. Running sessions keep reporting until they restart."
            if let backup { text += " Your previous settings were saved as \(backup)." }
            lastResult = (true, text)
        } catch {
            lastResult = (false, "Couldn't disconnect: \(error.localizedDescription)")
        }
        check()
    }

    // MARK: settings.json

    private func readSettings() throws -> [String: Any] {
        guard fm.fileExists(atPath: settingsFile.path) else { return [:] }
        let data = try Data(contentsOf: settingsFile)
        if data.isEmpty { return [:] }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return json
    }

    /// Copies settings.json next to itself and returns the backup's file name.
    private func backUpSettings() throws -> String? {
        guard fm.fileExists(atPath: settingsFile.path) else { return nil }
        let stamp = Self.stampFormatter.string(from: Date())
        let name = "settings.json.notchkeeper-backup-\(stamp)"
        let backup = settingsFile.deletingLastPathComponent().appendingPathComponent(name)
        if fm.fileExists(atPath: backup.path) { try fm.removeItem(at: backup) }
        try fm.copyItem(at: settingsFile, to: backup)
        return name
    }

    private func writeSettings(_ settings: [String: Any]) throws {
        try fm.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = try JSONSerialization.data(
            withJSONObject: settings,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        data.append(0x0A)
        try data.write(to: settingsFile, options: .atomic)
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    // MARK: Hook entries

    private static func groups(_ value: Any?) -> [[String: Any]] {
        value as? [[String: Any]] ?? []
    }

    private static func handlers(_ group: [String: Any]) -> [[String: Any]] {
        group["hooks"] as? [[String: Any]] ?? []
    }

    private static func isOurHandler(_ handler: [String: Any]) -> Bool {
        (handler["command"] as? String)?.contains(scriptName) == true
    }

    /// Removes Notchkeeper's handlers everywhere, keeping everything else the
    /// user has, and drops any group or event that ends up empty.
    private static func removingOurs(from hooks: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (event, value) in hooks {
            guard let eventGroups = value as? [[String: Any]] else {
                result[event] = value
                continue
            }
            let kept: [[String: Any]] = eventGroups.compactMap { group in
                let all = handlers(group)
                let remaining = all.filter { !isOurHandler($0) }
                if remaining.count == all.count { return group }
                if remaining.isEmpty { return nil }
                var copy = group
                copy["hooks"] = remaining
                return copy
            }
            if !kept.isEmpty { result[event] = kept }
        }
        return result
    }

    // MARK: jq

    /// The hook script needs jq. macOS 15 and later include it in /usr/bin.
    static func jqAvailable() -> Bool {
        let known = ["/usr/bin/jq", "/opt/homebrew/bin/jq", "/usr/local/bin/jq"]
        if known.contains(where: { FileManager.default.isExecutableFile(atPath: $0) }) { return true }
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
        shell.arguments = ["-lc", "command -v jq"]
        shell.standardOutput = FileHandle.nullDevice
        shell.standardError = FileHandle.nullDevice
        do {
            try shell.run()
            shell.waitUntilExit()
            return shell.terminationStatus == 0
        } catch {
            return false
        }
    }
}
