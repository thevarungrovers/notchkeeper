import AppKit
import Foundation
import Testing
@testable import Notchkeeper

@Suite struct StatusStoreTests {
    let folder = TempDir()
    let now = Date().timeIntervalSince1970

    func write(_ name: String, _ fields: [String: Any]) {
        let data = try! JSONSerialization.data(withJSONObject: fields)
        folder.write(name, String(data: data, encoding: .utf8)!)
    }

    func load() -> [Session] {
        let store = StatusStore(directory: folder.url)
        store.refresh()
        return store.sessions
    }

    @Test func sortsByUrgencyThenMostRecent() {
        write("a.json", ["state": "working", "cwd": "/tmp/a", "ts": now])
        write("b.json", ["state": "done", "cwd": "/tmp/b", "ts": now - 60])
        write("c.json", ["state": "needs_you", "cwd": "/tmp/c", "ts": now - 120])
        write("d.json", ["state": "error", "cwd": "/tmp/d", "ts": now - 30])
        write("e.json", ["state": "done", "cwd": "/tmp/e", "ts": now - 10])
        #expect(load().map(\.id) == ["c", "d", "e", "b", "a"])
    }

    @Test func aQuietWorkingSessionBecomesIdle() {
        write("quiet.json", ["state": "working", "cwd": "/tmp/q", "ts": now - 2 * 60 * 60])
        write("busy.json", ["state": "working", "cwd": "/tmp/b", "ts": now - 30])
        let states = Dictionary(uniqueKeysWithValues: load().map { ($0.id, $0.state) })
        #expect(states == ["quiet": .idle, "busy": .working])
    }

    @Test func ignoresOtherFilesAndUnknownStates() {
        write("good.json", ["state": "done", "cwd": "/tmp/g", "ts": now])
        folder.write("notes.txt", "hello")
        folder.write("broken.json", "{ nope")
        write("weird.json", ["state": "sleeping", "cwd": "/tmp/w", "ts": now])
        write("idle.json", ["state": "idle", "cwd": "/tmp/i", "ts": now])
        #expect(load().map(\.id) == ["good"])
    }

