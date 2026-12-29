import CoreGraphics
import XCTest
@testable import MidstileCore

final class AutoTilerTests: XCTestCase {
    private let left = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let right = CGRect(x: 1000, y: 0, width: 1000, height: 800)

    /// Windows that go where they are told, except for a smallest size.
    private struct Desk {
        var tiler = AutoTiler()
        var displays: [AutoTiler.Display]
        var windows: [AutoTiler.Window] = []
        var smallestWidth: [Int: CGFloat] = [:]
        var now = 0.0

        subscript(id: Int) -> CGRect {
            get { windows.first { $0.id == id }!.frame }
            set { windows[windows.firstIndex { $0.id == id }!].frame = newValue }
        }

        mutating func open(_ id: Int, _ x: CGFloat, _ y: CGFloat, pid: Int32 = 1) {
            windows.append(.init(id: id, pid: pid, frame: CGRect(x: x, y: y, width: 300, height: 200)))
        }

        /// Plans once and moves the windows; returns the moved ones.
        @discardableResult
        mutating func tile() -> Set<Int> {
            now += 10
            let placements = tiler.plan(windows: windows, displays: displays, now: now)
            for placement in placements {
                var frame = placement.frame
                frame.size.width = max(frame.width, smallestWidth[placement.id] ?? 0)
                if let origin = AutoTiler.origin(for: placement, before: self[placement.id], reached: frame) { frame.origin = origin }
                self[placement.id] = frame
                tiler.didPlace(placement.id, reached: frame)
            }
            return Set(placements.map(\.id))
        }

        /// Drags by the title bar: the pointer holds the top left corner.
        mutating func drag(_ id: Int, to point: CGPoint) {
            let previous = self[id]
            self[id].origin = CGPoint(x: point.x - 5, y: point.y - 5)
            tiler.drop(windows.first { $0.id == id }!, previous: previous, at: point, displays: displays)
        }
    }

    private func desk(right isRightOn: Bool = false) -> Desk {
        Desk(displays: [
            .init(key: "L", frame: left, area: left),
            .init(key: "R", frame: right, area: isRightOn ? right : nil)
        ])
    }

    private func deskOfFour() -> Desk {
        var desk = desk()
        desk.open(1, 0, 0)
        desk.open(2, 600, 0)
        desk.open(3, 0, 500)
        desk.open(4, 600, 500)
        desk.tile()
        return desk
    }

    private func cells(_ count: Int, in area: CGRect) -> [CGRect] {
        GridTiling.frames(count: count, in: area)
    }

    func testAWindowTakenOutIsNotCountedAndComesBackLast() {
        // What leaving an app alone, and no longer doing so, comes to.
        // Arrange
        var desk = deskOfFour()
        let taken = desk.windows.remove(at: 0)

        // Act / Assert: the others fill its space
        desk.tile()
        XCTAssertEqual([2, 3, 4].map { desk[$0] }, cells(3, in: left))

        desk.windows.insert(taken, at: 0)
        desk.tile()
        XCTAssertEqual([2, 3, 4, 1].map { desk[$0] }, cells(4, in: left))
    }

    func testOnlyWindowsOnATiledDisplayAreMoved() {
        // Arrange
        var desk = desk()
        desk.open(1, 600, 10)
        desk.open(2, 100, 20)
        desk.open(3, 1200, 50)

        // Act
        let moved = desk.tile()

        // Assert
        XCTAssertEqual(moved, [1, 2])
        XCTAssertEqual(desk[1], cells(2, in: left)[0])
        XCTAssertEqual(desk[2], cells(2, in: left)[1])
    }

    func testNothingMovesWhenEverythingIsInPlace() {
        // Arrange
        var desk = deskOfFour()

        // Act / Assert
        XCTAssertEqual(desk.tile(), [])
    }

    func testANewWindowGoesLastWhereverItOpens() {
        // Arrange
        var desk = desk()
        desk.open(1, 0, 0)
        desk.open(2, 600, 0)
        desk.tile()

        // Act
        desk.open(3, 0, 0)
        desk.tile()

        // Assert
        XCTAssertEqual([1, 2, 3].map { desk[$0] }, cells(3, in: left))
    }

    func testTheOthersFillTheSpaceOfAClosedWindow() {
        // Arrange
        var desk = deskOfFour()

        // Act
        desk.windows.removeAll { $0.id == 1 }
        desk.tile()

        // Assert
        XCTAssertEqual([2, 3, 4].map { desk[$0] }, cells(3, in: left))
    }

