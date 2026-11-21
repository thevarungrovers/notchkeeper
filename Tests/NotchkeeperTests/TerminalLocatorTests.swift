import Foundation
import Testing
@testable import Notchkeeper

@Suite struct TerminalLocatorTests {
    typealias Process = TerminalLocator.ClaudeProcess

    func session(_ id: String, cwd: String, tty: String = "") -> Session {
        Session(id: id, state: .done, cwd: cwd, project: "p", title: "", message: "",
                ts: Date(), started: Date(), tty: tty)
    }

    // MARK: Finding the process

    @Test func matchesTheProcessStartedWithTheSessionID() {
        let processes = [Process(pid: 1, tty: "ttys004", arguments: "/usr/local/bin/claude --session-id aaaa-1111"),
                         Process(pid: 2, tty: "ttys009", arguments: "/usr/local/bin/claude")]
        let s = session("aaaa-1111", cwd: "/tmp/anywhere")
        #expect(TerminalLocator.tty(for: s, others: [s], processes: processes, directory: { _ in nil }) == "/dev/ttys004")
    }

    @Test func otherwiseMatchesTheOnlyProcessInTheSessionsFolder() {
        let processes = [Process(pid: 1, tty: "ttys004", arguments: "claude"),
                         Process(pid: 2, tty: "ttys009", arguments: "claude")]
        let folders: [Int32: String] = [1: "/tmp/other", 2: "/tmp/demo-project"]
        let s = session("bbbb", cwd: "/tmp/demo-project")
        #expect(TerminalLocator.tty(for: s, others: [s], processes: processes, directory: { folders[$0] }) == "/dev/ttys009")
    }

    @Test func skipsTabsOtherSessionsOwn() {
        let processes = [Process(pid: 1, tty: "ttys004", arguments: "claude --session-id cccc"),
                         Process(pid: 2, tty: "ttys005", arguments: "claude"),
                         Process(pid: 3, tty: "ttys009", arguments: "claude")]
        let folder: (Int32) -> String? = { _ in "/tmp/shared" }
        let target = session("dddd", cwd: "/tmp/shared")
        let byID = session("cccc", cwd: "/tmp/shared")
        let byHook = session("eeee", cwd: "/tmp/shared", tty: "/dev/ttys005")
        #expect(TerminalLocator.tty(for: target, others: [target, byID, byHook],
                                    processes: processes, directory: folder) == "/dev/ttys009")
    }

    @Test func givesUpWhenTwoProcessesShareTheFolder() {
        let processes = [Process(pid: 1, tty: "ttys004", arguments: "claude"),
                         Process(pid: 2, tty: "ttys009", arguments: "claude")]
        let s = session("ffff", cwd: "/tmp/shared")
        #expect(TerminalLocator.tty(for: s, others: [s], processes: processes, directory: { _ in "/tmp/shared" }) == nil)
    }

    @Test func givesUpWithoutAFolder() {
        let processes = [Process(pid: 1, tty: "ttys004", arguments: "claude")]
        let s = session("gggg", cwd: "")
        #expect(TerminalLocator.tty(for: s, others: [s], processes: processes, directory: { _ in "" }) == nil)
    }

    // MARK: Parsing ps

    @Test func keepsClaudeProcessesWithATerminal() {
        let ps = """
          85790 ttys003  /usr/local/bin/claude --session-id 7a25
          30409 ??       claude -p headless run
            501 ttys001  -/bin/zsh
          62301 ttys004  claude
          70000 ttys006  /usr/bin/claude-helper
        """
        #expect(TerminalLocator.parseProcessList(ps) == [
            Process(pid: 85790, tty: "ttys003", arguments: "/usr/local/bin/claude --session-id 7a25"),
            Process(pid: 62301, tty: "ttys004", arguments: "claude"),
        ])
    }

    @Test func readsThisProcessesFolder() {
        let here = FileManager.default.currentDirectoryPath
        let found = TerminalLocator.currentDirectory(of: ProcessInfo.processInfo.processIdentifier)
        #expect(found.map { ($0 as NSString).resolvingSymlinksInPath } == (here as NSString).resolvingSymlinksInPath)
    }

    // MARK: Parsing cmux

    let tree = """
    window window:1 99999999-0000-0000-0000-000000000000 [current] ◀ active
    ├── workspace workspace:1 11111111-1111-1111-1111-111111111111 "Demo One"
    │   └── pane pane:1 22222222-2222-2222-2222-222222222222 [focused]
    │       └── surface surface:81 33333333-3333-3333-3333-333333333333 [terminal] "~/dev/demo-one" [selected] tty=ttys001
    ├── workspace workspace:2 44444444-4444-4444-4444-444444444444 "workspace: tricky name"
    │   └── pane pane:2 55555555-5555-5555-5555-555555555555 [focused]
    │       ├── surface surface:27 66666666-6666-6666-6666-666666666666 [terminal] "notes" tty=ttys008
    │       └── surface surface:28 77777777-7777-7777-7777-777777777777 [terminal] "✳ demo task" [selected] tty=ttys009
    """

    @Test func findsTheCmuxPaneForATerminalDevice() {
        let pane = TerminalLocator.parseCmuxTree(tree, tty: "/dev/ttys009")
        #expect(pane?.workspace == "44444444-4444-4444-4444-444444444444")
        #expect(pane?.surface == "77777777-7777-7777-7777-777777777777")
        #expect(TerminalLocator.parseCmuxTree(tree, tty: "ttys001")?.surface == "33333333-3333-3333-3333-333333333333")
    }

    @Test func doesNotConfuseSimilarDevices() {
        #expect(TerminalLocator.parseCmuxTree(tree, tty: "/dev/ttys00") == nil)
        #expect(TerminalLocator.parseCmuxTree(tree, tty: "/dev/ttys099") == nil)
    }
}
