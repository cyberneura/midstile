import XCTest
@testable import MidstileCore

final class QuitShortcutTests: XCTestCase {
    private let command = ModifierBits.command

    func testCommandQIsRecognised() {
        XCTAssertTrue(QuitShortcut.matches(characters: "q", keyCode: 12, modifierBits: command))
    }

    func testCapsLockAndTheDeviceBitsDoNotMatter() {
        let bits = command | ModifierBits.capsLock | ModifierBits.leftCommand
        XCTAssertTrue(QuitShortcut.matches(characters: "Q", keyCode: 12, modifierBits: bits))
    }

    func testTheCharacterDecidesOnALatinLayout() {
        // Dvorak: q is on the X position, and the Q position gives '.
        XCTAssertTrue(QuitShortcut.matches(characters: "q", keyCode: 7, modifierBits: command))
        XCTAssertFalse(QuitShortcut.matches(characters: "'", keyCode: 12, modifierBits: command))
        // Dvorak - QWERTY ⌘: QWERTY while ⌘ is held, so the Q position gives q
        // (without modifiers it would be ').
        XCTAssertTrue(QuitShortcut.matches(characters: "q", keyCode: 12, modifierBits: command))
        XCTAssertFalse(QuitShortcut.matches(characters: "x", keyCode: 7, modifierBits: command))
    }

    func testThePositionDecidesWhenTheCharacterIsNotASCII() {
        XCTAssertTrue(QuitShortcut.matches(characters: "й", keyCode: 12, modifierBits: command))
        XCTAssertFalse(QuitShortcut.matches(characters: "ц", keyCode: 13, modifierBits: command))
        XCTAssertTrue(QuitShortcut.matches(characters: nil, keyCode: 12, modifierBits: command))
        XCTAssertTrue(QuitShortcut.matches(characters: "", keyCode: 12, modifierBits: command))
    }

    func testOtherModifiersPassThrough() {
        for extra in [ModifierBits.shift, ModifierBits.option, ModifierBits.control] {
            XCTAssertFalse(QuitShortcut.matches(characters: "q", keyCode: 12, modifierBits: command | extra))
        }
        XCTAssertFalse(QuitShortcut.matches(characters: "q", keyCode: 12, modifierBits: 0))
    }

    func testOtherKeysPassThrough() {
        XCTAssertFalse(QuitShortcut.matches(characters: "w", keyCode: 13, modifierBits: command))
    }
}
