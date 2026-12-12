import XCTest
@testable import MidstileCore

final class DisplayMirroringTests: XCTestCase {
    private typealias Display = DisplayMirroring.Display

    func testMirrorsEveryDisplayButTheMainOne() {
        // Arrange
        let displays = [Display(id: 4), Display(id: 5), Display(id: 6)]
        // Act
        let change = DisplayMirroring.toggle(displays, main: 5)
        // Assert
        XCTAssertEqual(change, .mirror([4, 6]))
    }

    func testASingleDisplayHasNothingToMirror() {
        XCTAssertNil(DisplayMirroring.toggle([Display(id: 5)], main: 5))
    }

    func testTogglingWhileMirroringSeparatesEveryCopy() {
        // Arrange
        let displays = [Display(id: 4, mirrorSource: 5), Display(id: 5), Display(id: 6, mirrorSource: 5)]
        // Act
        let change = DisplayMirroring.toggle(displays, main: 5)
        // Assert
        XCTAssertEqual(change, .unmirror([4, 6]))
    }

    func testADisplayConnectedWhileMirroringDoesNotBlockTheWayBack() {
        // Arrange
        let displays = [Display(id: 4, mirrorSource: 5), Display(id: 5), Display(id: 6)]
        // Act
        let change = DisplayMirroring.toggle(displays, main: 5)
        // Assert
        XCTAssertEqual(change, .unmirror([4]))
    }
}