    func testADraggedWindowChangesPlacesWithTheOneItIsDroppedOn() {
        // Arrange
        var desk = deskOfFour()

        // Act
        desk.drag(1, to: CGPoint(x: 700, y: 600))
        let moved = desk.tile()

        // Assert
        XCTAssertEqual(moved, [1, 4])
        XCTAssertEqual([4, 2, 3, 1].map { desk[$0] }, cells(4, in: left))
    }

    func testAWindowDroppedOnItsOwnTileGoesBack() {
        // Arrange
        var desk = deskOfFour()

        // Act
        desk.drag(1, to: CGPoint(x: 100, y: 100))
        let moved = desk.tile()

        // Assert
        XCTAssertEqual(moved, [1])
        XCTAssertEqual([1, 2, 3, 4].map { desk[$0] }, cells(4, in: left))
    }

    func testAResizedWindowGoesBackWithoutChangingPlaces() {
        // Arrange
        var desk = deskOfFour()

        // Act: the bottom right corner of 1 is pulled into the tile of 4.
        desk[1].size = CGSize(width: 700, height: 600)
        desk.tiler.drop(desk.windows[0], previous: nil, at: CGPoint(x: 700, y: 600), displays: desk.displays)
        desk.tile()

        // Assert
        XCTAssertEqual([1, 2, 3, 4].map { desk[$0] }, cells(4, in: left))
    }

    func testAWindowThatDidNotMoveDoesNotChangePlaces() {
        // Arrange
        var desk = deskOfFour()
        desk.smallestWidth[1] = 800
        desk[1].origin.x = 3
        desk.tile()

        // Act: 1 reaches over the tile of 2, and the pointer is there.
        desk.tiler.drop(desk.windows[0], previous: nil, at: CGPoint(x: 600, y: 100), displays: desk.displays)

        // Assert
        XCTAssertEqual(desk.tile(), [])
    }

    func testAWindowDraggedToAnotherTiledDisplayIsPutInAtThatTile() {
        // Arrange
        var desk = desk(right: true)
        desk.open(1, 0, 0)
        desk.open(2, 600, 0)
        desk.open(3, 1000, 0)
        desk.open(4, 1600, 0)
        desk.tile()

        // Act: most of 1 is still on the left display when it is let go.
        desk[1].origin = CGPoint(x: 700, y: 0)
        desk.tiler.drop(desk.windows[0], previous: nil, at: CGPoint(x: 1010, y: 10), displays: desk.displays)
        desk.tile()

        // Assert
        XCTAssertEqual(desk[2], left)
        XCTAssertEqual([1, 3, 4].map { desk[$0] }, cells(3, in: right))
    }

    func testAWindowMovedToAnotherDisplayLeavesItsTile() {
        // Arrange
        var desk = deskOfFour()

        // Act
        desk[1] = CGRect(x: 1200, y: 100, width: 300, height: 200)
        desk.tile()

        // Assert
        XCTAssertEqual(desk[1], CGRect(x: 1200, y: 100, width: 300, height: 200))
        XCTAssertEqual([2, 3, 4].map { desk[$0] }, cells(3, in: left))
    }

    func testAWindowWiderThanItsTileStaysInsideAndIsNotMovedAgain() {
        // Arrange
        var desk = desk(right: true)
        desk.open(1, 0, 0)
        desk.open(2, 600, 0)
        desk.smallestWidth[2] = 900

        // Act
        desk.tile()

        // Assert
        XCTAssertEqual(desk[2], CGRect(x: 100, y: 0, width: 900, height: 800))
        XCTAssertEqual(desk.tile(), [])
    }

    func testAWindowHangingOverToTheNextDisplayStaysOnItsOwn() {
        // Arrange: an app that ignores the correction.
        var desk = desk(right: true)
        desk.open(1, 0, 0)
        desk.open(2, 600, 0)
        desk.tile()
        desk[2] = CGRect(x: 500, y: 0, width: 1400, height: 800)

        // Act
        let placements = desk.tiler.plan(windows: desk.windows, displays: desk.displays, now: 100)

        // Assert
        XCTAssertEqual(placements.map(\.id), [2])
        XCTAssertEqual(placements.first?.area, left)
    }

