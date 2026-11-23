import Foundation
import Testing
@testable import Notchkeeper

/// Made-up screen layouts: a laptop with a notch, and monitors without one.
enum Layout {
    static let laptop = ScreenInfo(
        id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isPrimary: true, isBuiltIn: true,
        notch: CGRect(x: 662, y: 950, width: 188, height: 32), menuBarHeight: 32
    )
    static let laptopSecondary = ScreenInfo(
        id: 1, frame: CGRect(x: -1512, y: 0, width: 1512, height: 982), isPrimary: false, isBuiltIn: true,
        notch: CGRect(x: -850, y: 950, width: 188, height: 32), menuBarHeight: 32
    )
    static let monitor = ScreenInfo(
        id: 2, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), isPrimary: true,
        notch: nil, menuBarHeight: 24
    )
    static let monitorSecondary = ScreenInfo(
        id: 2, frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isPrimary: false,
        notch: nil, menuBarHeight: 24
    )
    static let secondMonitor = ScreenInfo(
        id: 3, frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440), isPrimary: false,
        notch: nil, menuBarHeight: 0
    )
    static let plainLaptop = ScreenInfo(
        id: 4, frame: CGRect(x: 0, y: 0, width: 1440, height: 900), isPrimary: true, isBuiltIn: true,
        notch: nil, menuBarHeight: 24
    )
}

@Suite struct DisplayRulesTests {
    typealias R = DisplayRules

    // MARK: Which screen

    @Test(arguments: DisplayChoice.allCases)
    func aSingleScreenIsAlwaysUsed(choice: DisplayChoice) {
        #expect(R.target(choice: choice, screens: [Layout.laptop])?.id == 1)
        #expect(R.target(choice: choice, screens: [Layout.monitor])?.id == 2)
    }

    @Test func builtInNotchUsesTheNotchEvenWhenAMonitorIsPrimary() {
        let screens = [Layout.monitor, Layout.laptopSecondary]
        #expect(R.target(choice: .builtInNotch, screens: screens)?.id == 1)
    }

    @Test func builtInNotchFallsBackToThePrimaryWithTheLidClosed() {
        let screens = [Layout.monitor, Layout.secondMonitor]
        #expect(R.target(choice: .builtInNotch, screens: screens)?.id == 2)
    }

    @Test func primaryUsesTheMenuBarScreen() {
        #expect(R.target(choice: .primary, screens: [Layout.laptop, Layout.monitorSecondary])?.id == 1)
        #expect(R.target(choice: .primary, screens: [Layout.monitor, Layout.laptopSecondary])?.id == 2)
    }

    @Test func followTheMouseUsesThePointersScreen() {
        let screens = [Layout.laptop, Layout.monitorSecondary]
        #expect(R.target(choice: .followMouse, screens: screens, mouse: CGPoint(x: 2000, y: 500))?.id == 2)
        #expect(R.target(choice: .followMouse, screens: screens, mouse: CGPoint(x: 300, y: 500))?.id == 1)
    }

    @Test func followTheMouseCountsTheVeryTopEdge() {
        let screens = [Layout.laptop, Layout.monitorSecondary]
        #expect(R.target(choice: .followMouse, screens: screens, mouse: CGPoint(x: 2000, y: 1080))?.id == 2)
    }

    @Test func followTheMouseKeepsTheCurrentScreenWhenThePointerIsElsewhere() {
        let screens = [Layout.laptop, Layout.monitorSecondary]
        let offScreen = CGPoint(x: 99_999, y: 99_999)
        #expect(R.target(choice: .followMouse, screens: screens, mouse: offScreen, current: 2)?.id == 2)
        #expect(R.target(choice: .followMouse, screens: screens, mouse: offScreen, current: 9)?.id == 1)
    }

    @Test func noScreensMeansNoTarget() {
        #expect(R.target(choice: .primary, screens: []) == nil)
    }

    // MARK: What Settings shows

    @Test func showOnAppearsOnlyWithTwoOrMoreScreens() {
        #expect(!R.showsDisplayChoice([Layout.laptop]))
        #expect(!R.showsDisplayChoice([Layout.monitor]))
        #expect(R.showsDisplayChoice([Layout.laptop, Layout.monitorSecondary]))
    }

