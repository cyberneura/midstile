import CoreGraphics
import XCTest
@testable import MidstileCore

final class PanelNavigationTests: XCTestCase {
    private typealias Position = PanelNavigation.Position

    // The panel's shape, with the sizes the app uses: buttons of 88 x 76 with
    // a gap of 6, the right column 20 further on, and a display map of
    // 370 x 112 whose buttons come from DisplayMap.
    //
    //   row 0:  Left  Right  Max  Full      SplitL  SplitR
    //   row 1:  Tile  Arrange  Rescue       Prevent  For a Time
    //   row 2:  [ the displays ]            Numbers  Mirror
    private func button(column: Int, row: Int) -> CGRect {
        let x = CGFloat(column) * 94 + (column >= 4 ? 14 : 0)
        return CGRect(x: x, y: CGFloat(row) * 108, width: 88, height: 76)
    }

    private func rows(displays: [CGRect], screenSaverButtons: Int = 2) -> [[CGRect]] {
        let map = DisplayMap(frames: displays, size: CGSize(width: 370, height: 112), gap: 4)
        let mapButtons = map.displays.map { $0.offsetBy(dx: 0, dy: 216) }
        return [
            [0, 1, 2, 3, 4, 5].map { button(column: $0, row: 0) },
            [0, 1, 2].map { button(column: $0, row: 1) }
                + (0..<screenSaverButtons).map { button(column: 4 + $0, row: 1) },
            mapButtons + [4, 5].map { button(column: $0, row: 2) }
        ]
    }

