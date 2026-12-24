import CoreGraphics
import XCTest
@testable import MidstileCore

final class GridTilingTests: XCTestCase {
    private let area = CGRect(x: 0, y: 25, width: 1440, height: 875)

    func testGridShapes() {
        assertGrid(0, columns: 0, rows: 0)
        assertGrid(1, columns: 1, rows: 1)
        assertGrid(2, columns: 2, rows: 1)
        assertGrid(3, columns: 2, rows: 2)
        assertGrid(4, columns: 2, rows: 2)
        assertGrid(5, columns: 3, rows: 2)
        assertGrid(9, columns: 3, rows: 3)
        assertGrid(10, columns: 4, rows: 3)
    }

    private func assertGrid(_ count: Int, columns: Int, rows: Int, line: UInt = #line) {
        let grid = GridTiling.grid(count: count)
        XCTAssertEqual(grid.columns, columns, "columns for \(count)", line: line)
        XCTAssertEqual(grid.rows, rows, "rows for \(count)", line: line)
    }

    func testTwoWindowsAreHalves() {
        let frames = GridTiling.frames(count: 2, in: area)
        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 25, width: 720, height: 875),
            CGRect(x: 720, y: 25, width: 720, height: 875)
        ])
    }

    func testLastRowIsStretched() {
        let frames = GridTiling.frames(count: 5, in: area)
        XCTAssertEqual(frames.count, 5)
        XCTAssertEqual(frames[3], CGRect(x: 0, y: 462, width: 720, height: 438))
        XCTAssertEqual(frames[4], CGRect(x: 720, y: 462, width: 720, height: 438))
    }

    func testThreeWindowsAreOneOnTheLeftAndTwoOnTheRight() {
        let frames = GridTiling.frames(count: 3, in: area)
        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 25, width: 720, height: 875),
            CGRect(x: 720, y: 25, width: 720, height: 437),
            CGRect(x: 720, y: 462, width: 720, height: 438)
        ])
    }

    func testCellsStayInsideAndDoNotOverlap() {
        let odd = CGRect(x: -1921, y: -155, width: 1921, height: 1057)
        for count in 1...12 {
            for gap in [CGFloat(0), 8] {
                let frames = GridTiling.frames(count: count, in: odd, gap: gap)
                XCTAssertEqual(frames.count, count)
                for frame in frames {
                    XCTAssertTrue(odd.contains(frame), "\(count) \(frame)")
                    XCTAssertGreaterThan(frame.width, 0)
                }
                XCTAssertEqual(GentleArrange.totalOverlap(frames), 0, "count \(count) gap \(gap)")
            }
        }
    }

    func testTileAssignsCellsInReadingOrder() {
        // Given bottom-right first and top-left second.
        let windows = [
            CGRect(x: 900, y: 500, width: 300, height: 300),
            CGRect(x: 10, y: 40, width: 300, height: 300)
        ]
        let tiled = GridTiling.tile(windows, in: area)
        XCTAssertEqual(tiled[1].minX, 0)
        XCTAssertEqual(tiled[0].minX, 720)
    }

    func testTilingTwiceChangesNothing() {
        for count in 1...7 {
            var windows: [CGRect] = []
            for index in 0..<count {
                let x = CGFloat((index * 97) % 500)
                let y = CGFloat(30 + (index * 61) % 300)
                windows.append(CGRect(x: x, y: y, width: 400, height: 300))
            }
            let once = GridTiling.tile(windows, in: area)
            XCTAssertEqual(GridTiling.tile(once, in: area), once, "\(count) windows")
        }
    }
}
