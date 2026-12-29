import XCTest
@testable import MidstileCore

final class RestorePointTests: XCTestCase {
    private let main = Screen(
        frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 0, y: 25, width: 1920, height: 1000)
    )
    private let right = Screen(
        frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 1920, y: 25, width: 1920, height: 1055)
    )

    private func targets(
        _ point: RestorePoint,
        _ windows: [Int: RestorePoint.Window],
        in screens: [Screen]? = nil
    ) -> [RestorePoint.Target] {
        point.targets(for: windows, in: screens ?? [main, right], separateSpaces: true)
    }

    private func windows(at frames: [CGRect?]) -> [Int: RestorePoint.Window] {
        var result: [Int: RestorePoint.Window] = [:]
        for (index, frame) in frames.enumerated() {
            result[index] = frame.map { RestorePoint.Window(frame: $0) }
        }
        return result
    }

    func testEveryTiledWindowGoesBackAndThenToItsTileAgain() throws {
        // Arrange
        let before = (0..<5).map { CGRect(x: 100 + 40 * $0, y: 100 + 30 * $0, width: 700, height: 500) }
        let tiled = GridTiling.tile(before, in: main.visibleFrame)
        let point = try XCTUnwrap(RestorePoint(before: before, after: tiled, screens: [main, right]))

        // Act
        let back = targets(point, windows(at: tiled))
        let undone = try XCTUnwrap(RestorePoint(before: tiled, after: back.map(\.frame), screens: [main, right]))
        let again = targets(undone, windows(at: back.map(\.frame)))

        // Assert
        XCTAssertEqual(back.map(\.index), Array(0..<5))
        XCTAssertEqual(back.map(\.frame), before)
        XCTAssertEqual(again.map(\.frame), tiled)
    }

    func testAWindowTheUserMovedSinceIsLeftAlone() throws {
        // Arrange
        let before = [CGRect(x: 100, y: 100, width: 700, height: 500), CGRect(x: 300, y: 200, width: 700, height: 500)]
        let after = [CGRect(x: 0, y: 25, width: 960, height: 1000), CGRect(x: 960, y: 25, width: 960, height: 1000)]
        let point = try XCTUnwrap(RestorePoint(before: before, after: after, screens: [main]))

        // Act
        let moved = targets(point, windows(at: [after[0].offsetBy(dx: 3, dy: 0), after[1]]))
        let resized = targets(point, windows(at: [CGRect(x: 0, y: 25, width: 960, height: 900), after[1]]))
        let rounded = targets(point, windows(at: [after[0].offsetBy(dx: 2, dy: 0), after[1]]))

        // Assert
        XCTAssertEqual(moved.map(\.index), [1])
        XCTAssertEqual(resized.map(\.index), [1])
        XCTAssertEqual(rounded.map(\.index), [0, 1])
    }

    func testClosedFullScreenAndAutoTiledWindowsAreLeftAlone() throws {
        // Arrange
        let before = (0..<4).map { CGRect(x: 100 * $0, y: 100, width: 700, height: 500) }
        let after = before.map { $0.offsetBy(dx: 50, dy: 50) }
        let point = try XCTUnwrap(RestorePoint(before: before, after: after, screens: [main]))

        // Act
        let result = targets(point, [
            1: .init(frame: after[1], isFullScreen: true),
            2: .init(frame: after[2], isAutoTiled: true),
            3: .init(frame: after[3])
        ])

        // Assert
        XCTAssertEqual(result, [.init(index: 3, frame: before[3])])
    }

    func testAnActionThatMovedNothingLeavesNoRestorePoint() {
        let frame = CGRect(x: 0, y: 25, width: 960, height: 1000)
        XCTAssertNil(RestorePoint(before: [frame], after: [frame.offsetBy(dx: 0.5, dy: 0)], screens: [main]))
        XCTAssertNil(RestorePoint(before: [frame], after: [nil], screens: [main]))
        XCTAssertNil(RestorePoint(before: [], after: [], screens: [main]))
    }

    func testTheSmallestRescueIsRemembered() {
        // Rescue moves a window that is out by more than 1 pt.
        let before = CGRect(x: -1.5, y: 100, width: 700, height: 500)
        XCTAssertNotNil(RestorePoint(before: [before], after: [CGRect(x: 0, y: 100, width: 700, height: 500)], screens: [main]))
    }

    func testNothingIsPutBackWithoutDisplays() throws {
        let before = CGRect(x: 100, y: 100, width: 700, height: 500)
        let after = CGRect(x: 0, y: 25, width: 960, height: 1000)
        let point = try XCTUnwrap(RestorePoint(before: [before], after: [after], screens: [main]))
        XCTAssertEqual(targets(point, windows(at: [after]), in: []), [])
    }

    func testOnlyTheWindowsThatMovedAreRemembered() throws {
        let frame = CGRect(x: 0, y: 25, width: 960, height: 1000)
        let moved = CGRect(x: 960, y: 25, width: 960, height: 1000)
        let point = try XCTUnwrap(RestorePoint(before: [frame, frame, frame], after: [frame, moved, nil], screens: [main]))
        XCTAssertEqual(point.moves, [.init(index: 1, before: frame, after: moved)])
    }

    func testAWindowWhoseDisplayIsGoneComesBackIntoSight() throws {
        // Arrange
        let before = CGRect(x: 2500, y: 100, width: 700, height: 500)
        let after = CGRect(x: 0, y: 25, width: 960, height: 1000)
        let point = try XCTUnwrap(RestorePoint(before: [before], after: [after], screens: [main, right]))

        // Act
        let target = targets(point, windows(at: [after]), in: [main])

        // Assert
        XCTAssertEqual(target.map(\.frame), [CGRect(x: 1220, y: 100, width: 700, height: 500)])
    }

    func testAnOldPlacePartlyOffTheScreenIsKeptWhileTheDisplaysAreTheSame() throws {
        // What undoing Rescue asks for.
        let before = CGRect(x: -200, y: 100, width: 700, height: 500)
        let after = CGRect(x: 0, y: 100, width: 700, height: 500)
        let point = try XCTUnwrap(RestorePoint(before: [before], after: [after], screens: [main]))
        XCTAssertEqual(targets(point, windows(at: [after]), in: [main]).map(\.frame), [before])
        XCTAssertEqual(targets(point, windows(at: [after]), in: [main, right]).map(\.frame), [after])
    }
}