    func testAWindowThatAnswersLateIsNotCorrected() {
        let placement = AutoTiler.Placement(id: 1, frame: CGRect(x: 0, y: 0, width: 500, height: 800), area: left)
        let old = CGRect(x: 700, y: 300, width: 600, height: 400)
        XCTAssertNil(AutoTiler.origin(for: placement, before: old, reached: old))
    }

    func testAnAppThatKeepsMovingItsWindowIsLeftAloneHoweverSlowlyItDoesSo() {
        for interval in [0.01, 0.8, 1, 5] {
            // Arrange
            var tiler = AutoTiler()
            let display = AutoTiler.Display(key: "L", frame: left, area: left)
            var placed = 0

            // Act: it moves to a new place after every placement.
            for step in 0..<50 {
                let frame = CGRect(x: 10 + CGFloat(step % 7) * 20, y: 10, width: 300, height: 200)
                let window = AutoTiler.Window(id: 1, pid: 1, frame: frame)
                let placements = tiler.plan(windows: [window], displays: [display], now: Double(step) * interval)
                placed += placements.count
                if !placements.isEmpty { tiler.didPlace(1, reached: left) }
            }

            // Assert
            XCTAssertEqual(placed, AutoTiler.maximumAttempts, "every \(interval) s")
        }
    }

    func testAPlacementTheAppRefusedIsTriedAgain() {
        // Arrange
        var tiler = AutoTiler()
        let display = AutoTiler.Display(key: "L", frame: left, area: left)
        let window = AutoTiler.Window(id: 1, pid: 1, frame: CGRect(x: 10, y: 10, width: 300, height: 200))
        XCTAssertEqual(tiler.plan(windows: [window], displays: [display], now: 0).count, 1)

        // Act
        tiler.didPlace(1, reached: nil)

        // Assert
        XCTAssertEqual(tiler.plan(windows: [window], displays: [display], now: 1).count, 1)
    }

    func testAWindowWithAnOldFrameKeepsItsTileButIsNotMoved() {
        // Arrange: 1 went to the other display, but its app does not answer.
        var desk = deskOfFour()
        desk.windows[0].isCurrent = false

        // Act
        desk.windows.removeAll { $0.id == 4 }
        let moved = desk.tile()

        // Assert
        XCTAssertFalse(moved.contains(1))
        XCTAssertEqual([2, 3].map { desk[$0] }, Array(cells(3, in: left)[1...]))
    }

    func testResizingAWindowOfAnotherDisplayUpToTheBorderDoesNotTakeIt() {
        // Arrange
        var desk = deskOfFour()
        let before = CGRect(x: 1100, y: 100, width: 600, height: 500)
        desk.windows.append(.init(id: 5, pid: 1, frame: before))
        desk.tile()

        // Act: its left edge is pulled a little over the border.
        desk[5] = CGRect(x: 995, y: 100, width: 705, height: 500)
        desk.tiler.drop(desk.windows[4], previous: before, at: CGPoint(x: 995, y: 300), displays: desk.displays)

        // Assert
        XCTAssertEqual(desk.tile(), [])
    }

    func testAWindowIsWhereItsFrameIsAfterTheDisplaysChangedPlaces() {
        // Arrange
        var desk = deskOfFour()

        // Act: the frames of the windows are on the display that is off now.
        desk.displays[0].frame = right
        desk.displays[0].area = right
        desk.displays[1].frame = left

        // Assert
        XCTAssertEqual(desk.tile(), [])
    }

    func testAWindowItsAppPutElsewhereIsStillBroughtInside() {
        let placement = AutoTiler.Placement(id: 1, frame: CGRect(x: 500, y: 0, width: 500, height: 800), area: left)
        let origin = AutoTiler.origin(
            for: placement,
            before: CGRect(x: 0, y: 0, width: 950, height: 800),
            reached: CGRect(x: 450, y: 0, width: 900, height: 800)
        )
        XCTAssertEqual(origin, CGPoint(x: 100, y: 0))
    }

    func testAWindowThatWasAtItsTileAndDoesNotShrinkIsBroughtInside() {
        // Arrange
        var desk = desk(right: true)
        desk.open(1, 0, 0)
        desk.windows.append(.init(id: 2, pid: 1, frame: CGRect(x: 100, y: 10, width: 900, height: 700)))
        desk.smallestWidth[2] = 900
        desk.tile()

        // Act: something puts it back at the corner of its tile.
        desk[2] = CGRect(x: 500, y: 0, width: 900, height: 800)
        desk.tile()

        // Assert
        XCTAssertEqual(desk[2], CGRect(x: 100, y: 0, width: 900, height: 800))
    }

