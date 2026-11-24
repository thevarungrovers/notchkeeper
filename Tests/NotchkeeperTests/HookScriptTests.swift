import Foundation
import Testing

/// Runs hooks/notchkeeper-status.sh the way Claude Code does: payload on
/// stdin, state as the argument, with HOME pointed at a temporary folder.
@Suite struct HookScriptTests {
    let home = TempDir()
    let script = repoRoot.appendingPathComponent("hooks/notchkeeper-status.sh").path

    var statusFile: URL { home.path(".notchkeeper/status/s1.json") }

    @discardableResult
    func hook(_ state: String, _ payload: [String: Any], env extra: [String: String] = [:]) -> (status: Int32, output: String) {
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return hook(state, raw: String(data: data, encoding: .utf8)!, env: extra)
    }

    @discardableResult
    func hook(_ state: String, raw: String, env extra: [String: String] = [:]) -> (status: Int32, output: String) {
        var env = ["HOME": home.url.path, "PATH": ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"]
        env.merge(extra) { $1 }
        return run("/bin/bash", [script, state], input: raw, environment: env)
    }

    func status() -> [String: Any] { readJSON(statusFile) ?? [:] }

    @discardableResult
    func hook(_ state: String, agent: String, _ payload: [String: Any]) -> (status: Int32, output: String) {
        let data = try! JSONSerialization.data(withJSONObject: payload)
        let env = ["HOME": home.url.path, "PATH": ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"]
        return run("/bin/bash", [script, state, agent], input: String(data: data, encoding: .utf8)!, environment: env)
    }

    // MARK: Other agents

    @Test func claudeCodeIsTheDefaultAgent() {
        hook("working", ["session_id": "s1", "cwd": "/tmp/demo-project"])
        #expect(status()["agent"] as? String == "claude-code")
    }

    @Test func codexUsesTheSameFieldsAndNamesItself() {
        let result = hook("needs_you", agent: "codex", [
            "session_id": "s1", "cwd": "/tmp/demo-project", "hook_event_name": "PermissionRequest",
            "tool_name": "shell", "tool_input": ["description": "Run the tests"],
        ])
        #expect(result.output.isEmpty)
        #expect(status()["agent"] as? String == "codex")
        #expect(status()["state"] as? String == "needs_you")
        #expect(status()["message"] as? String == "Run the tests")
    }

    @Test func cursorGetsItsRequiredReplyAndItsOwnFields() {
        let result = hook("prompt", agent: "cursor", [
            "conversation_id": "s1", "workspace_roots": ["/tmp/demo-project"], "hook_event_name": "beforeSubmitPrompt",
        ])
        #expect(result.output.trimmingCharacters(in: .whitespacesAndNewlines) == #"{"continue":true}"#)
        #expect(status()["state"] as? String == "working")
        #expect(status()["cwd"] as? String == "/tmp/demo-project")
        #expect(status()["agent"] as? String == "cursor")
    }

    @Test func cursorsToolUseIsAPendingWaitWithANeutralReply() {
        let result = hook("ask", agent: "cursor", [
            "conversation_id": "s1", "hook_event_name": "preToolUse",
            "tool_name": "Shell", "tool_input": ["command": "make   test"],
        ])
        #expect(result.output.trimmingCharacters(in: .whitespacesAndNewlines) == "{}")
        #expect(status()["state"] as? String == "needs_you")
        #expect(status()["pending"] as? Bool == true)
        #expect(status()["message"] as? String == "Allow Shell: make test")
        hook("working", agent: "cursor", ["conversation_id": "s1", "hook_event_name": "postToolUse"])
        #expect(status()["pending"] as? Bool == false)
    }

    @Test func cursorsStopStatusPicksDoneOrError() {
        hook("stop", agent: "cursor", ["conversation_id": "s1", "hook_event_name": "stop", "status": "error"])
        #expect(status()["state"] as? String == "error")
        hook("stop", agent: "cursor", ["conversation_id": "s1", "hook_event_name": "stop", "status": "aborted"])
        #expect(status()["state"] as? String == "done")
    }

    @Test func aPromptRestartsTheTurnsClock() throws {
        hook("working", ["session_id": "s1", "cwd": "/tmp/p", "hook_event_name": "PostToolUse"])
        var s = status()
        s["started"] = 1000
        let data = try JSONSerialization.data(withJSONObject: s)
        try data.write(to: statusFile)
        hook("prompt", agent: "cursor", ["conversation_id": "s1", "hook_event_name": "beforeSubmitPrompt"])
        #expect(status()["started"] as? Int != 1000)
    }

    // MARK: Basics

    @Test func writesWorkingStatus() {
        let result = hook("working", ["session_id": "s1", "cwd": "/tmp/demo-project", "hook_event_name": "UserPromptSubmit"])
        #expect(result.status == 0)
        #expect(result.output.isEmpty)
        let s = status()
        #expect(s["state"] as? String == "working")
        #expect(s["cwd"] as? String == "/tmp/demo-project")
        #expect(s["project"] as? String == "demo-project")
        #expect(s["ts"] as? Int != nil)
        #expect(s["started"] as? Int == s["ts"] as? Int)
    }

    @Test func clearDeletesTheFile() {
        hook("working", ["session_id": "s1", "cwd": "/tmp/d"])
        #expect(FileManager.default.fileExists(atPath: statusFile.path))
        hook("clear", ["session_id": "s1"])
        #expect(!FileManager.default.fileExists(atPath: statusFile.path))
    }

    @Test func badInputExitsZeroAndWritesNothing() {
        #expect(hook("working", raw: "not json").status == 0)
        #expect(hook("working", raw: "").status == 0)
        #expect(hook("bogus-state", ["session_id": "s1"]).status == 0)
        #expect(!FileManager.default.fileExists(atPath: home.path(".notchkeeper/status").path)
            || (try? FileManager.default.contentsOfDirectory(atPath: home.path(".notchkeeper/status").path))?.isEmpty == true)
    }

    @Test func sessionIDCannotEscapeTheStatusFolder() {
        hook("working", ["session_id": "../../evil; rm -rf ~", "cwd": "/tmp/d"])
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path(".notchkeeper/status").path)) ?? []
        #expect(names == ["....evilrm-rf.json"])
        #expect(!FileManager.default.fileExists(atPath: home.path("evil").path))
    }

    @Test func keepsCwdWhenAnEventOmitsIt() {
        hook("working", ["session_id": "s1", "cwd": "/tmp/demo-project"])
        hook("needs_you", ["session_id": "s1", "message": "Claude needs your permission"])
        #expect(status()["cwd"] as? String == "/tmp/demo-project")
    }

    // MARK: Messages

    @Test func permissionRequestDescribesTheTool() {
        hook("needs_you", ["session_id": "s1", "hook_event_name": "PermissionRequest",
                           "tool_name": "Bash", "tool_input": ["command": "npm   run\n test"]])
        #expect(status()["message"] as? String == "Allow Bash: npm run test")
        hook("needs_you", ["session_id": "s1", "hook_event_name": "PermissionRequest", "tool_name": "Edit"])
        #expect(status()["message"] as? String == "Allow Edit")
    }

    @Test func stopFailureShowsTheError() {
        hook("error", ["session_id": "s1", "hook_event_name": "StopFailure", "error": "rate_limit",
                       "last_assistant_message": "API Error: Rate limit reached"])
        #expect(status()["state"] as? String == "error")
        #expect(status()["message"] as? String == "API Error: Rate limit reached")
        hook("error", ["session_id": "s1", "hook_event_name": "StopFailure", "error": "server_error"])
        #expect(status()["message"] as? String == "API error: server_error")
    }

    @Test func messagesAreStoredLiterally() {
        hook("needs_you", ["session_id": "s1", "message": "it's \"quoted\" $(whoami) `id`"])
        #expect(status()["message"] as? String == "it's \"quoted\" $(whoami) `id`")
    }

    // MARK: Turn timing

    @Test func startedIsCarriedThroughATurnAndResetByAPrompt() {
        home.write(".notchkeeper/status/s1.json", #"{"state":"working","cwd":"/tmp/d","ts":100,"started":100}"#)
        hook("working", ["session_id": "s1", "hook_event_name": "PostToolUse"])
        #expect(status()["started"] as? Int == 100)
        hook("needs_you", ["session_id": "s1", "hook_event_name": "PermissionRequest", "tool_name": "Bash"])
        #expect(status()["started"] as? Int == 100)
        hook("done", ["session_id": "s1", "hook_event_name": "Stop"])
        #expect(status()["started"] as? Int == 100)
        hook("working", ["session_id": "s1", "hook_event_name": "UserPromptSubmit"])
        #expect((status()["started"] as? Int ?? 0) > 100)
    }

    // MARK: Titles

    func transcript(_ lines: String...) -> String {
        home.write("transcript.jsonl", lines.joined(separator: "\n") + "\n").path
    }

    @Test func readsTheGeneratedTitle() {
        let t = transcript(#"{"type":"user","message":"hi"}"#, #"{"type":"ai-title","aiTitle":"Fix the login bug"}"#)
        hook("working", ["session_id": "s1", "hook_event_name": "UserPromptSubmit", "transcript_path": t])
        #expect(status()["title"] as? String == "Fix the login bug")
    }

    @Test func aRenamedTitleWins() {
        let t = transcript(#"{"type":"custom-title","customTitle":"My name"}"#,
                           #"{"type":"ai-title","aiTitle":"Generated name"}"#)
        hook("done", ["session_id": "s1", "hook_event_name": "Stop", "transcript_path": t])
        #expect(status()["title"] as? String == "My name")
    }

    @Test func textThatMentionsATitleRecordIsIgnored() {
        let t = transcript(#"{"type":"user","message":"see {\"type\":\"ai-title\",\"aiTitle\":\"fake\"}"}"#)
        hook("working", ["session_id": "s1", "hook_event_name": "UserPromptSubmit", "transcript_path": t])
        #expect(status()["title"] as? String == "")
    }

    @Test func aLineCutAtTheReadWindowIsSkipped() {
        let t = transcript(#"type":"ai-title","aiTitle":"cut"}"#, #"{"type":"ai-title","aiTitle":"Whole — \"quoted\""}"#)
        hook("working", ["session_id": "s1", "hook_event_name": "UserPromptSubmit", "transcript_path": t])
        #expect(status()["title"] as? String == "Whole — \"quoted\"")
    }

    @Test func aTitleOutsideTheLastMegabyteKeepsTheSavedOne() {
        let filler = String(repeating: #"{"type":"user","m":"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"}"# + "\n", count: 30_000)
        let t = home.write("big.jsonl", #"{"type":"ai-title","aiTitle":"Early title"}"# + "\n" + filler).path
        home.write(".notchkeeper/status/s1.json", #"{"state":"working","title":"Saved title","ts":1}"#)
        hook("working", ["session_id": "s1", "hook_event_name": "UserPromptSubmit", "transcript_path": t])
        #expect(status()["title"] as? String == "Saved title")
    }

    @Test func toolCallsReuseTheSavedTitle() {
        home.write(".notchkeeper/status/s1.json", #"{"state":"working","title":"Saved title","ts":1}"#)
        let t = transcript(#"{"type":"ai-title","aiTitle":"Newer title"}"#)
        hook("working", ["session_id": "s1", "hook_event_name": "PostToolUse", "transcript_path": t])
        #expect(status()["title"] as? String == "Saved title")
    }

    // MARK: Terminal

    @Test func recordsTheTerminalFromTheEnvironment() {
        hook("working", ["session_id": "s1", "cwd": "/tmp/d"], env: [
            "__CFBundleIdentifier": "com.example.term;rm",
            "CMUX_WORKSPACE_ID": "11111111-2222-3333-4444-555555555555",
            "CMUX_SURFACE_ID": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE$(x)",
        ])
        let s = status()
        #expect(s["terminal_app"] as? String == "com.example.termrm")
        #expect(s["cmux_workspace"] as? String == "11111111-2222-3333-4444-555555555555")
        #expect(s["cmux_surface"] as? String == "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEEx")
        let tty = s["tty"] as? String ?? ""
        #expect(tty.isEmpty || tty.hasPrefix("/dev/tty"))
    }

    @Test func keepsTheSavedTerminalDevice() {
        home.write(".notchkeeper/status/s1.json", #"{"state":"working","tty":"/dev/ttys042","ts":1}"#)
        hook("working", ["session_id": "s1", "hook_event_name": "PostToolUse"])
        #expect(status()["tty"] as? String == "/dev/ttys042")
    }
}
