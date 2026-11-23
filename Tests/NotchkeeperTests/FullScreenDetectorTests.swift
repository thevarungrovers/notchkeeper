import Foundation
import Testing
@testable import Notchkeeper

/// Window lists shaped like the ones macOS reports, on a made-up 1470×956
/// laptop screen with a 33 pt menu bar.
@Suite struct FullScreenDetectorTests {
    typealias W = FullScreenDetector.Window

    let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    let me: pid_t = 1
    let app: pid_t = 50
    let other: pid_t = 60

    var menuBar: [W] {
        [W(layer: 24, pid: 0, bounds: CGRect(x: 0, y: 0, width: 1470, height: 33)),
         W(layer: 25, pid: 9, bounds: CGRect(x: 1286, y: 0, width: 42, height: 33)),
         W(layer: 25, pid: 9, bounds: CGRect(x: 1328, y: 0, width: 144, height: 33)),
         W(layer: 27, pid: me, bounds: CGRect(x: 612, y: 0, width: 247, height: 32))]
    }

    /// The app's window fills the screen below the menu bar strip.
    var filling: W { W(layer: 0, pid: app, bounds: CGRect(x: 0, y: 33, width: 1470, height: 923)) }

    func check(_ windows: [W]) -> Bool {
        FullScreenDetector.isFullScreen(screen: screen, menuStrip: 33, windows: windows, ownPID: me)
    }

    @Test func aZoomedWindowUnderTheMenuBarIsNotFullScreen() {
        #expect(!check(menuBar + [filling]))
    }

    @Test func aFullScreenWindowWithoutStatusIconsIs() {
        let menuBarOnly = menuBar.filter { $0.layer != 25 }
        #expect(check(menuBarOnly + [filling]))
    }

    @Test func aFullScreenWindowWithItsTitleStripIsEvenIfStatusIconsLinger() {
        let titleStrip = W(layer: 26, pid: app, bounds: CGRect(x: 0, y: 0, width: 1470, height: 33))
        #expect(check(menuBar + [filling, titleStrip]))
        // Another app's strip doesn't count.
        let someoneElses = W(layer: 26, pid: other, bounds: titleStrip.bounds)
        #expect(!check(menuBar + [filling, someoneElses]))
    }

    @Test func aPresentationCoveringTheWholeScreenIs() {
        let slides = W(layer: 0, pid: app, bounds: screen)
        #expect(check([slides]))
    }

    @Test func smallerWindowsAndOurOwnDoNotCount() {
        let small = W(layer: 0, pid: app, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        let tall = W(layer: 0, pid: app, bounds: CGRect(x: 0, y: 33, width: 1000, height: 923))
        let ours = W(layer: 0, pid: me, bounds: screen)
        #expect(!check([small, tall, ours]))
    }

    @Test func aFullScreenAppOnAnotherScreenDoesNotCount() {
        let elsewhere = W(layer: 0, pid: app, bounds: CGRect(x: -1080, y: -1080, width: 1920, height: 1080))
        #expect(!check(menuBar.filter { $0.layer != 25 } + [elsewhere]))
    }

    @Test func convertsScreenFramesToWindowListCoordinates() {
        // A monitor above the primary screen, as AppKit reports it.
        let monitor = CGRect(x: -1080, y: 956, width: 1920, height: 1080)
        #expect(FullScreenDetector.windowListRect(for: monitor, primaryHeight: 956)
            == CGRect(x: -1080, y: -1080, width: 1920, height: 1080))
    }
}