    func testComingBackToASpaceKeepsAWindowTallerThanItsTileInPlace() {
        // Arrange: 4 starts above 3, although it is after it.
        var desk = desk()
        let (first, second, third) = (cells(4, in: left)[0], cells(4, in: left)[1], cells(4, in: left)[2])
        desk.windows = [
            .init(id: 4, pid: 1, frame: CGRect(x: 500, y: 100, width: 500, height: 700)),
            .init(id: 3, pid: 1, frame: third),
            .init(id: 2, pid: 1, frame: second),
            .init(id: 1, pid: 1, frame: first)
        ]
        desk.tiler.spaceDidChange()

        // Act
        let placements = desk.tiler.plan(windows: desk.windows, displays: desk.displays, now: 0)

        // Assert: 4 is only asked to take its own tile.
        XCTAssertEqual(placements.map(\.id), [4])
        XCTAssertEqual(placements.first?.frame, cells(4, in: left)[3])
    }

    func testComingBackToASpaceFindsTheTilesOfSeveralWindowsTooLargeForThem() {
        // Arrange: each could be in one of two tiles, and only one of the two
        // is right for 1 and for 4.
        var desk = desk()
        desk.windows = [
            .init(id: 1, pid: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 400)),
            .init(id: 2, pid: 1, frame: CGRect(x: 0, y: 0, width: 500, height: 800)),
            .init(id: 3, pid: 1, frame: CGRect(x: 0, y: 0, width: 500, height: 800)),
            .init(id: 4, pid: 1, frame: CGRect(x: 0, y: 400, width: 1000, height: 400))
        ]
        desk.tiler.spaceDidChange()

        // Act
        let placements = desk.tiler.plan(windows: desk.windows, displays: desk.displays, now: 0)

        // Assert
        let tiles = Dictionary(uniqueKeysWithValues: placements.map { ($0.id, $0.frame) })
        let cells = cells(4, in: left)
        XCTAssertEqual(tiles[1], cells[1])
        XCTAssertEqual(tiles[4], cells[3])
        XCTAssertEqual(Set([tiles[2], tiles[3]].compactMap { $0?.minY }), [cells[0].minY, cells[2].minY])
    }

    func testAnotherTabTakesOverTheTile() {
        // Arrange
        var desk = deskOfFour()

        // Act: the selected tab's window is replaced by another one's.
        let frame = desk[1]
        desk.windows.removeAll { $0.id == 1 }
        desk.windows.append(.init(id: 9, pid: 1, frame: frame))
        let moved = desk.tile()

        // Assert
        XCTAssertEqual(moved, [])
        XCTAssertEqual([9, 2, 3, 4].map { desk[$0] }, cells(4, in: left))
    }

    func testComingBackToASpaceMovesNothing() {
        // Arrange: two Spaces, each with four tiled windows, where only some
        // of the windows belong to the same app at the same place.
        var desk = deskOfFour()
        let first = desk.windows
        desk.drag(1, to: CGPoint(x: 700, y: 600))
        desk.tile()
        let swapped = desk.windows
        XCTAssertNotEqual(first, swapped)
        desk.windows = []
        for (offset, cell) in cells(4, in: left).enumerated() {
            desk.windows.append(.init(id: 10 + offset, pid: offset == 0 ? 2 : 1, frame: cell))
        }

        // Act / Assert
        desk.tiler.spaceDidChange()
        XCTAssertEqual(desk.tile(), [])
        desk.windows = swapped
        desk.tiler.spaceDidChange()
        XCTAssertEqual(desk.tile(), [])
    }

    func testTurningADisplayOffLeavesItsWindows() {
        // Arrange
        var desk = deskOfFour()

        // Act
        desk.displays[0].area = nil

        // Assert
        XCTAssertEqual(desk.tile(), [])
    }

    func testChangingTheAreaTilesAnew() {
        // Arrange
        var desk = deskOfFour()
        let smaller = CGRect(x: 0, y: 0, width: 630, height: 800)

        // Act
        desk.displays[0].area = smaller
        desk.tile()

        // Assert
        XCTAssertEqual([1, 2, 3, 4].map { desk[$0] }, cells(4, in: smaller))
    }
}
