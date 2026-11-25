import AppKit

/// The coding agents Notchkeeper knows by name. A status file names the agent
/// that wrote it in its `agent` field; a file without one is from Claude Code.
enum Agent {
    static let claudeCode = "claude-code"

    struct Info {
        let name: String
        /// The name on a text badge.
        let shortName: String
        /// Apps of the same maker, whose icon stands for the agent when one
        /// is installed. Notchkeeper ships no logos of its own.
        let appBundleIDs: [String]
    }

    static let known: [String: Info] = [
        claudeCode: Info(name: "Claude Code", shortName: "Claude",
                         appBundleIDs: ["com.anthropic.claudefordesktop"]),
        "codex": Info(name: "Codex", shortName: "Codex",
                      appBundleIDs: ["com.openai.codex", "com.openai.chat"]),
        "cursor": Info(name: "Cursor", shortName: "Cursor",
                       appBundleIDs: ["com.todesktop.230313mzl4w4u92"]),
    ]

    /// How a session's agent is shown: its app's icon, or its name as text.
    enum Badge: Equatable {
        case appIcon(NSImage)
        case label(String)
    }

    static func badge(_ id: String, appIcon: (String) -> NSImage? = appIcon(_:)) -> Badge {
        if let icon = appIcon(id) { return .appIcon(icon) }
        return .label(known[id]?.shortName ?? id)
    }

    /// The agent's ID as written in a status file, tidied; Claude Code when absent.
    static func id(from field: String?) -> String {
        let id = field?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return id.isEmpty ? claudeCode : id
    }

    static func name(_ id: String) -> String {
        known[id]?.name ?? id
    }

    private static var iconCache: [String: NSImage?] = [:]

    /// The icon of the agent's app, when that app is installed on this Mac.
    static func appIcon(_ id: String) -> NSImage? {
        if let cached = iconCache[id] { return cached }
        let icon = known[id]?.appBundleIDs.lazy
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .first
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        iconCache[id] = icon
        return icon
    }
}
