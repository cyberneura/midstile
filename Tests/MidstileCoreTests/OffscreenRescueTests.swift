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
}
