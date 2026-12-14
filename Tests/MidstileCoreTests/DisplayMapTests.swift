import CoreGraphics
import XCTest
@testable import MidstileCore

final class DisplayMapTests: XCTestCase {
    private let area = CGSize(width: 400, height: 100)
    private let bounds = CGRect(x: 0, y: 0, width: 400, height: 100)

    func testTwoDisplaysSideBySideKeepTheirOrderSizeAndAGap() {
        // Arrange
        let frames = [
            CGRect(x: 0, y: 0, width: 1920, height: 1080),
            CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        ]

        // Act
        let map = DisplayMap(frames: frames, size: area, gap: 4)

        // Assert
        XCTAssertEqual(map.displays.count, 2)
        let left = map.displays[0]
        let right = map.displays[1]
        XCTAssertEqual(right.minX - left.maxX, 4)
        XCTAssertEqual(left.width, right.width, accuracy: 1)
        XCTAssertEqual(left.minY, right.minY)
        // The height limits the scale (100 / 1080), so the pair is centred.
        XCTAssertEqual(left.minX, bounds.maxX - right.maxX, accuracy: 1)
        XCTAssertEqual(left.height, 96)
        XCTAssertEqual(left.width / left.height, 1920.0 / 1080.0, accuracy: 0.1)
        for rect in map.displays { XCTAssertTrue(bounds.contains(rect)) }
    }

    func testADisplayAboveThePrimaryIsDrawnAboveIt() {
        // Arrange: AX coordinates, so "above" is a negative y.
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let above = CGRect(x: 0, y: -1440, width: 2560, height: 1440)

        // Act
        let map = DisplayMap(frames: [primary, above], size: CGSize(width: 300, height: 200), gap: 4)

        // Assert
        XCTAssertLessThan(map.displays[1].maxY, map.displays[0].minY)
        XCTAssertEqual(map.displays[0].minX, map.displays[1].minX)
        XCTAssertGreaterThan(map.displays[1].width, map.displays[0].width)
    }

    func testFiveDisplaysNeitherOverlapNorLeaveTheArea() {
        // Arrange: four displays in a row above a laptop display.
        let frames = [
            CGRect(x: 0, y: 0, width: 1470, height: 956),
            CGRect(x: -1215, y: -1080, width: 1920, height: 1080),
            CGRect(x: -3135, y: -1080, width: 1920, height: 1080),
            CGRect(x: 705, y: -1080, width: 1920, height: 1080),
            CGRect(x: 2625, y: -1080, width: 1920, height: 1080)
        ]
        let size = CGSize(width: 370, height: 112)

        // Act
        let map = DisplayMap(frames: frames, size: size, gap: 4)

        // Assert
        XCTAssertEqual(map.displays.count, frames.count)
        for (index, rect) in map.displays.enumerated() {
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(rect), "display \(index)")
            XCTAssertGreaterThan(rect.width, 40, "display \(index) is too small to press")
            for other in map.displays[(index + 1)...] {
                XCTAssertFalse(rect.intersects(other))
            }
        }
        // The laptop display hangs below the row.
        XCTAssertGreaterThan(map.displays[0].minY, map.displays[1].maxY)
    }

    func testNoDisplaysGiveAnEmptyMap() {
        XCTAssertEqual(DisplayMap(frames: [], size: area, gap: 4).displays, [])
        XCTAssertNil(DisplayMap(frames: [], size: area, gap: 4).rect(forWindow: bounds))
        XCTAssertEqual(DisplayMap(frames: [bounds], size: .zero, gap: 4).displays, [])
    }

    func testAWindowIsDrawnWhereItIsOnItsDisplay() {
        // Arrange: a window filling the right half of the second display.
        let frames = [
            CGRect(x: 0, y: 0, width: 1920, height: 1080),
            CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        ]
        let map = DisplayMap(frames: frames, size: area, gap: 0)
        let window = CGRect(x: 2880, y: 0, width: 960, height: 1080)

        // Act
        let rect = map.rect(forWindow: window)

        // Assert
        let display = map.displays[1]
        XCTAssertNotNil(rect)
        XCTAssertEqual(rect?.minX ?? 0, display.midX, accuracy: 1)
        XCTAssertEqual(rect?.maxX ?? 0, display.maxX, accuracy: 1)
        XCTAssertEqual(rect?.height ?? 0, display.height, accuracy: 1)
    }

    func testAWindowOffEveryDisplayIsCutOffOrLeftOut() {
        // Arrange
        let map = DisplayMap(frames: [CGRect(x: 0, y: 0, width: 1600, height: 400)], size: area, gap: 0)

        // Act
        let halfOut = map.rect(forWindow: CGRect(x: -400, y: 0, width: 800, height: 400))
        let gone = map.rect(forWindow: CGRect(x: -5000, y: 0, width: 800, height: 400))

        // Assert
        XCTAssertEqual(halfOut, CGRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertNil(gone)
    }
}
