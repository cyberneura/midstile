import XCTest
@testable import MidstileCore

final class SplitViewMenuTests: XCTestCase {
    func testFullScreenTileIsPreferredOverMoveAndResize() {
        let paths = [
            ["Window", "Minimize"],
            ["Window", "Move & Resize", "Left"],
            ["Window", "Move & Resize", "Right"],
            ["Window", "Full Screen Tile", "Left of Screen"],
            ["Window", "Full Screen Tile", "Right of Screen"]
        ]
        XCTAssertEqual(SplitViewMenu.bestMatch(among: paths, side: .left), 3)
        XCTAssertEqual(SplitViewMenu.bestMatch(among: paths, side: .right), 4)
    }

    func testOlderTitleIsFound() {
        let paths = [
            ["Window", "Zoom"],
            ["Window", "Tile Window to Left of Screen"],
            ["Window", "Tile Window to Right of Screen"]
        ]
        XCTAssertEqual(SplitViewMenu.bestMatch(among: paths, side: .left), 1)
        XCTAssertEqual(SplitViewMenu.bestMatch(among: paths, side: .right), 2)
    }

    func testMoveAndResizeIsTheLastResort() {
        let paths = [["Window", "Move & Resize", "Left"], ["Window", "Move & Resize", "Right"]]
        XCTAssertEqual(SplitViewMenu.bestMatch(among: paths, side: .left), 0)
        XCTAssertEqual(SplitViewMenu.bestMatch(among: paths, side: .right), 1)
    }

    func testUnrelatedLeftItemIsNotMatched() {
        let paths = [["Format", "Text", "Left"], ["Edit", "Left"]]
        XCTAssertNil(SplitViewMenu.bestMatch(among: paths, side: .left))
    }

    func testMatchingIgnoresCaseEllipsisAndSpacing() {
        let paths = [["Window", "full  screen tile\u{2026}", " LEFT OF SCREEN "]]
        XCTAssertEqual(SplitViewMenu.bestMatch(among: paths, side: .left), 0)
        XCTAssertEqual(SplitViewMenu.normalize("Tile Window to Left of Screen..."), "tile window to left of screen")
    }

    func testNothingMatchesInAnotherLanguage() {
        XCTAssertNil(SplitViewMenu.bestMatch(among: [["ウインドウ", "画面左側にウインドウをタイル表示"]], side: .left))
        XCTAssertNil(SplitViewMenu.bestMatch(among: [], side: .right))
    }
}