    @Test func deletesFilesOlderThanTwelveHours() throws {
        write("old.json", ["state": "done", "cwd": "/tmp/o", "ts": now])
        let old = folder.path("old.json")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -13 * 3600)],
                                              ofItemAtPath: old.path)
        #expect(load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test func fillsInMissingFields() {
        write("s.json", ["state": "working", "cwd": "/tmp/demo-project", "title": "  Spaced title \n", "ts": now])
        let session = load().first
        #expect(session?.project == "demo-project")
        #expect(session?.title == "Spaced title")
        #expect(session?.started == session?.ts)
        #expect(session?.terminalApp == "")
    }

    @Test func readsTerminalFields() {
        write("s.json", ["state": "done", "cwd": "/tmp/d", "ts": now, "terminal_app": "com.cmuxterm.app",
                         "tty": "/dev/ttys003", "cmux_workspace": "W", "cmux_surface": "S"])
        let session = load().first
        #expect(session?.terminalApp == "com.cmuxterm.app")
        #expect(session?.tty == "/dev/ttys003")
        #expect(session?.cmuxWorkspace == "W")
        #expect(session?.cmuxSurface == "S")
    }

    // MARK: Sounds

    /// A store that records the sounds it would play, after a first refresh
    /// that adopts what's on disk silently.
    func listeningStore() -> (StatusStore, () -> [String], () -> Int) {
        let store = StatusStore(directory: folder.url)
        var played: [String] = []
        var attention = 0
        store.playSound = { played.append($0) }
        store.onAttention = { attention += 1 }
        store.isQuiet = { false }
        store.refresh()
        return (store, { played }, { attention })
    }

    let settings = AppSettings.shared

    @Test func readsWhetherASessionHasATerminal() {
        write("tab.json", ["state": "done", "cwd": "/tmp/t", "ts": now, "tty": "/dev/ttys003"])
        write("background.json", ["state": "done", "cwd": "/tmp/b", "ts": now, "tty": ""])
        write("older.json", ["state": "done", "cwd": "/tmp/o", "ts": now])
        let flags = Dictionary(uniqueKeysWithValues: load().map { ($0.id, $0.hasNoTerminal) })
        #expect(flags == ["tab": false, "background": true, "older": false])
    }

    @Test func sessionsInATerminalPlaySounds() {
        write("s.json", ["state": "working", "cwd": "/tmp/s", "ts": now, "tty": "/dev/ttys003"])
        let (store, played, attention) = listeningStore()
        write("s.json", ["state": "needs_you", "cwd": "/tmp/s", "ts": now, "tty": "/dev/ttys003"])
        store.refresh()
        write("s.json", ["state": "done", "cwd": "/tmp/s", "ts": now, "tty": "/dev/ttys003"])
        store.refresh()
        #expect(played() == [settings.needsYouSound, settings.doneSound])
        #expect(attention() == 1)
    }

    @Test func backgroundSessionsAreSilentButStillExpandTheNotch() {
        write("bg.json", ["state": "working", "cwd": "/tmp/bg", "ts": now, "tty": ""])
        let (store, played, attention) = listeningStore()
        write("bg.json", ["state": "needs_you", "cwd": "/tmp/bg", "ts": now, "tty": ""])
        store.refresh()
        write("bg.json", ["state": "error", "cwd": "/tmp/bg", "ts": now, "tty": ""])
        store.refresh()
        write("bg.json", ["state": "done", "cwd": "/tmp/bg", "ts": now, "tty": ""])
        store.refresh()
        #expect(played().isEmpty)
        #expect(attention() == 2)
        #expect(store.sessions.map(\.id) == ["bg"])
    }

    @Test func aBackgroundSessionDoesNotSilenceOthers() {
        write("bg.json", ["state": "working", "cwd": "/tmp/bg", "ts": now, "tty": ""])
        write("tab.json", ["state": "working", "cwd": "/tmp/t", "ts": now, "tty": "/dev/ttys003"])
        let (store, played, _) = listeningStore()
        write("bg.json", ["state": "needs_you", "cwd": "/tmp/bg", "ts": now, "tty": ""])
        write("tab.json", ["state": "done", "cwd": "/tmp/t", "ts": now, "tty": "/dev/ttys003"])
        store.refresh()
        #expect(played() == [settings.doneSound])
    }

    @Test func aMutedSessionIsSilentButStillExpandsTheNotch() {
        write("muted.json", ["state": "working", "cwd": "/tmp/m", "ts": now, "tty": "/dev/ttys003"])
        write("loud.json", ["state": "working", "cwd": "/tmp/l", "ts": now, "tty": "/dev/ttys004"])
        let (store, played, attention) = listeningStore()
        store.isMuted = { $0 == "muted" }
        write("muted.json", ["state": "needs_you", "cwd": "/tmp/m", "ts": now, "tty": "/dev/ttys003"])
        store.refresh()
        #expect(played().isEmpty)
        #expect(attention() == 1)
        write("loud.json", ["state": "done", "cwd": "/tmp/l", "ts": now, "tty": "/dev/ttys004"])
        store.refresh()
        #expect(played() == [settings.doneSound])
    }

    @Test func doNotDisturbHoldsBackSoundsAndOpeningButNotTheState() {
        write("s.json", ["state": "working", "cwd": "/tmp/s", "ts": now, "tty": "/dev/ttys003"])
        let (store, played, attention) = listeningStore()
        store.isQuiet = { true }
        write("s.json", ["state": "error", "cwd": "/tmp/s", "ts": now, "tty": "/dev/ttys003"])
        store.refresh()
        #expect(played().isEmpty)
        #expect(attention() == 0)
        #expect(store.sessions.first?.state == .error)

        // Once it's off, the next change rings as usual; the missed one doesn't.
        store.isQuiet = { false }
        store.refresh()
        #expect(played().isEmpty)
        write("s.json", ["state": "needs_you", "cwd": "/tmp/s", "ts": now, "tty": "/dev/ttys003"])
        store.refresh()
        #expect(played() == [settings.needsYouSound])
    }

    @Test func statusFromAnOlderHookStillPlaysSounds() {
        write("old.json", ["state": "working", "cwd": "/tmp/o", "ts": now])
        let (store, played, _) = listeningStore()
        write("old.json", ["state": "done", "cwd": "/tmp/o", "ts": now])
        store.refresh()
        #expect(played() == [settings.doneSound])
    }

    // MARK: Sessions whose Claude Code has quit

    typealias Proc = TerminalLocator.ClaudeProcess

    /// A status file from the current hook (it has a "tty" field), last changed `age` seconds ago.
    func writeHooked(_ id: String, cwd: String, age: TimeInterval = 300) throws {
        write("\(id).json", ["state": "done", "cwd": cwd, "ts": now, "tty": "/dev/ttys001"])
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)],
                                              ofItemAtPath: folder.path("\(id).json").path)
    }

    func store() -> StatusStore {
        let s = StatusStore(directory: folder.url)
        s.refresh()
        return s
    }

    @Test func aSessionWhoseProcessIsGoneIsRemovedAfterTwoChecks() throws {
        try writeHooked("gone", cwd: "/tmp/gone")
        let s = store()
        s.removeQuitSessions(processes: [])
        #expect(s.sessions.map(\.id) == ["gone"])
        s.removeQuitSessions(processes: [])
        #expect(s.sessions.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path("gone.json").path))
    }

    @Test func aProcessStartedWithTheSessionIDKeepsIt() throws {
        try writeHooked("abc-123", cwd: "/tmp/somewhere")
        let s = store()
        let running = [(Proc(pid: 1, tty: "ttys001", arguments: "claude --session-id abc-123"), String?.none)]
        s.removeQuitSessions(processes: running)
        s.removeQuitSessions(processes: running)
        #expect(s.sessions.map(\.id) == ["abc-123"])
    }

    @Test func aProcessInTheSameFolderKeepsIt() throws {
        try writeHooked("s", cwd: "/tmp/demo-project")
        let s = store()
        let running = [(Proc(pid: 1, tty: "??", arguments: "claude -p run"), Optional("/tmp/demo-project"))]
        s.removeQuitSessions(processes: running)
        s.removeQuitSessions(processes: running)
        #expect(s.sessions.map(\.id) == ["s"])
    }

    @Test func aProcessThatComesBackResetsTheCount() throws {
        try writeHooked("s", cwd: "/tmp/demo-project")
        let s = store()
        s.removeQuitSessions(processes: [])
        s.removeQuitSessions(processes: [(Proc(pid: 1, tty: "ttys001", arguments: "claude"), Optional("/tmp/demo-project"))])
        s.removeQuitSessions(processes: [])
        #expect(s.sessions.map(\.id) == ["s"])
    }

    @Test func aSessionThatJustChangedIsLeftAlone() throws {
        try writeHooked("new", cwd: "/tmp/new", age: 5)
        let s = store()
        s.removeQuitSessions(processes: [])
        s.removeQuitSessions(processes: [])
        #expect(s.sessions.map(\.id) == ["new"])
    }

    @Test func statusFromAnOlderHookOrAnotherToolIsLeftAlone() throws {
        write("old.json", ["state": "done", "cwd": "/tmp/old", "ts": now])
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -600)],
                                              ofItemAtPath: folder.path("old.json").path)
        let s = store()
        s.removeQuitSessions(processes: [])
        s.removeQuitSessions(processes: [])
        #expect(s.sessions.map(\.id) == ["old"])
    }

    @Test func listsBackgroundClaudeProcessesWhenAsked() {
        let ps = """
          100 ttys003  /usr/local/bin/claude --session-id a
          200 ??       claude -p run
          300 ??       /usr/bin/python3 job.py
        """
        #expect(TerminalLocator.parseProcessList(ps).map(\.pid) == [100])
        #expect(TerminalLocator.parseProcessList(ps, withTerminalOnly: false).map(\.pid) == [100, 200])
    }

    @Test func clearFinishedKeepsWorkingAndWaitingSessions() {
        write("w.json", ["state": "working", "cwd": "/tmp/w", "ts": now])
        write("n.json", ["state": "needs_you", "cwd": "/tmp/n", "ts": now])
        write("d.json", ["state": "done", "cwd": "/tmp/d", "ts": now])
        write("e.json", ["state": "error", "cwd": "/tmp/e", "ts": now])
        let store = StatusStore(directory: folder.url)
        store.refresh()
        store.clearFinished()
        #expect(Set(store.sessions.map(\.id)) == ["w", "n"])
    }
}

