import CoreGraphics
import XCTest
@testable import MidstileCore

final class WindowStackingTests: XCTestCase {
    private func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    private func window(_ pid: Int32, _ frame: CGRect) -> WindowStacking.Window {
        WindowStacking.Window(pid: pid, frame: frame)
    }

    private func entry(_ pid: Int32, _ bounds: CGRect, layer: Int = 0, alpha: Double = 1) -> WindowListEntry {
        WindowListEntry(pid: pid, layer: layer, bounds: bounds, alpha: alpha)
    }

    /// Three windows of three apps, each lying over the one before.
    private var cascade: [WindowStacking.Window] {
        [window(10, rect(0, 0, 400, 300)), window(20, rect(100, 100, 400, 300)), window(30, rect(200, 200, 400, 300))]
    }

    // MARK: - Reading the order

    func testOrderIsReadFromTheListRearmostFirst() {
        // Arrange: the list has the frontmost window first.
        let windows = cascade
        let entries = [entry(20, windows[1].frame), entry(30, windows[2].frame), entry(10, windows[0].frame)]

        // Act
        let order = WindowStacking.backToFront(of: windows, in: entries)

        // Assert
        XCTAssertEqual(order, [0, 2, 1])
    }

    func testWindowsOfOneAppAreToldApartByTheirFrames() {
        // Arrange
        let windows = [window(10, rect(0, 0, 400, 300)), window(10, rect(500, 0, 400, 300))]
        let entries = [entry(10, rect(500, 1, 400, 300)), entry(10, rect(0, 0, 400, 300))]

        // Act
        let order = WindowStacking.backToFront(of: windows, in: entries)

        // Assert
        XCTAssertEqual(order, [0, 1])
    }

    func testEntryGoesToTheNearestOfTwoWindowsWithinTheTolerance() {
        // Arrange: two windows of one app a point apart; the frontmost entry
        // is exactly the second one.
        let windows = [window(10, rect(0, 0, 400, 300)), window(10, rect(1, 0, 400, 300))]
        let entries = [entry(10, rect(1, 0, 400, 300)), entry(10, rect(0, 0, 400, 300))]

        // Act
        let order = WindowStacking.backToFront(of: windows, in: entries)

        // Assert
        XCTAssertEqual(order, [0, 1])
    }

    func testEntriesThatAreNotTheWindowAreNotMatched() {
        // Arrange: the same frame in another app, on the Dock's layer and
        // invisible, and the same app with another frame.
        let windows = [window(10, rect(0, 0, 400, 300))]
        let entries = [
            entry(99, rect(0, 0, 400, 300)),
            entry(10, rect(0, 0, 400, 300), layer: 20),
            entry(10, rect(0, 0, 400, 300), alpha: 0),
            entry(10, rect(0, 0, 400, 310))
        ]

        // Act
        let order = WindowStacking.backToFront(of: windows, in: entries)

        // Assert
        XCTAssertEqual(order, [])
    }

    func testTwoWindowsOfOneAppOnTheSameSpotAreBothFound() {
        // Arrange
        let frame = rect(0, 0, 400, 300)
        let windows = [window(10, frame), window(10, frame)]
        let entries = [entry(10, frame), entry(10, frame)]

        // Act
        let order = WindowStacking.backToFront(of: windows, in: entries)

        // Assert
        XCTAssertEqual(order.sorted(), [0, 1])
    }

    func testWindowMissingFromTheListIsLeftOut() {
        // Arrange
        let windows = [window(10, rect(0, 0, 400, 300)), window(20, rect(100, 100, 400, 300))]
        let entries = [entry(20, windows[1].frame)]

        // Act
        let order = WindowStacking.backToFront(of: windows, in: entries)

        // Assert
        XCTAssertEqual(order, [1])
    }

    // MARK: - Comparing

    func testSameOrderIsRespected() {
        // Act
        let respected = WindowStacking.isRespected([0, 1, 2], by: [0, 1, 2], windows: cascade)

        // Assert
        XCTAssertTrue(respected)
    }

    func testOverlappingWindowsInTheWrongOrderAreNotRespected() {
        // Act
        let respected = WindowStacking.isRespected([0, 1, 2], by: [0, 2, 1], windows: cascade)

        // Assert
        XCTAssertFalse(respected)
    }

    func testWindowsThatDoNotOverlapMayBeInAnyOrder() {
        // Arrange: the first two are next to each other; the third lies over
        // both and is in front of both.
        let windows = [window(10, rect(0, 0, 400, 300)), window(20, rect(400, 0, 400, 300)), window(30, rect(200, 200, 400, 300))]

        // Act
        let respected = WindowStacking.isRespected([0, 1, 2], by: [1, 0, 2], windows: windows)

        // Assert
        XCTAssertTrue(respected)
    }

    func testWindowMissingFromTheActualOrderIsNotCompared() {
        // Act
        let wrongWayRound = WindowStacking.isRespected([0, 1, 2], by: [2, 0], windows: cascade)
        let rightWayRound = WindowStacking.isRespected([0, 1, 2], by: [0, 2], windows: cascade)

        // Assert
        XCTAssertFalse(wrongWayRound)
        XCTAssertTrue(rightWayRound)
    }

    func testTwoWindowsOfOneAppOnTheSameSpotAreNotCompared() {
        // Arrange: two maximized windows of one app and a window of another
        // app over them. Which of the two is in front cannot be read.
        let full = rect(0, 0, 1000, 600)
        let windows = [window(10, full), window(10, full), window(20, rect(0, 300, 400, 300))]

        // Act
        let respected = WindowStacking.isRespected([0, 1, 2], by: [1, 0, 2], windows: windows)
        let otherAppBehind = WindowStacking.isRespected([0, 1, 2], by: [2, 1, 0], windows: windows)

        // Assert
        XCTAssertTrue(respected)
        XCTAssertFalse(otherAppBehind)
    }

    func testTwoAppsOnTheSameSpotAreCompared() {
        // Arrange
        let full = rect(0, 0, 1000, 600)
        let windows = [window(10, full), window(20, full)]

        // Act
        let respected = WindowStacking.isRespected([0, 1], by: [1, 0], windows: windows)

        // Assert
        XCTAssertFalse(respected)
    }

    // MARK: - What covers a window

    func testOnlyEntriesInFrontThatOverlapCoverAWindow() {
        // Arrange: the window of app 20 is asked about.
        let target = window(20, rect(100, 100, 400, 300))
        let over = entry(10, rect(0, 0, 400, 300))
        let beside = entry(10, rect(900, 0, 400, 300))
        let invisible = entry(10, rect(0, 0, 400, 300), alpha: 0)
        let floating = entry(10, rect(0, 0, 400, 300), layer: 25)
        let behind = entry(30, rect(200, 200, 400, 300))

        // Act
        let covering = WindowStacking.entries(
            covering: [target],
            in: [over, beside, invisible, floating, entry(20, target.frame), behind]
        )

        // Assert
        XCTAssertEqual(covering, [over])
    }

    func testWindowsAskedAboutDoNotCountAsCoveringEachOther() {
        // Arrange: the frontmost one lies over both others.
        let windows = cascade
        let entries = [entry(30, windows[2].frame), entry(10, windows[0].frame), entry(20, windows[1].frame)]

        // Act
        let covering = WindowStacking.entries(covering: [windows[1], windows[2]], in: entries)

        // Assert
        XCTAssertEqual(covering, [entries[1]])
    }

    func testWindowMissingFromTheListIsCoveredByNothing() {
        XCTAssertEqual(WindowStacking.entries(covering: [cascade[0]], in: [entry(20, cascade[1].frame)]), [])
    }
}
