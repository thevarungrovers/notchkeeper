import Foundation
import Testing
@testable import Notchkeeper

@Suite struct TimeLabelTests {
    @Test(arguments: [(0, "0s"), (45, "45s"), (59, "59s"), (60, "1m"), (262, "4m"),
                      (3599, "59m"), (3600, "1h"), (3920, "1h 5m"), (-5, "0s")])
    func workingDuration(seconds: Int, expected: String) {
        #expect(TimeLabel.duration(seconds) == expected)
    }

    @Test(arguments: [(0, "now"), (59, "now"), (60, "1m"), (300, "5m"), (7200, "2h")])
    func age(seconds: Int, expected: String) {
        #expect(TimeLabel.age(seconds) == expected)
    }

    @Test func workingSessionsCountFromTheStartOfTheTurn() {
        let now = Date()
        func session(_ state: SessionState) -> Session {
            Session(id: "s", state: state, cwd: "", project: "p", title: "", message: "",
                    ts: now.addingTimeInterval(-10), started: now.addingTimeInterval(-262))
        }
        #expect(TimeLabel.text(for: session(.working), at: now) == "4m")
        #expect(TimeLabel.text(for: session(.done), at: now) == "now")
    }
}

@Suite struct TerminalActivatorTests {
    @Test(arguments: ["/dev/ttys003", "/dev/ttys10", "/dev/ttyp1"])
    func acceptsTerminalDevices(path: String) {
        #expect(TerminalActivator.validTTY(path) == path)
    }

    @Test(arguments: ["", "ttys003", "/dev/tty", "/dev/ttys003\" then", "/dev/../etc/passwd", "/dev/disk0"])
    func rejectsAnythingElse(path: String) {
        #expect(TerminalActivator.validTTY(path) == nil)
    }

    @Test func cmuxIDsAreHexAndDashesOnly() {
        #expect(TerminalActivator.isID("11111111-2222-3333-4444-555555555555"))
        #expect(!TerminalActivator.isID(""))
        #expect(!TerminalActivator.isID("workspace:5"))
        #expect(!TerminalActivator.isID("ACF1; rm"))
    }

    @Test func scriptsTargetTheGivenDevice() {
        #expect(TerminalActivator.iTermScript(tty: "/dev/ttys003").contains(#"tty of s is "/dev/ttys003""#))
        #expect(TerminalActivator.terminalScript(tty: "/dev/ttys003").contains(#"tty of t is "/dev/ttys003""#))
    }
}

@Suite struct MoreHintTests {
    let row = NotchStyle.rowHeight

    @Test func nothingIsHiddenWhenEverythingFits() {
        #expect(NotchStyle.hiddenRowsBelow(total: 3, visibleRows: 4, offset: 0).isEmpty)
        #expect(NotchStyle.hiddenRowsBelow(total: 4, visibleRows: 4, offset: 0).isEmpty)
    }

    @Test func countsTheRowsBelowTheVisiblePart() {
        #expect(NotchStyle.hiddenRowsBelow(total: 6, visibleRows: 4, offset: 0) == 4..<6)
        #expect(NotchStyle.hiddenRowsBelow(total: 6, visibleRows: 4, offset: row) == 5..<6)
        #expect(NotchStyle.hiddenRowsBelow(total: 6, visibleRows: 4, offset: 2 * row).isEmpty)
    }

    @Test func aRowCountsAsShownOnceHalfOfItIs() {
        #expect(NotchStyle.hiddenRowsBelow(total: 6, visibleRows: 4, offset: row / 2 - 1) == 4..<6)
        #expect(NotchStyle.hiddenRowsBelow(total: 6, visibleRows: 4, offset: row / 2) == 5..<6)
    }

    @Test func overscrollStaysInRange() {
        #expect(NotchStyle.hiddenRowsBelow(total: 6, visibleRows: 4, offset: -30) == 4..<6)
        #expect(NotchStyle.hiddenRowsBelow(total: 6, visibleRows: 4, offset: 10 * row).isEmpty)
    }

    @Test func theHintAddsHeightOnlyWhenTheListScrolls() {
        let fits = NotchStyle.expandedHeight(notchHeight: 32, sessions: 4, maxRows: 4)
        let scrolls = NotchStyle.expandedHeight(notchHeight: 32, sessions: 5, maxRows: 4)
        #expect(scrolls - fits == NotchStyle.moreHintHeight)
    }
}

@Suite struct StateCountTests {
    @Test func countsEachStateMostUrgentFirst() {
        let counts = NotchStyle.stateCounts([.working, .done, .working, .error, .working])
        #expect(counts.map(\.state) == [.error, .done, .working])
        #expect(counts.map(\.count) == [1, 1, 3])
    }

    @Test func leavesIdleOutWhenAllFiveStatesShow() {
        let counts = NotchStyle.stateCounts([.idle, .working, .done, .error, .needsYou])
        #expect(counts.map(\.state) == [.needsYou, .error, .done, .working])
        #expect(NotchStyle.stateCounts([.idle, .working]).map(\.state) == [.working, .idle])
    }
}