@Suite struct AgentFieldTests {
    let folder = TempDir()
    let now = Date().timeIntervalSince1970

    func write(_ name: String, _ fields: [String: Any]) {
        let data = try! JSONSerialization.data(withJSONObject: fields)
        folder.write(name, String(data: data, encoding: .utf8)!)
    }

    @Test func readsTheAgentAndDefaultsToClaudeCode() {
        write("a.json", ["state": "done", "cwd": "/tmp/a", "ts": now, "agent": " Codex "])
        write("b.json", ["state": "done", "cwd": "/tmp/b", "ts": now - 1])
        let store = StatusStore(directory: folder.url)
        store.refresh()
        #expect(store.sessions.map(\.agent) == ["codex", Agent.claudeCode])
    }

    @Test func otherAgentsAreNotCheckedForAClaudeProcess() throws {
        write("c.json", ["state": "done", "cwd": "/tmp/c", "ts": now, "tty": "/dev/ttys001", "agent": "codex"])
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -600)],
                                              ofItemAtPath: folder.path("c.json").path)
        let store = StatusStore(directory: folder.url)
        store.refresh()
        store.removeQuitSessions(processes: [])
        store.removeQuitSessions(processes: [])
        #expect(store.sessions.map(\.id) == ["c"])
    }

    typealias Proc = TerminalLocator.ClaudeProcess

    func cursorStore() throws -> StatusStore {
        write("k.json", ["state": "needs_you", "cwd": "/tmp/k", "ts": now, "tty": "/dev/ttys004", "agent": "cursor"])
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -600)],
                                              ofItemAtPath: folder.path("k.json").path)
        let store = StatusStore(directory: folder.url)
        store.refresh()
        return store
    }

    @Test func aQuitCursorCLISessionIsRemoved() throws {
        let store = try cursorStore()
        // A Claude Code process on the same terminal doesn't count.
        let others = [(Proc(pid: 1, tty: "ttys004", arguments: "claude"), String?.none)]
        store.removeQuitSessions(processes: others)
        store.removeQuitSessions(processes: others)
        #expect(store.sessions.isEmpty)
    }

    @Test func aRunningCursorCLIOnTheSessionsTerminalKeepsIt() throws {
        let store = try cursorStore()
        let cursor = [(Proc(pid: 2, tty: "ttys004", arguments: "/x/agent /x/cursor-agent/index.js", agent: "cursor"),
                       String?.none)]
        store.removeQuitSessions(processes: cursor)
        store.removeQuitSessions(processes: cursor)
        #expect(store.sessions.map(\.id) == ["k"])
    }

    @Test func findsCursorsCLIInTheProcessList() {
        let list = """
          9286 ttys004  /Users/someone/.local/bin/agent --use-system-ca /Users/someone/.local/share/cursor-agent/versions/1/index.js
          9300 ttys005  /usr/local/bin/agent --something-else
          9301 ttys006  claude --resume
        """
        let found = TerminalLocator.parseProcessList(list, agents: ["cursor", Agent.claudeCode])
        #expect(found.map(\.agent) == ["cursor", Agent.claudeCode])
        #expect(TerminalLocator.parseProcessList(list).map(\.pid) == [9301])
    }

    @Test func namesKnownAgentsAndKeepsOthersAsWritten() {
        #expect(Agent.name("codex") == "Codex")
        #expect(Agent.name(Agent.claudeCode) == "Claude Code")
        #expect(Agent.name("aider") == "aider")
    }

    @Test func badgePrefersTheAppIconThenTheSymbolThenTheName() {
        let icon = NSImage(size: NSSize(width: 1, height: 1))
        #expect(Agent.badge("codex", appIcon: { _ in icon }) == .appIcon(icon))
        #expect(Agent.badge("codex", appIcon: { _ in nil }) == .symbol("curlybraces"))
        #expect(Agent.badge(Agent.claudeCode, appIcon: { _ in nil }) == .symbol("asterisk"))
        #expect(Agent.badge("aider", appIcon: { _ in nil }) == .label("aider"))
    }
}

@Suite struct PendingWaitTests {
    let folder = TempDir()

    func write(age: TimeInterval) throws {
        let fields: [String: Any] = ["state": "needs_you", "pending": true, "cwd": "/tmp/p",
                                     "ts": Date().timeIntervalSince1970 - age, "agent": "cursor"]
        folder.write("s.json", String(data: try JSONSerialization.data(withJSONObject: fields), encoding: .utf8)!)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)],
                                              ofItemAtPath: folder.path("s.json").path)
    }

    func state() -> SessionState? {
        let store = StatusStore(directory: folder.url)
        store.refresh()
        return store.sessions.first?.state
    }

    @Test func aFreshPendingWaitStillShowsWorking() throws {
        try write(age: 0.5)
        #expect(state() == .working)
    }

    @Test func aPendingWaitThatLastsNeedsYou() throws {
        try write(age: StatusStore.pendingGrace + 1)
        #expect(state() == .needsYou)
    }
}
