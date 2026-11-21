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