    private let laptop = CGRect(x: 0, y: 0, width: 1470, height: 956)
    private var twoSideBySide: [CGRect] {
        [CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 1920, y: 0, width: 1920, height: 1080)]
    }
    // In display-number order: four in a row, with the laptop (number 3)
    // hanging below the second and the fourth.
    private var five: [CGRect] {
        [
            CGRect(x: -3135, y: -1080, width: 1920, height: 1080),
            CGRect(x: -1215, y: -1080, width: 1920, height: 1080),
            CGRect(x: 0, y: 0, width: 1470, height: 956),
            CGRect(x: 705, y: -1080, width: 1920, height: 1080),
            CGRect(x: 2625, y: -1080, width: 1920, height: 1080)
        ]
    }

    private func move(_ row: Int, _ index: Int, _ direction: PanelNavigation.Direction, in rows: [[CGRect]]) -> Position? {
        PanelNavigation.target(from: Position(row: row, index: index), direction: direction, in: rows)
    }

    func testLeftAndRightStayInTheRowAndStopAtItsEnds() {
        // Arrange
        let rows = rows(displays: [laptop])

        // Act / Assert: across the column gap, and no further than the ends.
        XCTAssertEqual(move(0, 3, .right, in: rows), Position(row: 0, index: 4))
        XCTAssertEqual(move(0, 4, .left, in: rows), Position(row: 0, index: 3))
        XCTAssertEqual(move(1, 3, .left, in: rows), Position(row: 1, index: 2))
        XCTAssertEqual(move(0, 0, .left, in: rows), Position(row: 0, index: 0))
        XCTAssertEqual(move(0, 5, .right, in: rows), Position(row: 0, index: 5))
    }

    func testASingleDisplayLeadsToNumbersAndNotToTheRowAbove() {
        // Arrange: the one display fills the map's height, close to row 1.
        let rows = rows(displays: [laptop])

        // Act / Assert
        XCTAssertEqual(move(2, 0, .right, in: rows), Position(row: 2, index: 1))
        XCTAssertEqual(move(2, 0, .left, in: rows), Position(row: 2, index: 0))
        XCTAssertEqual(move(2, 2, .right, in: rows), Position(row: 2, index: 2))
    }

    func testRightOfTheLastButtonOfARowIsNotAnotherRow() {
        // Arrange: only Allow in the screen saver section.
        let rows = rows(displays: twoSideBySide, screenSaverButtons: 1)

        // Act / Assert: Rescue -> Allow, and Allow is the end.
        XCTAssertEqual(move(1, 2, .right, in: rows), Position(row: 1, index: 3))
        XCTAssertEqual(move(1, 3, .right, in: rows), Position(row: 1, index: 3))
    }

    func testUpAndDownGoToTheNearestButtonOfTheNextRow() {
        // Arrange
        let rows = rows(displays: twoSideBySide)

        // Act / Assert
        XCTAssertEqual(move(0, 1, .down, in: rows), Position(row: 1, index: 1))
        XCTAssertEqual(move(1, 1, .up, in: rows), Position(row: 0, index: 1))
        // Nothing is under Full Screen: Rescue is nearer than Prevent.
        XCTAssertEqual(move(0, 3, .down, in: rows), Position(row: 1, index: 2))
        XCTAssertEqual(move(0, 5, .down, in: rows), Position(row: 1, index: 4))
        XCTAssertEqual(move(1, 4, .down, in: rows), Position(row: 2, index: 3))
        // From Tile to the left display, from Rescue to the right one.
        XCTAssertEqual(move(1, 0, .down, in: rows), Position(row: 2, index: 0))
        XCTAssertEqual(move(1, 2, .down, in: rows), Position(row: 2, index: 1))
        XCTAssertEqual(move(2, 1, .up, in: rows), Position(row: 1, index: 2))
        XCTAssertEqual(move(0, 0, .up, in: rows), Position(row: 0, index: 0))
        XCTAssertEqual(move(2, 3, .down, in: rows), Position(row: 2, index: 3))
    }

    func testOnTheMapUpAndDownFollowTheDisplays() {
        // Arrange
        let rows = rows(displays: five)

        // Act / Assert: the laptop (index 2) is below the second display.
        XCTAssertEqual(move(2, 1, .down, in: rows), Position(row: 2, index: 2))
        XCTAssertEqual(move(2, 2, .up, in: rows), Position(row: 2, index: 1))
        // Nothing is below the first display or the laptop.
        XCTAssertEqual(move(2, 0, .down, in: rows), Position(row: 2, index: 0))
        XCTAssertEqual(move(2, 2, .down, in: rows), Position(row: 2, index: 2))
        // Up from a display of the top row leaves the map.
        XCTAssertEqual(move(2, 0, .up, in: rows), Position(row: 1, index: 0))
        // Numbers is beside the map, not under a display.
        XCTAssertEqual(move(2, 5, .down, in: rows), Position(row: 2, index: 5))
    }

    func testEveryButtonCanBeReachedWithTheArrowKeys() {
        // Arrange: among others, a small display below one of two that sit
        // corner to corner, where the nearest button is not the next one.
        let layouts: [[CGRect]] = [
            [laptop],
            twoSideBySide,
            five,
            [CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 0, y: 1080, width: 1920, height: 1080)],
            [
                CGRect(x: -1920, y: -640, width: 1920, height: 1080),
                CGRect(x: -1472, y: 440, width: 1024, height: 768),
                CGRect(x: 0, y: 0, width: 1920, height: 1080)
            ]
        ]
        let directions: [PanelNavigation.Direction] = [.left, .right, .up, .down]

        for layout in layouts {
            let rows = rows(displays: layout)

            // Act: everything the keys lead to from the first button.
            var reached: [Position] = []
            var pending = [PanelNavigation.target(from: nil, direction: .right, in: rows)].compactMap { $0 }
            while let position = pending.popLast() {
                guard !reached.contains(position) else { continue }
                reached.append(position)
                pending += directions.compactMap { PanelNavigation.target(from: position, direction: $0, in: rows) }
            }

            // Assert
            XCTAssertEqual(reached.count, rows.reduce(0) { $0 + $1.count }, "\(layout)")
        }
    }

    func testStartsAtTheFirstButtonAndSkipsEmptyRows() {
        // Arrange: a row with no button that can be pressed.
        let rows = [[CGRect](), [button(column: 0, row: 1)], [], [button(column: 1, row: 3)]]

        // Act / Assert
        XCTAssertEqual(PanelNavigation.target(from: nil, direction: .down, in: rows), Position(row: 1, index: 0))
        XCTAssertEqual(PanelNavigation.target(from: Position(row: 9, index: 0), direction: .left, in: rows), Position(row: 1, index: 0))
        XCTAssertEqual(move(1, 0, .down, in: rows), Position(row: 3, index: 0))
        XCTAssertEqual(move(3, 0, .up, in: rows), Position(row: 1, index: 0))
        XCTAssertEqual(move(1, 0, .up, in: rows), Position(row: 1, index: 0))
        XCTAssertNil(PanelNavigation.target(from: nil, direction: .down, in: []))
        XCTAssertNil(PanelNavigation.target(from: nil, direction: .down, in: [[], []]))
    }
}
