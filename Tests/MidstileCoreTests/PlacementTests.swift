import CoreGraphics
import XCTest
@testable import MidstileCore

final class PlacementTests: XCTestCase {
    func testHalvesSplitTheVisibleFrame() {
        let visible = CGRect(x: 0, y: 25, width: 1440, height: 875)
        XCTAssertEqual(Placement.leftHalf.frame(in: visible), CGRect(x: 0, y: 25, width: 720, height: 875))
        XCTAssertEqual(Placement.rightHalf.frame(in: visible), CGRect(x: 720, y: 25, width: 720, height: 875))
        XCTAssertEqual(Placement.maximize.frame(in: visible), visible)
    }

    func testOddWidthHalvesMeetWithoutGapOrOverlap() {
        let visible = CGRect(x: -1921, y: -155, width: 1921, height: 985)
        let left = Placement.leftHalf.frame(in: visible)
        let right = Placement.rightHalf.frame(in: visible)
        XCTAssertEqual(left.maxX, right.minX)
        XCTAssertEqual(left.minX, visible.minX)
        XCTAssertEqual(right.maxX, visible.maxX)
        XCTAssertEqual(left.width, 960)
        XCTAssertEqual(right.width, 961)
    }

    func testHalvesOnDisplayAbovePrimaryUseItsNegativeY() {
        let screen = CoordinateConverter.screen(
            cocoaFrame: CGRect(x: 0, y: 900, width: 2560, height: 1440),
            cocoaVisibleFrame: CGRect(x: 0, y: 900, width: 2560, height: 1415),
            primaryScreenHeight: 900
        )
        let right = Placement.rightHalf.frame(in: screen.visibleFrame)
        XCTAssertEqual(right, CGRect(x: 1280, y: -1415, width: 1280, height: 1415))
    }
}
