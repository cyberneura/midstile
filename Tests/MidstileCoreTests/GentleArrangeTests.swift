import CoreGraphics
import XCTest
@testable import MidstileCore

final class GentleArrangeTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 500)

    func testWindowsThatDoNotOverlapStayPut() {
        let windows = [
            CGRect(x: 0, y: 0, width: 400, height: 300),
            CGRect(x: 500, y: 100, width: 300, height: 300)
        ]
        XCTAssertEqual(GentleArrange.arrange(windows, in: area), windows)
    }

    func testStackedWindowsAreSpreadKeepingSizes() {
        let windows = [
            CGRect(x: 100, y: 50, width: 400, height: 300),
            CGRect(x: 120, y: 70, width: 400, height: 300)
        ]
        let arranged = GentleArrange.arrange(windows, in: area)
        XCTAssertEqual(GentleArrange.totalOverlap(arranged), 0)
        XCTAssertEqual(arranged[0], windows[0], "the first of two equal windows keeps its place")
        XCTAssertEqual(arranged[1].size, windows[1].size)
        // Just right of the first one, at its own height.
        XCTAssertEqual(arranged[1], CGRect(x: 500, y: 70, width: 400, height: 300))
    }

    func testLargestWindowIsPlacedFirstAndKeepsItsPlace() {
        let windows = [
            CGRect(x: 0, y: 0, width: 300, height: 200),
            CGRect(x: 50, y: 50, width: 600, height: 400)
        ]
        let arranged = GentleArrange.arrange(windows, in: area)
        XCTAssertEqual(arranged[1], windows[1])
        XCTAssertEqual(arranged[0].size, windows[0].size)
        XCTAssertEqual(GentleArrange.totalOverlap(arranged), 0)
    }

    func testWindowIsShrunkOnlyWhenItCannotFit() {
        let windows = [
            CGRect(x: 0, y: 0, width: 600, height: 400),
            CGRect(x: 0, y: 0, width: 600, height: 400)
        ]
        let arranged = GentleArrange.arrange(windows, in: area)
        XCTAssertEqual(arranged[0], windows[0])
        // 600 + 600 > 1000 and 400 + 400 > 500, so it shrinks; 60% (360x240)
        // is the first step that fits beside the first window.
        XCTAssertEqual(arranged[1], CGRect(x: 600, y: 0, width: 360, height: 240))
        XCTAssertEqual(GentleArrange.totalOverlap(arranged), 0)
    }

    func testWindowLargerThanTheAreaIsClampedIntoIt() {
        let windows = [CGRect(x: -200, y: -100, width: 1500, height: 800)]
        XCTAssertEqual(GentleArrange.arrange(windows, in: area), [area])
    }

    func testResultIsInsideTheAreaAndDeterministic() {
        var windows: [CGRect] = []
        for index in 0..<7 {
            let x = CGFloat((index * 37) % 600)
            let y = CGFloat((index * 53) % 200)
            let width = CGFloat(200 + index * 20)
            let height = CGFloat(150 + index * 10)
            windows.append(CGRect(x: x, y: y, width: width, height: height))
        }
        let first = GentleArrange.arrange(windows, in: area)
        let second = GentleArrange.arrange(windows, in: area)
        XCTAssertEqual(first, second)
        for frame in first {
            XCTAssertTrue(area.contains(frame), "\(frame)")
        }
    }

    func testEmptyInput() {
        XCTAssertEqual(GentleArrange.arrange([], in: area), [])
    }
}
