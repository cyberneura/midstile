import Foundation
import XCTest
@testable import MidstileCore

final class ShortcutSettingsTests: XCTestCase {
    private func key(_ code: UInt32, _ character: String, _ modifiers: HotKey.Modifiers = [.control, .option]) -> HotKey {
        HotKey(keyCode: code, modifiers: modifiers, character: character)!
    }

    func testWithoutChangesEveryActionHasItsDefault() {
        let settings = ShortcutSettings()
        XCTAssertTrue(settings.isDefault)
        for action in WindowAction.allCases {
            XCTAssertEqual(settings.activeHotKey(for: action), action.defaultHotKey)
        }
    }

    func testAChangedShortcutReplacesTheDefault() {
        // Arrange
        var settings = ShortcutSettings()
        let hotKey = key(4, "h")

        // Act
        let conflict = settings.assign(hotKey, to: .leftHalf)

        // Assert
        XCTAssertNil(conflict)
        XCTAssertEqual(settings.activeHotKey(for: .leftHalf), hotKey)
        XCTAssertEqual(settings.activeHotKey(for: .rightHalf), WindowAction.rightHalf.defaultHotKey)
        XCTAssertFalse(settings.isDefault)
    }

    func testKeysOfAnotherActionAreRefused() {
        // Arrange
        var settings = ShortcutSettings()
        let taken = WindowAction.tileWindows.defaultHotKey

        // Act
        let conflict = settings.assign(taken, to: .leftHalf)

        // Assert
        XCTAssertEqual(conflict, .tileWindows)
        XCTAssertTrue(settings.isDefault)
    }

    func testKeysThatAreFreeAgainCanBeTaken() {
        // Arrange
        var settings = ShortcutSettings()
        XCTAssertNil(settings.assign(key(4, "h"), to: .tileWindows))

        // Act / Assert: the default Tile Windows no longer uses
        XCTAssertNil(settings.assign(WindowAction.tileWindows.defaultHotKey, to: .leftHalf))
        XCTAssertEqual(settings.assign(WindowAction.tileWindows.defaultHotKey, to: .tileWindows), .leftHalf)
    }

    func testASwitchedOffShortcutKeepsItsKeysButDoesNotHoldThem() {
        // Arrange
        var settings = ShortcutSettings()
        let hotKey = key(4, "h")
        XCTAssertNil(settings.assign(hotKey, to: .leftHalf))

        // Act
        XCTAssertNil(settings.setOn(false, for: .leftHalf))

        // Assert
        XCTAssertNil(settings.activeHotKey(for: .leftHalf))
        XCTAssertEqual(settings.hotKey(for: .leftHalf), hotKey)
        XCTAssertNil(settings.assign(hotKey, to: .rightHalf))
        XCTAssertEqual(settings.setOn(true, for: .leftHalf), .rightHalf)
        XCTAssertFalse(settings.isOn(.leftHalf))
    }

    func testTheDefaultAgainIsNoChange() {
        var settings = ShortcutSettings()
        XCTAssertNil(settings.assign(key(4, "h"), to: .leftHalf))
        XCTAssertNil(settings.assign(WindowAction.leftHalf.defaultHotKey, to: .leftHalf))
        XCTAssertTrue(settings.isDefault)
        XCTAssertNil(settings.setOn(false, for: .leftHalf))
        XCTAssertNil(settings.setOn(true, for: .leftHalf))
        XCTAssertTrue(settings.isDefault)
    }

    func testRestoreDefaults() {
        var settings = ShortcutSettings()
        XCTAssertNil(settings.assign(key(4, "h"), to: .leftHalf))
        XCTAssertNil(settings.setOn(false, for: .maximize))
        settings.restoreDefaults()
        XCTAssertEqual(settings, ShortcutSettings())
    }

