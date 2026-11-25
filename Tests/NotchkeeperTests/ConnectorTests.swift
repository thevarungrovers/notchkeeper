import Foundation
import Testing
@testable import Notchkeeper

/// Connect, Update and Disconnect, against throwaway home folders. The
/// repository's hooks/ folder stands in for the app bundle's resources.
@Suite struct ConnectorTests {
    let home = TempDir()
    let resources = repoRoot.appendingPathComponent("hooks")

    var settingsFile: URL { home.path(".claude/settings.json") }
    var installedScript: URL { home.path(".notchkeeper/hooks/notchkeeper-status.sh") }

    func connector() -> AgentConnector { AgentConnector(.claudeCode, home: home.url, resources: resources) }

    func settings() -> [String: Any] { readJSON(settingsFile) ?? [:] }

    func ourHandlerCount() -> Int {
        let hooks = settings()["hooks"] as? [String: [[String: Any]]] ?? [:]
        return hooks.values.joined()
            .flatMap { $0["hooks"] as? [[String: Any]] ?? [] }
            .filter { ($0["command"] as? String)?.contains("notchkeeper-status.sh") == true }
            .count
    }

    func backups() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: home.path(".claude").path)) ?? [])
            .filter { $0.contains("notchkeeper-backup") }
    }

    var snippetEventCount: Int {
        let snippet = readJSON(resources.appendingPathComponent("settings-snippet.json"))
        return (snippet?["hooks"] as? [String: Any])?.count ?? 0
    }

    @Test func connectsOnAMacWithNoSettingsFile() {
        let c = connector()
        c.check()
        #expect(c.status == .notConnected)
        c.connect()
        #expect(c.status == .connected)
        #expect(ourHandlerCount() == snippetEventCount)
        #expect(FileManager.default.isExecutableFile(atPath: installedScript.path))
        #expect(backups().isEmpty)
    }

    @Test func keepsTheUsersOwnSettingsAndHooks() {
        home.write(".claude/settings.json", """
        {"model":"opus","permissions":{"allow":["Bash(ls:*)"]},
         "hooks":{"Stop":[{"hooks":[{"type":"command","command":"my-stop.sh","timeout":60}]}],
                  "PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"guard.sh"}]}]}}
        """)
        let c = connector()
        c.connect()
        let s = settings()
        #expect(c.status == .connected)
        #expect(s["model"] as? String == "opus")
        #expect(s["permissions"] != nil)
        let hooks = s["hooks"] as? [String: [[String: Any]]] ?? [:]
        let firstStop = hooks["Stop"]?.first?["hooks"] as? [[String: Any]]
        #expect(firstStop?.first?["command"] as? String == "my-stop.sh")
        #expect(firstStop?.first?["timeout"] as? Int == 60)
        #expect(hooks["PreToolUse"] != nil)
        #expect(backups().count == 1)
    }

    @Test func connectingTwiceAddsNoDuplicates() {
        let c = connector()
        c.connect()
        c.connect()
        #expect(ourHandlerCount() == snippetEventCount)
    }

    @Test func updatesAnOlderInstallAndKeepsSharedGroups() throws {
        home.write(".claude/settings.json", """
        {"hooks":{"UserPromptSubmit":[{"hooks":[
            {"type":"command","command":"$HOME/.notchkeeper/hooks/notchkeeper-status.sh working"},
            {"type":"command","command":"keep-me.sh"}]}]}}
        """)
        home.write(".notchkeeper/hooks/notchkeeper-status.sh", "#!/bin/bash\necho old\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installedScript.path)

        let c = connector()
        c.check()
        guard case .needsUpdate = c.status else {
            Issue.record("expected needsUpdate, got \(c.status)")
            return
        }
        c.connect()
        #expect(c.status == .connected)
        #expect(ourHandlerCount() == snippetEventCount)
        let groups = (settings()["hooks"] as? [String: [[String: Any]]])?["UserPromptSubmit"] ?? []
        let commands = groups.flatMap { $0["hooks"] as? [[String: Any]] ?? [] }.compactMap { $0["command"] as? String }
        #expect(commands.contains("keep-me.sh"))
    }

    @Test func aChangedScriptNeedsAnUpdate() {
        let c = connector()
        c.connect()
        try? "#!/bin/bash\n# edited\n".write(to: installedScript, atomically: true, encoding: .utf8)
        c.check()
        #expect(c.status == .needsUpdate("The hook script is out of date"))
    }

    @Test func disconnectRemovesOnlyWhatConnectAdded() {
        home.write(".claude/settings.json", """
        {"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"my-stop.sh"}]}]}}
        """)
        let c = connector()
        c.connect()
        c.disconnect()
        let s = settings()
        #expect(c.status == .notConnected)
        #expect(ourHandlerCount() == 0)
        #expect(!FileManager.default.fileExists(atPath: installedScript.path))
        #expect(s["model"] as? String == "opus")
        #expect(Set((s["hooks"] as? [String: Any] ?? [:]).keys) == ["Stop"])
    }

    @Test func disconnectDropsAnEmptyHooksKey() {
        let c = connector()
        c.connect()
        c.disconnect()
        #expect(settings()["hooks"] == nil)
    }

    @Test func leavesAnInvalidSettingsFileUntouched() throws {
        home.write(".claude/settings.json", "{ not json")
        let c = connector()
        c.check()
        guard case .unavailable = c.status else {
            Issue.record("expected unavailable, got \(c.status)")
            return
        }
        c.connect()
        #expect(try String(contentsOf: settingsFile, encoding: .utf8) == "{ not json")
        #expect(c.lastResult?.ok == false)
    }

    // MARK: Keeping the file's layout

    /// A settings file laid out the way Claude Code writes it: two-space
    /// indent, keys in the user's order (not alphabetical).
    let userFile = """
    {
      "model": "opus",
      "permissions": {
        "allow": [
          "Bash(ls:*)"
        ]
      },
      "hooks": {
        "Stop": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "my-stop.sh",
                "timeout": 60
              }
            ]
          }
        ]
      },
      "alwaysThinkingEnabled": true
    }

    """

    @Test func connectKeepsKeyOrderAndLayout() throws {
        try #require(AgentConnector.findJQ() != nil, "jq is needed for this test")
        home.write(".claude/settings.json", userFile)
        connector().connect()
        let text = try String(contentsOf: settingsFile, encoding: .utf8)
        #expect(!text.contains("\" : "))
        let keys = ["\"model\"", "\"permissions\"", "\"hooks\"", "\"alwaysThinkingEnabled\""]
        let positions = keys.compactMap { text.range(of: $0)?.lowerBound }
        #expect(positions.count == keys.count && positions == positions.sorted())
        #expect(text.hasPrefix("{\n  \"model\": \"opus\",\n  \"permissions\": {"))
        #expect(ourHandlerCount() == snippetEventCount)
        let stop = text.range(of: "\"Stop\"")!.lowerBound
        #expect(text.range(of: "my-stop.sh")!.lowerBound > stop)
    }

    @Test func connectThenDisconnectGivesBackTheSameFile() throws {
        try #require(AgentConnector.findJQ() != nil, "jq is needed for this test")
        home.write(".claude/settings.json", userFile)
        let c = connector()
        c.connect()
        c.disconnect()
        #expect(try String(contentsOf: settingsFile, encoding: .utf8) == userFile)
    }

    @Test func connectingAgainLeavesTheFileUnchanged() throws {
        try #require(AgentConnector.findJQ() != nil, "jq is needed for this test")
        home.write(".claude/settings.json", userFile)
        let c = connector()
        c.connect()
        let first = try String(contentsOf: settingsFile, encoding: .utf8)
        c.connect()
        #expect(try String(contentsOf: settingsFile, encoding: .utf8) == first)
    }

    @Test func worksWithoutJQ() {
        home.write(".claude/settings.json", userFile)
        let c = AgentConnector(.claudeCode, home: home.url, resources: resources, jq: nil)
        c.connect()
        #expect(c.status == .connected)
        #expect(ourHandlerCount() == snippetEventCount)
        #expect(settings()["model"] as? String == "opus")
        c.disconnect()
        #expect(ourHandlerCount() == 0)
    }

    @Test func isUnavailableOutsideTheAppBundle() {
        let c = AgentConnector(.claudeCode, home: home.url, resources: nil)
        c.check()
        guard case .unavailable = c.status else {
            Issue.record("expected unavailable, got \(c.status)")
            return
        }
    }
}

