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
        XCTAssertEqual(WindowAction.restorePreviousPosition.defaultHotKey.displayString, "⌃⌥⌫")
    }

    func testTitlesAreDistinct() {
        let titles = WindowAction.allCases.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
    }

    func testChordMenuKeysAreDistinctAndDoNotOverlapDisplayNumbers() {
        let keys = WindowAction.allCases.map(\.chordMenuKey) + [ChordMenuShortcut.showDisplayNumbersKey, ChordMenuShortcut.toggleDisplayMirroringKey, ChordMenuShortcut.toggleNotificationsKey]
        XCTAssertEqual(Set(keys).count, keys.count)
        for action in WindowAction.allCases {
            XCTAssertEqual(ChordMenuShortcut(key: action.chordMenuKey, flags: 0), .action(action))
        }
        for number in 1...9 {
            XCTAssertEqual(ChordMenuShortcut.key(forDisplayNumber: number), String(number))
            XCTAssertEqual(ChordMenuShortcut(key: String(number), flags: 0), .displayNumber(number))
        }
        XCTAssertNil(ChordMenuShortcut.key(forDisplayNumber: 10))
        XCTAssertNil(ChordMenuShortcut(key: "0", flags: 0))
        XCTAssertNil(ChordMenuShortcut(key: "10", flags: 0))
    }

    func testChordMenuAcceptsKeysWhileCommandIsHeldAndAfterRelease() {
        let held = ModifierBits.command | ModifierBits.leftCommand | ModifierBits.rightCommand
        XCTAssertEqual(ChordMenuShortcut(key: "f", flags: held), .action(.toggleFullScreen))
        XCTAssertEqual(ChordMenuShortcut(key: "2", flags: held), .displayNumber(2))
        XCTAssertEqual(ChordMenuShortcut(key: "F", flags: ModifierBits.capsLock), .action(.toggleFullScreen))
        XCTAssertEqual(ChordMenuShortcut(key: "i", flags: 0), .showDisplayNumbers)
        XCTAssertEqual(ChordMenuShortcut(key: "o", flags: held), .toggleDisplayMirroring)
        for modifier in [ModifierBits.shift, ModifierBits.control, ModifierBits.option, ModifierBits.function] {
            XCTAssertNil(ChordMenuShortcut(key: "f", flags: held | modifier))
        }
    }

    func testChordMenuAcceptsDisplayDigitsOnTheShiftedLayer() {
        let held = ModifierBits.command | ModifierBits.leftCommand | ModifierBits.rightCommand
        XCTAssertEqual(ChordMenuShortcut(key: "1", flags: held | ModifierBits.shift), .displayNumber(1))
        XCTAssertEqual(ChordMenuShortcut(key: "2", flags: ModifierBits.shift), .displayNumber(2))
        XCTAssertNil(ChordMenuShortcut(key: "1", flags: ModifierBits.shift | ModifierBits.option))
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