    func testStoredSettingsReadBackAndHoldOnlyTheChanges() throws {
        // Arrange
        var settings = ShortcutSettings()
        XCTAssertNil(settings.assign(key(4, "h"), to: .leftHalf))
        XCTAssertNil(settings.setOn(false, for: .maximize))

        // Act
        let data = try JSONEncoder().encode(settings)

        // Assert
        XCTAssertEqual(try JSONDecoder().decode(ShortcutSettings.self, from: data), settings)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("leftHalf") && text.contains("maximize"))
        XCTAssertFalse(text.contains("rightHalf"))
    }

    func testActionsOfAnotherVersionDoNotGetInTheWay() throws {
        let data = Data(#"{"changes":{"anActionToCome":{"isOn":false},"leftHalf":{"isOn":false}}}"#.utf8)
        let settings = try JSONDecoder().decode(ShortcutSettings.self, from: data)
        XCTAssertNil(settings.activeHotKey(for: .leftHalf))
        XCTAssertNotNil(settings.activeHotKey(for: .rightHalf))
    }

    func testTheUsersChoiceWinsOverADefaultWithTheSameKeys() throws {
        // What a new default of a later version can lead to.
        // Arrange
        let taken = WindowAction.gentleArrange.defaultHotKey
        let hotKey = String(decoding: try JSONEncoder().encode(taken), as: UTF8.self)
        let data = Data(#"{"changes":{"leftHalf":{"isOn":true,"hotKey":\#(hotKey)}}}"#.utf8)

        // Act
        let settings = try JSONDecoder().decode(ShortcutSettings.self, from: data)

        // Assert
        XCTAssertEqual(settings.activeHotKey(for: .leftHalf), taken)
        XCTAssertNil(settings.activeHotKey(for: .gentleArrange))
        let active = WindowAction.allCases.compactMap { settings.activeHotKey(for: $0) }
        XCTAssertEqual(Set(active.map { "\($0.keyCode)-\($0.modifiers.rawValue)" }).count, active.count)
    }

    func testKeyPressesThatCanBeShortcuts() {
        XCTAssertEqual(key(4, "h").displayString, "⌃⌥H")
        XCTAssertEqual(key(18, "1", [.command, .shift]).displayString, "⇧⌘1")
        XCTAssertEqual(HotKey(keyCode: 122, modifiers: .option, character: "\u{F704}")?.displayString, "⌥F1")
        XCTAssertEqual(HotKey(keyCode: 90, modifiers: .option, character: nil)?.displayString, "⌥F20")
        XCTAssertEqual(HotKey(keyCode: 126, modifiers: [.control, .option], character: "\u{F700}")?.displayString, "⌃⌥↑")
        XCTAssertEqual(HotKey(keyCode: 49, modifiers: .command, character: " ")?.displayString, "⌘Space")
        XCTAssertEqual(HotKey(keyCode: 83, modifiers: .command, character: "1")?.displayString, "⌘Keypad 1")
    }

    func testKeyPressesThatCannotBeShortcuts() {
        XCTAssertNil(HotKey(keyCode: 4, modifiers: [], character: "h"))
        XCTAssertNil(HotKey(keyCode: 4, modifiers: .shift, character: "h"))
        XCTAssertNil(HotKey(keyCode: 122, modifiers: [], character: "\u{F704}"))
        XCTAssertNil(HotKey(keyCode: 200, modifiers: .command, character: ""))
        XCTAssertNil(HotKey(keyCode: 200, modifiers: .command, character: nil))
        XCTAssertNil(HotKey(keyCode: 200, modifiers: .command, character: "\u{F747}"))
    }

    func testTheDefaultsAreWhatPressingTheirKeysGives() {
        for action in WindowAction.allCases {
            let hotKey = action.defaultHotKey
            XCTAssertEqual(
                HotKey(keyCode: hotKey.keyCode, modifiers: hotKey.modifiers, character: hotKey.menuKeyEquivalent),
                hotKey,
                action.rawValue
            )
        }
    }
}
