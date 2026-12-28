import CoreGraphics
import XCTest
@testable import MidstileCore

final class NotificationStripTests: XCTestCase {
    func testTheStripIsLeftFreeOnTheRightOverTheWholeHeight() {
        // Arrange: a display to the left of the primary one
        let visible = CGRect(x: -1920, y: 25, width: 1920, height: 1000)

        // Act
        let area = NotificationStrip.areaBeside(in: visible)

        // Assert
        XCTAssertEqual(area, CGRect(x: -1920, y: 25, width: 1550, height: 1000))
    }

    func testHalfOfANarrowDisplayIsLeftForTheWindows() {
        // Arrange
        let visible = CGRect(x: 0, y: 0, width: 600, height: 800)

        // Act
        let area = NotificationStrip.areaBeside(in: visible)

        // Assert
        XCTAssertEqual(area, CGRect(x: 0, y: 0, width: 300, height: 800))
    }

    func testOnlyMaximizeAndTileOfferToKeepTheStripFree() {
        // Arrange
        let actions = WindowAction.allCases

        // Act
        let offering = actions.filter { NotificationAvoidingAction(.action($0)) != nil }

        // Assert
        XCTAssertEqual(offering, [.maximize, .tileWindows])
        XCTAssertEqual(NotificationAvoidingAction(.action(.maximize)), .maximize)
        XCTAssertEqual(NotificationAvoidingAction(.action(.tileWindows)), .tileWindows)
        // Auto Tile has its own menu with this choice.
        XCTAssertNil(NotificationAvoidingAction(.toggleAutoTile))
    }
}
