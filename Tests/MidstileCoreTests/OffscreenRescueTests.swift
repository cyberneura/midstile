import CoreGraphics
import XCTest
@testable import MidstileCore

final class OffscreenRescueTests: XCTestCase {
    private let visibleFrames = [
        CGRect(x: 0, y: 25, width: 1440, height: 875),
        CGRect(x: -1920, y: -155, width: 1920, height: 1055)
    ]

    func testWindowOnADisplayIsNotOffscreen() {
        XCTAssertFalse(OffscreenRescue.isOffscreen(CGRect(x: 100, y: 100, width: 800, height: 600), visibleFrames: visibleFrames))
    }

    func testWindowSpanningTwoDisplaysIsNotOffscreen() {
        let window = CGRect(x: -400, y: 100, width: 800, height: 600)
        XCTAssertEqual(OffscreenRescue.visibleFraction(of: window, visibleFrames: visibleFrames), 1, accuracy: 0.0001)
        XCTAssertFalse(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames))
    }

    func testWindowLeftWhereADisplayUsedToBeIsOffscreen() {
        // A display to the right was unplugged.
        let window = CGRect(x: 1600, y: 100, width: 800, height: 600)
        XCTAssertTrue(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames))
    }

    func testMostlyOffscreenIsOffscreen() {
        // Only 100 of its 800pt width is on the primary.
        let window = CGRect(x: 1340, y: 100, width: 800, height: 600)
        XCTAssertEqual(OffscreenRescue.visibleFraction(of: window, visibleFrames: visibleFrames), 0.125, accuracy: 0.0001)
        XCTAssertTrue(OffscreenRescue.isOffscreen(window, visibleFrames: visibleFrames))
    }

    func testWindowHiddenBehindMenuBarAreaCountsOnlyVisiblePart() {
        // Above the primary's visible frame, under the menu bar and beyond.
        let window = CGRect(x: 100, y: -500, width: 400, height: 500)
        XCTAssertTrue(OffscreenRescue.isOffscreen(window, visibleFrames: [visibleFrames[0]]))
    }

    func testEmptyWindowIsNeverOffscreen() {
        XCTAssertFalse(OffscreenRescue.isOffscreen(CGRect(x: 9000, y: 9000, width: 0, height: 0), visibleFrames: visibleFrames))
    }

    func testRescuedFrameIsCenteredAndKeepsSize() {
        let rescued = OffscreenRescue.rescuedFrame(for: CGRect(x: 5000, y: 5000, width: 400, height: 300), into: visibleFrames[0])
        XCTAssertEqual(rescued, CGRect(x: 520, y: 313, width: 400, height: 300))
    }

    func testRescuedFrameShrinksToFit() {
        let rescued = OffscreenRescue.rescuedFrame(for: CGRect(x: 5000, y: 5000, width: 3000, height: 2000), into: visibleFrames[0])
        XCTAssertEqual(rescued, visibleFrames[0])
    }
}
