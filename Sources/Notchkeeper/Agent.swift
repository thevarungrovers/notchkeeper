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
        /// The SF Symbol that stands for the agent when none of its apps is.
        let symbol: String
    }

    static let known: [String: Info] = [
        claudeCode: Info(name: "Claude Code", shortName: "Claude",
                         appBundleIDs: ["com.anthropic.claudefordesktop"], symbol: "asterisk"),
        "codex": Info(name: "Codex", shortName: "Codex",
                      appBundleIDs: ["com.openai.codex", "com.openai.chat"], symbol: "curlybraces"),
        "cursor": Info(name: "Cursor", shortName: "Cursor",
                       appBundleIDs: ["com.todesktop.230313mzl4w4u92"], symbol: "cursorarrow.rays"),
    ]

    /// How a session's agent is shown, best first: its app's icon, its
    /// symbol, or its name as text.
    enum Badge: Equatable {
        case appIcon(NSImage)
        case symbol(String)
        case label(String)
    }

    static func badge(_ id: String, appIcon: (String) -> NSImage? = appIcon(_:)) -> Badge {
        if let icon = appIcon(id) { return .appIcon(icon) }
        if let symbol = known[id]?.symbol,
           NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil {
            return .symbol(symbol)
        }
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