/// Codex and Cursor, which keep their hooks in their own files.
@Suite struct OtherAgentConnectorTests {
    let home = TempDir()
    let resources = repoRoot.appendingPathComponent("hooks")
    var script: URL { home.path(".notchkeeper/hooks/notchkeeper-status.sh") }

    func connector(_ integration: AgentConnector.Integration, jq: String? = AgentConnector.findJQ()) -> AgentConnector {
        AgentConnector(integration, home: home.url, resources: resources, jq: jq)
    }

    @Test(arguments: [true, false])
    func codexGetsGroupedHooksWithTheFullScriptPath(withJQ: Bool) {
        let c = connector(.codex, jq: withJQ ? AgentConnector.findJQ() : nil)
        c.connect()
        #expect(c.status == .connected)
        let hooks = readJSON(home.path(".codex/hooks.json"))?["hooks"] as? [String: [[String: Any]]] ?? [:]
        let command = (hooks["Stop"]?.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String
        #expect(command == "\(home.url.path)/.notchkeeper/hooks/notchkeeper-status.sh done codex")
        #expect(Set(hooks.keys) == ["UserPromptSubmit", "PostToolUse", "PermissionRequest", "Stop", "SessionEnd"])
    }

    @Test(arguments: [true, false])
    func cursorGetsFlatHooksAVersionAndKeepsTheUsersOwn(withJQ: Bool) {
        home.write(".cursor/hooks.json", #"{"version": 1, "hooks": {"stop": [{"command": "./hooks/mine.sh"}]}}"#)
        let c = connector(.cursor, jq: withJQ ? AgentConnector.findJQ() : nil)
        c.connect()
        #expect(c.status == .connected)
        var json = readJSON(home.path(".cursor/hooks.json")) ?? [:]
        #expect(json["version"] as? Int == 1)
        var stop = (json["hooks"] as? [String: [[String: Any]]])?["stop"]?.compactMap { $0["command"] as? String }
        #expect(stop == ["./hooks/mine.sh", "\(home.url.path)/.notchkeeper/hooks/notchkeeper-status.sh stop cursor"])

        c.disconnect()
        #expect(c.status == .notConnected)
        json = readJSON(home.path(".cursor/hooks.json")) ?? [:]
        stop = (json["hooks"] as? [String: [[String: Any]]])?["stop"]?.compactMap { $0["command"] as? String }
        #expect(stop == ["./hooks/mine.sh"])
    }

    @Test func aNewCursorFileGetsItsVersion() {
        connector(.cursor).connect()
        #expect(readJSON(home.path(".cursor/hooks.json"))?["version"] as? Int == 1)
    }

    @Test func theSharedScriptStaysWhileAnotherAgentUsesIt() {
        let claude = connector(.claudeCode)
        let cursor = connector(.cursor)
        claude.connect()
        cursor.connect()
        cursor.disconnect()
        #expect(FileManager.default.fileExists(atPath: script.path))
        #expect(claude.status == .connected)
        claude.disconnect()
        #expect(!FileManager.default.fileExists(atPath: script.path))
    }

    @Test func eachAgentIsCheckedOnItsOwn() {
        connector(.codex).connect()
        let cursor = connector(.cursor)
        cursor.check()
        #expect(cursor.status == .notConnected)
    }
}