    @Test func primaryIsHiddenWhenItIsTheNotchScreen() {
        #expect(R.displayChoices([Layout.laptop, Layout.monitorSecondary]) == [.builtInNotch, .followMouse])
        #expect(R.displayChoices([Layout.monitor, Layout.laptopSecondary]) == DisplayChoice.allCases)
    }

    @Test func builtInNotchIsHiddenWithoutANotchedScreen() {
        #expect(R.displayChoices([Layout.monitor, Layout.secondMonitor]) == [.primary, .followMouse])
        #expect(R.displayChoices([Layout.plainLaptop, Layout.monitorSecondary]) == [.primary, .followMouse])
    }

    @Test func aHiddenChoiceShowsAsTheOptionPickingTheSameScreen() {
        let notchPrimary = [Layout.laptop, Layout.monitorSecondary]
        let lidClosed = [Layout.monitor, Layout.secondMonitor]
        #expect(R.shownChoice(.primary, screens: notchPrimary) == .builtInNotch)
        #expect(R.shownChoice(.builtInNotch, screens: lidClosed) == .primary)
        #expect(R.shownChoice(.followMouse, screens: lidClosed) == .followMouse)
        #expect(R.shownChoice(.primary, screens: lidClosed) == .primary)
        // Each pairing really is the same screen.
        #expect(R.target(choice: .primary, screens: notchPrimary) == R.target(choice: .builtInNotch, screens: notchPrimary))
        #expect(R.target(choice: .builtInNotch, screens: lidClosed) == R.target(choice: .primary, screens: lidClosed))
    }

    @Test func pillSettingsFollowWhereThePillCanAppear() {
        let laptopAndMonitor = [Layout.laptop, Layout.monitorSecondary]
        let monitorPrimary = [Layout.monitor, Layout.laptopSecondary]
        let lidClosed = [Layout.monitor, Layout.secondMonitor]

        // One screen: only when it has no notch.
        #expect(!R.showsPillSettings(choice: .builtInNotch, screens: [Layout.laptop]))
        #expect(R.showsPillSettings(choice: .builtInNotch, screens: [Layout.monitor]))
        #expect(R.showsPillSettings(choice: .builtInNotch, screens: [Layout.plainLaptop]))

        // Built-in notch: only when there's no notch to use.
        #expect(!R.showsPillSettings(choice: .builtInNotch, screens: laptopAndMonitor))
        #expect(!R.showsPillSettings(choice: .builtInNotch, screens: monitorPrimary))
        #expect(R.showsPillSettings(choice: .builtInNotch, screens: lidClosed))

        // Primary: when the primary screen has no notch.
        #expect(!R.showsPillSettings(choice: .primary, screens: laptopAndMonitor))
        #expect(R.showsPillSettings(choice: .primary, screens: monitorPrimary))

        // Follow the mouse: when any screen lacks a notch.
        #expect(R.showsPillSettings(choice: .followMouse, screens: laptopAndMonitor))
        #expect(R.showsPillSettings(choice: .followMouse, screens: lidClosed))
    }

    // MARK: Size and position

    @Test func aNotchedScreenUsesTheHardwareNotch() {
        let g = R.geometry(on: Layout.laptop, pillWidth: 999, pillHeight: 99, pillOpenWidth: 555, notchOpenWidth: 400)
        #expect(g == .init(centerX: 756, top: 982, closedWidth: 188, closedHeight: 32, openWidth: 400))
    }

    @Test func aScreenWithoutANotchUsesThePillSettings() {
        let g = R.geometry(on: Layout.monitorSecondary, pillWidth: 160, pillHeight: nil, pillOpenWidth: 480, notchOpenWidth: 400)
        #expect(g == .init(centerX: 2472, top: 1080, closedWidth: 160, closedHeight: 24, openWidth: 480))
        let custom = R.geometry(on: Layout.monitorSecondary, pillWidth: 120, pillHeight: 30, pillOpenWidth: 480, notchOpenWidth: 400)
        #expect(custom.closedHeight == 30)
    }

    @Test func aScreenWithoutAMenuBarStillGetsAPillHeight() {
        let g = R.geometry(on: Layout.secondMonitor, pillWidth: 160, pillHeight: nil, pillOpenWidth: 400, notchOpenWidth: 400)
        #expect(g.closedHeight == 24)
    }
}
