import CoreGraphics
import XCTest
@testable import MidstileCore

final class OffscreenRescueTests: XCTestCase {
    // The primary (menu bar 25 pt, Dock 0) and a larger display to its left,
    // whose visible frame starts at the left edge of the primary.
    private let visibleFrames = [
        CGRect(x: 0, y: 25, width: 1440, height: 875),
        CGRect(x: -1920, y: -155, width: 1920, height: 1055)
    ]

    // MARK: - isOffscreen

    func testWindowInsideADisplayIsNotOffscreen() {
        XCTAssertFalse(OffscreenRescue.isOffscreen(CGRect(x: 100, y: 100, width: 800, height: 600), visibleFrames: visibleFrames))
    }

    func testWindowFillingTheVisibleFrameIsNotOffscreen() {
        XCTAssertFalse(OffscreenRescue.isOffscreen(visibleFrames[0], visibleFrames: visibleFrames))
    }

    func testWindowSpanningTwoDisplaysIsNotOffscreen() {
        let window = CGRect(x: -400, y: 100, width: 800, height: 600)
        XCTAssertFalse(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames))
    }

    func testWindowStickingOutSlightlyIsOffscreen() {
        // 20 pt past the right edge of the primary, where there is no display.
        let window = CGRect(x: 660, y: 100, width: 800, height: 600)
        XCTAssertTrue(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames))
    }

    func testWindowBehindTheBottomOfTheVisibleFrameIsOffscreen() {
        // Its bottom 50 pt are below the visible frame (where the Dock would be).
        let window = CGRect(x: 100, y: 350, width: 800, height: 600)
        XCTAssertTrue(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames))
    }

    func testRoundingWithinToleranceIsNotOffscreen() {
        // Half a point past the edge, as a fractional visible frame can leave it.
        let window = CGRect(x: 640.5, y: 100, width: 800, height: 600)
        XCTAssertFalse(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames))
    }

    func testWindowLeftWhereADisplayUsedToBeIsOffscreen() {
        let window = CGRect(x: 1600, y: 100, width: 800, height: 600)
        XCTAssertTrue(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames))
    }

    func testDuplicateVisibleFramesAreCountedOnce() {
        // Arrange: the same visible frame listed twice; 3/4 of the window is on it.
        let visible = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 0, y: 0, width: 1000, height: 800)]
        let window = CGRect(x: 400, y: 100, width: 800, height: 400)

        // Act
        let offscreen = OffscreenRescue.isOffscreen(window, visibleFrames: visible)

        // Assert
        XCTAssertTrue(offscreen)
    }

    func testEmptyWindowIsNeverOffscreen() {
        XCTAssertFalse(OffscreenRescue.isOffscreen(CGRect(x: 9000, y: 9000, width: 0, height: 0), visibleFrames: visibleFrames))
    }

    // MARK: - rescuedFrame

    func testSlightlyOutWindowMovesTheLeastAmountAndKeepsSize() {
        // Arrange
        let window = CGRect(x: 660, y: 100, width: 800, height: 600)

        // Act
        let rescued = OffscreenRescue.rescuedFrame(for: window, visibleFrames: visibleFrames)

        // Assert: pulled 20 pt left, nothing else changes.
        XCTAssertEqual(rescued, CGRect(x: 640, y: 100, width: 800, height: 600))
    }

    func testWindowGoesToTheDisplayHoldingMostOfIt() {
        // Arrange: mostly on the left display, sticking out above it.
        let window = CGRect(x: -1000, y: -300, width: 800, height: 600)

        // Act
        let rescued = OffscreenRescue.rescuedFrame(for: window, visibleFrames: visibleFrames)

        // Assert
        XCTAssertEqual(rescued, CGRect(x: -1000, y: -155, width: 800, height: 600))
    }

    func testWindowOnNoDisplayGoesToTheNearestOne() {
        // Arrange: far to the right, where an unplugged display used to be.
        let window = CGRect(x: 5000, y: 200, width: 400, height: 300)

        // Act
        let rescued = OffscreenRescue.rescuedFrame(for: window, visibleFrames: visibleFrames)

        // Assert: against the right edge of the primary.
        XCTAssertEqual(rescued, CGRect(x: 1040, y: 200, width: 400, height: 300))
    }

    func testWindowLargerThanTheDisplayIsShrunkToFit() {
        // Arrange
        let window = CGRect(x: 100, y: 100, width: 3000, height: 2000)

        // Act
        let rescued = OffscreenRescue.rescuedFrame(for: window, visibleFrames: visibleFrames)

        // Assert: it overlaps the primary most (the left display not at all).
        XCTAssertEqual(rescued, visibleFrames[0])
    }

    func testFractionalVisibleFrameLeavesTheWindowFullyInside() {
        // Arrange: a visible frame with fractional edges.
        let visible = [CGRect(x: 0.25, y: 24.5, width: 1440.5, height: 875.25)]
        let window = CGRect(x: 700, y: 100, width: 800, height: 600)

        // Act
        let rescued = OffscreenRescue.rescuedFrame(for: window, visibleFrames: visible)

        // Assert: whole points, and not a fraction past the right edge (1440.75).
        XCTAssertEqual(rescued, CGRect(x: 640, y: 100, width: 800, height: 600))
        XCTAssertLessThanOrEqual(rescued?.maxX ?? .infinity, visible[0].maxX)
    }

    func testWindowSpanningTwoDisplaysAndStickingOutIsPulledOntoOne() {
        // Arrange: across the boundary at x = 0, mostly on the primary, and
        // reaching 50 pt above the primary's visible frame.
        let window = CGRect(x: -100, y: -25, width: 400, height: 300)

        // Act
        let rescued = OffscreenRescue.rescuedFrame(for: window, visibleFrames: visibleFrames)

        // Assert
        XCTAssertEqual(rescued, CGRect(x: 0, y: 25, width: 400, height: 300))
    }

    func testRescuedFrameIsNoLongerOffscreen() throws {
        // Arrange
        let windows = [
            CGRect(x: 660, y: 100, width: 800, height: 600),
            CGRect(x: -1000, y: -300, width: 800, height: 600),
            CGRect(x: 5000, y: 200, width: 400, height: 300),
            CGRect(x: 100, y: 100, width: 3000, height: 2000)
        ]

        for window in windows {
            // Act
            let rescued = try XCTUnwrap(OffscreenRescue.rescuedFrame(for: window, visibleFrames: visibleFrames))

            // Assert
            XCTAssertFalse(OffscreenRescue.isOffscreen(rescued, visibleFrames: visibleFrames), "\(window)")
        }
    }

    func testVisibleFrameWithoutWholePointAreaGivesNil() {
        // Arrange: narrower than one whole point once rounded inwards.
        let visible = [CGRect(x: 0.25, y: 25, width: 0.5, height: 875)]

        // Act
        let rescued = OffscreenRescue.rescuedFrame(for: CGRect(x: 100, y: 100, width: 400, height: 300), visibleFrames: visible)

        // Assert
        XCTAssertNil(rescued)
    }

    func testNoDisplaysGivesNil() {
        XCTAssertNil(OffscreenRescue.rescuedFrame(for: CGRect(x: 0, y: 0, width: 100, height: 100), visibleFrames: []))
    }

    // MARK: - Separate Spaces

    func testWindowSpanningTwoDisplaysIsOffscreenWithSeparateSpaces() {
        let window = CGRect(x: -400, y: 100, width: 800, height: 600)
        XCTAssertTrue(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames, separateSpaces: true))
    }

    func testWindowOnOneDisplayIsNotOffscreenWithSeparateSpaces() {
        for frame in visibleFrames {
            XCTAssertFalse(OffscreenRescue.isOffscreen(frame, visibleFrames: visibleFrames, separateSpaces: true))
        }
    }

    // MARK: - rescues

    // Two displays next to each other, above the primary.
    private let sideBySide = [
        CGRect(x: 705, y: -1050, width: 1920, height: 1050),
        CGRect(x: 2625, y: -1050, width: 1920, height: 1050)
    ]

    private func window(_ pid: Int32, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 700) -> WindowStacking.Window {
        WindowStacking.Window(pid: pid, frame: CGRect(x: x, y: y, width: size, height: size))
    }

    private func entry(
        _ pid: Int32, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 700, layer: Int = 0, alpha: Double = 1
    ) -> WindowListEntry {
        WindowListEntry(pid: pid, layer: layer, bounds: CGRect(x: x, y: y, width: size, height: size), alpha: alpha)
    }

    private func rescues(
        _ windows: [WindowStacking.Window],
        _ entries: [WindowListEntry],
        separateSpaces: Bool = true
    ) -> [OffscreenRescue.Rescue] {
        OffscreenRescue.rescues(of: windows, in: entries, visibleFrames: sideBySide, separateSpaces: separateSpaces)
    }

    func testWindowDrawnNowhereIsRescuedToTheDisplayItsAppHasItOn() {
        // Arrange: as measured. The app has the window mostly on the right
        // display, the window server has it on the left one.
        let windows = [window(10, 2600, -969)]
        let entries = [entry(10, 1662, -949)]

        // Act
        let result = rescues(windows, entries)

        // Assert
        let target = CGRect(x: 2625, y: -969, width: 700, height: 700)
        XCTAssertEqual(result, [.init(index: 0, target: target, isDisplaced: true)])
    }

    func testDisplacedWindowWithAFineReportedFrameIsRescuedToThatFrame() {
        // Arrange
        let windows = [window(10, 3000, -900)]
        let entries = [entry(10, 1000, -900)]

        // Act
        let result = rescues(windows, entries)

        // Assert
        XCTAssertEqual(result, [.init(index: 0, target: windows[0].frame, isDisplaced: true)])
    }

    func testDisplacedWindowOutsideEveryDisplayIsRescuedWithoutSeparateSpacesToo() {
        // Arrange
        let windows = [window(10, 3000, -900)]
        let entries = [entry(10, 9000, -900)]

        // Act
        let result = rescues(windows, entries, separateSpaces: false)

        // Assert
        XCTAssertEqual(result, [.init(index: 0, target: windows[0].frame, isDisplaced: true)])
    }

    func testDisplacedWindowThatIsInSightIsLeftAlone() {
        // On the same display, or on another one when windows are drawn
        // across displays.
        XCTAssertEqual(rescues([window(10, 3000, -900)], [entry(10, 3100, -900)]), [])
        XCTAssertEqual(rescues([window(10, 3000, -900)], [entry(10, 1000, -900)], separateSpaces: false), [])
    }

    func testWindowMissingFromTheListIsJudgedByItsReportedFrameAlone() {
        // Arrange: nothing in the list, a window of another app, and a window
        // of the same app but another size.
        let fine = window(10, 3000, -900)
        let sticksOut = window(10, 4000, -900)

        for entries in [[], [entry(20, 1000, -900)], [entry(10, 1000, -900, size: 300)]] {
            // Act
            let result = rescues([fine, sticksOut], entries)

            // Assert
            let target = CGRect(x: 3845, y: -900, width: 700, height: 700)
            XCTAssertEqual(result, [.init(index: 1, target: target, isDisplaced: false)])
        }
    }

    func testWindowWhereItsAppSaysDoesNotLendItsEntryToAnother() {
        // Arrange: two windows of one app and size; only the first is in the
        // list, and it is where the app says.
        let windows = [window(10, 1000, -900), window(10, 3000, -900)]
        let entries = [entry(10, 1000, -900)]

        // Act
        let result = rescues(windows, entries)

        // Assert
        XCTAssertEqual(result, [])
    }

    func testOnlyTheDisplacedOneOfTwoWindowsIsRescued() {
        // Arrange: the displaced window's entry comes first in the list.
        let windows = [window(10, 1000, -900), window(10, 3000, -900)]
        let entries = [entry(10, 1500, -800), entry(10, 1000, -900)]

        // Act
        let result = rescues(windows, entries)

        // Assert
        XCTAssertEqual(result, [.init(index: 1, target: windows[1].frame, isDisplaced: true)])
    }

    func testInvisibleAndFloatingEntriesSayNothingAboutAWindow() {
        let windows = [window(10, 3000, -900)]
        XCTAssertEqual(rescues(windows, [entry(10, 1000, -900, alpha: 0)]), [])
        XCTAssertEqual(rescues(windows, [entry(10, 1000, -900, layer: 25)]), [])
    }

    func testMissingWindowIsFoundInAnyOrderOfTheListAndOfTheWindows() {
        // Arrange: A is in sight 40 pt from where its app says, B is outside
        // every display. The list does not tell which entry is whose.
        let a = window(10, 1000, -900)
        let b = window(10, 3000, -900)
        let inSight = entry(10, 1040, -900)
        let outside = entry(10, 9000, -900)

        for windows in [[a, b], [b, a]] {
            for entries in [[inSight, outside], [outside, inSight]] {
                // Act
                let result = rescues(windows, entries, separateSpaces: false)

                // Assert
                XCTAssertTrue(result.contains { $0.target == b.frame && $0.isDisplaced })
            }
        }
    }

    func testMissingWindowReportedOnTheSpotOfAnotherIsFoundInAnyOrder() {
        // Arrange: both reported at one spot, only one is there. Nothing tells
        // which, so both have to be moved.
        let windows = [window(10, 3000, -900), window(10, 3000, -900)]
        let there = entry(10, 3000, -900)
        let missing = entry(10, 1000, -900)

        for entries in [[there, missing], [missing, there]] {
            // Act
            let result = rescues(windows, entries)

            // Assert
            XCTAssertEqual(result.map(\.index), [0, 1])
            XCTAssertTrue(result.allSatisfy { $0.isDisplaced && $0.target == windows[0].frame })
        }
    }

    func testDisplacedWindowGoesBackToAReportedFrameWithinTheTolerance() {
        // Arrange: reported half a point past the left edge, which is fine.
        let windows = [window(10, 2624.5, -900)]

        // Act
        let result = rescues(windows, [entry(10, 1000, -900)])

        // Assert
        XCTAssertEqual(result, [.init(index: 0, target: windows[0].frame, isDisplaced: true)])
    }
}
