import CoreGraphics
import XCTest
@testable import MidstileCore

final class NotificationHidingTests: XCTestCase {
    private let home = CGPoint.zero
    private var away: CGPoint { NotificationHiding.hiddenOrigin(for: home) }

    private func window(_ origin: CGPoint, _ notifications: Set<String>) -> NotificationHiding.Window {
        NotificationHiding.Window(origin: origin, notifications: notifications)
    }

    func testAHiddenWindowComesBackToWhereItWas() {
        // Arrange: also a display left of and above the primary one.
        for origin in [home, CGPoint(x: -5120, y: -1440), CGPoint(x: 3840, y: 200)] {
            // Act
            let hidden = NotificationHiding.hiddenOrigin(for: origin)

            // Assert
            XCTAssertFalse(NotificationHiding.isHidden(origin))
            XCTAssertTrue(NotificationHiding.isHidden(hidden))
            XCTAssertEqual(NotificationHiding.shownOrigin(for: hidden), origin)
        }
    }

    func testHidingAndShowingTwiceIsTheSameAsOnce() {
        XCTAssertEqual(NotificationHiding.hiddenOrigin(for: away), away)
        XCTAssertEqual(NotificationHiding.shownOrigin(for: home), home)
    }

    func testStaysHiddenWhileOnlyKnownNotificationsAreLeft() {
        // Act / Assert: all of them, one gone, and the window about to close.
        for left in [["a", "b"], ["b"], []] as [Set<String>] {
            XCTAssertEqual(NotificationHiding.step(known: ["a", "b"], windows: [window(away, left)]), .keepHidden)
        }
    }

    func testANewNotificationBringsThemBack() {
        XCTAssertEqual(NotificationHiding.step(known: ["a"], windows: [window(away, ["a", "b"])]), .showAgain)
        // The known one went away in the same moment.
        XCTAssertEqual(NotificationHiding.step(known: ["a"], windows: [window(away, ["b"])]), .showAgain)
    }

    func testIsOverWhenMacOSClosedTheWindowOrMovedItBack() {
        XCTAssertEqual(NotificationHiding.step(known: ["a"], windows: []), .finished)
        // Opening Notification Center puts the window back in place.
        XCTAssertEqual(NotificationHiding.step(known: ["a"], windows: [window(home, ["a", "b"])]), .finished)
    }
}
