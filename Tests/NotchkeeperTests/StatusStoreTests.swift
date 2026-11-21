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

    @Test func statusFromAnOlderHookStillPlaysSounds() {
        write("old.json", ["state": "working", "cwd": "/tmp/o", "ts": now])
        let (store, played, _) = listeningStore()
        write("old.json", ["state": "done", "cwd": "/tmp/o", "ts": now])
        store.refresh()
        #expect(played() == [settings.doneSound])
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
