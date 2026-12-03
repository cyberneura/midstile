import XCTest
@testable import MidstileCore

final class ActionsTests: XCTestCase {
    func testDefaultHotKeysAreUnique() {
        let keys = WindowAction.allCases.map { $0.defaultHotKey }
        let combos = Set(keys.map { "\($0.keyCode)-\($0.modifiers.rawValue)" })
        XCTAssertEqual(combos.count, keys.count)
    }

    func testEveryDefaultUsesControlOption() {
        for action in WindowAction.allCases {
            XCTAssertTrue(action.defaultHotKey.modifiers.contains([.control, .option]), action.rawValue)
        }
    }

    func testDisplayStrings() {
        XCTAssertEqual(WindowAction.leftHalf.defaultHotKey.displayString, "⌃⌥←")
        XCTAssertEqual(WindowAction.splitViewRight.defaultHotKey.displayString, "⌃⌥⇧→")
        XCTAssertEqual(WindowAction.nextDisplay.defaultHotKey.displayString, "⌃⌥⌘→")
        XCTAssertEqual(WindowAction.maximize.defaultHotKey.displayString, "⌃⌥↩")
        XCTAssertEqual(WindowAction.gentleArrange.defaultHotKey.displayString, "⌃⌥G")
    }

    func testTitlesAreDistinct() {
        let titles = WindowAction.allCases.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
    }

    func testGroupsAreInMenuOrder() {
        let groups = WindowAction.allCases.map(\.group)
        // Not required to be sorted, but every group must appear in one run so
        // the menu needs one separator per group change.
        var seen: [Int] = []
        for group in groups where seen.last != group {
            XCTAssertFalse(seen.contains(group), "group \(group) is split")
            seen.append(group)
        }
    }
}
