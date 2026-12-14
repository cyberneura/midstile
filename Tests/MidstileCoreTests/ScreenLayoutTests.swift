import CoreGraphics
import XCTest
@testable import MidstileCore

final class ScreenLayoutTests: XCTestCase {
    // AX coordinates. Primary 1440x900 at the origin, an external display to
    // its left, and one above it.
    private let primary = Screen(
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 875)
    )
    private let left = Screen(
        frame: CGRect(x: -1920, y: -180, width: 1920, height: 1080),
        visibleFrame: CGRect(x: -1920, y: -155, width: 1920, height: 1055)
    )
    private let above = Screen(
        frame: CGRect(x: 0, y: -1440, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 0, y: -1415, width: 2560, height: 1415)
    )

    func testScreenIndexPicksTheDisplayWithMostOfTheWindow() {
        let screens = [primary, left]
        // 100pt on the left display, 300pt on the primary.
        let window = CGRect(x: -100, y: 100, width: 400, height: 300)
        XCTAssertEqual(ScreenLayout.screenIndex(for: window, in: screens), 0)
        let mostlyLeft = CGRect(x: -300, y: 100, width: 400, height: 300)
        XCTAssertEqual(ScreenLayout.screenIndex(for: mostlyLeft, in: screens), 1)
    }

    func testScreenIndexFallsBackToNearestDisplayForOffscreenWindow() {
        let screens = [primary, left]
        let farLeft = CGRect(x: -5000, y: 0, width: 300, height: 300)
        XCTAssertEqual(ScreenLayout.screenIndex(for: farLeft, in: screens), 1)
        XCTAssertNil(ScreenLayout.screenIndex(for: farLeft, in: []))
    }

    func testOrderIsLeftToRightThenTopToBottom() {
        // primary (x 0, y 0), left (x -1920), above (x 0, y -1440)
        let screens = [primary, left, above]
        XCTAssertEqual(ScreenLayout.ordered(screens), [1, 2, 0])
    }

    func testNeighborWrapsAround() {
        let screens = [primary, left, above]
        XCTAssertEqual(ScreenLayout.neighbor(of: 1, in: screens, direction: .next), 2)
        XCTAssertEqual(ScreenLayout.neighbor(of: 2, in: screens, direction: .next), 0)
        XCTAssertEqual(ScreenLayout.neighbor(of: 0, in: screens, direction: .next), 1)
        XCTAssertEqual(ScreenLayout.neighbor(of: 1, in: screens, direction: .previous), 0)
        XCTAssertEqual(ScreenLayout.neighbor(of: 0, in: screens, direction: .previous), 2)
    }

    func testNeighborIsNilWithASingleDisplay() {
        XCTAssertNil(ScreenLayout.neighbor(of: 0, in: [primary], direction: .next))
        XCTAssertNil(ScreenLayout.neighbor(of: 5, in: [primary, left], direction: .next))
    }

    func testMoveKeepsRelativePositionAndSize() {
        // The left half of the primary becomes the left half of the left display.
        let window = Placement.leftHalf.frame(in: primary.visibleFrame)
        let moved = ScreenLayout.moveRect(window, from: primary.visibleFrame, to: left.visibleFrame)
        XCTAssertEqual(moved, Placement.leftHalf.frame(in: left.visibleFrame))
    }

    func testMoveScalesAPlainWindow() {
        let source = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let target = CGRect(x: -2000, y: -500, width: 2000, height: 500)
        let window = CGRect(x: 100, y: 200, width: 400, height: 400)
        let moved = ScreenLayout.moveRect(window, from: source, to: target)
        XCTAssertEqual(moved, CGRect(x: -1800, y: -400, width: 800, height: 200))
    }

    func testMovedWindowStaysOnTheTarget() {
        // Hanging off the right edge of the source.
        let window = CGRect(x: 1300, y: 600, width: 400, height: 400)
        let moved = ScreenLayout.moveRect(window, from: primary.visibleFrame, to: above.visibleFrame)
        XCTAssertTrue(above.visibleFrame.contains(moved), "\(moved)")
    }

    func testClampShrinksAndShifts() {
        let area = CGRect(x: 0, y: 25, width: 1440, height: 875)
        XCTAssertEqual(
            ScreenLayout.clamp(CGRect(x: -50, y: 0, width: 2000, height: 100), into: area),
            CGRect(x: 0, y: 25, width: 1440, height: 100)
        )
        XCTAssertEqual(
            ScreenLayout.clamp(CGRect(x: 1400, y: 880, width: 200, height: 100), into: area),
            CGRect(x: 1240, y: 800, width: 200, height: 100)
        )
    }

    func testPanelOpensCentredOnThePointer() {
        // Arrange
        let size = CGSize(width: 600, height: 400)

        // Act
        let frame = ScreenLayout.panelFrame(ofSize: size, centeredOn: CGPoint(x: 700, y: 450), in: [primary, left])

        // Assert
        XCTAssertEqual(frame, CGRect(x: 400, y: 250, width: 600, height: 400))
    }

    func testPanelStaysInsideTheVisibleFrameOfThePointersDisplay() {
        // Arrange
        let size = CGSize(width: 600, height: 400)
        let screens = [primary, left, above]

        // Act: near the menu bar of the primary, at the left display's
        // bottom-left corner, and at the right edge of the display above.
        let underMenuBar = ScreenLayout.panelFrame(ofSize: size, centeredOn: CGPoint(x: 1430, y: 5), in: screens)
        let corner = ScreenLayout.panelFrame(ofSize: size, centeredOn: CGPoint(x: -1915, y: 895), in: screens)
        let aboveEdge = ScreenLayout.panelFrame(ofSize: size, centeredOn: CGPoint(x: 2550, y: -700), in: screens)

        // Assert
        XCTAssertEqual(underMenuBar, CGRect(x: 840, y: 25, width: 600, height: 400))
        XCTAssertEqual(corner, CGRect(x: -1920, y: 500, width: 600, height: 400))
        XCTAssertEqual(aboveEdge, CGRect(x: 1960, y: -900, width: 600, height: 400))
    }

    func testPanelLargerThanTheVisibleFrameKeepsItsSize() {
        // Arrange
        let small = Screen(
            frame: CGRect(x: 0, y: 0, width: 500, height: 300),
            visibleFrame: CGRect(x: 0, y: 25, width: 500, height: 275)
        )

        // Act
        let frame = ScreenLayout.panelFrame(ofSize: CGSize(width: 600, height: 400), centeredOn: CGPoint(x: 250, y: 150), in: [small])

        // Assert
        XCTAssertEqual(frame, CGRect(x: 0, y: 25, width: 600, height: 400))
    }

    func testPanelHasNoFrameWithoutDisplays() {
        XCTAssertNil(ScreenLayout.panelFrame(ofSize: CGSize(width: 600, height: 400), centeredOn: .zero, in: []))
    }
}
