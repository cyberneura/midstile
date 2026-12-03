import XCTest
@testable import MidstileCore

final class ChordDetectorTests: XCTestCase {
    // What NSEvent reports: the device-independent Command bit plus the
    // device-dependent bit of each Command key that is down.
    private let leftOnly = ModifierBits.command | ModifierBits.leftCommand
    private let rightOnly = ModifierBits.command | ModifierBits.rightCommand
    private let both = ModifierBits.command | ModifierBits.leftCommand | ModifierBits.rightCommand
    private let noCommand: UInt = 0x100 // NX_NONCOALSESCEDMASK, present on real events

    func testBothCommandKeysTriggerOnce() {
        var detector = ChordDetector()
        XCTAssertFalse(detector.update(flags: leftOnly))
        XCTAssertTrue(detector.update(flags: both))
        // Repeated events while both are still held do not trigger again.
        XCTAssertFalse(detector.update(flags: both))
    }

    func testOrderOfPressesDoesNotMatter() {
        var detector = ChordDetector()
        XCTAssertFalse(detector.update(flags: rightOnly))
        XCTAssertTrue(detector.update(flags: both))
    }

    func testSingleCommandKeyNeverTriggers() {
        var detector = ChordDetector()
        XCTAssertFalse(detector.update(flags: leftOnly))
        XCTAssertFalse(detector.update(flags: noCommand))
        XCTAssertFalse(detector.update(flags: rightOnly))
        XCTAssertFalse(detector.update(flags: noCommand))
    }

    func testReleasingOneKeyReArms() {
        var detector = ChordDetector()
        XCTAssertTrue(detector.update(flags: both))
        XCTAssertFalse(detector.update(flags: leftOnly))
        XCTAssertTrue(detector.update(flags: both))
        XCTAssertFalse(detector.update(flags: rightOnly))
        XCTAssertFalse(detector.update(flags: noCommand))
        XCTAssertFalse(detector.update(flags: leftOnly))
        XCTAssertTrue(detector.update(flags: both))
    }

    func testOtherModifierCancels() {
        for other in [ModifierBits.shift, ModifierBits.control, ModifierBits.option, ModifierBits.function] {
            var detector = ChordDetector()
            XCTAssertFalse(detector.update(flags: leftOnly | other))
            XCTAssertFalse(detector.update(flags: both | other), "modifier \(other)")
        }
    }

    func testCancellationLastsUntilBothCommandKeysAreUp() {
        var detector = ChordDetector()
        XCTAssertFalse(detector.update(flags: leftOnly | ModifierBits.shift))
        // Shift let go, left Command still held, then right pressed.
        XCTAssertFalse(detector.update(flags: leftOnly))
        XCTAssertFalse(detector.update(flags: both))
        // Everything up: armed again.
        XCTAssertFalse(detector.update(flags: noCommand))
        XCTAssertFalse(detector.update(flags: leftOnly))
        XCTAssertTrue(detector.update(flags: both))
    }

    func testOtherModifierAfterTriggerDoesNotTriggerAgain() {
        var detector = ChordDetector()
        XCTAssertTrue(detector.update(flags: both))
        XCTAssertFalse(detector.update(flags: both | ModifierBits.option))
        XCTAssertFalse(detector.update(flags: both))
    }

    func testCapsLockIsIgnored() {
        var detector = ChordDetector()
        XCTAssertFalse(detector.update(flags: leftOnly | ModifierBits.capsLock))
        XCTAssertTrue(detector.update(flags: both | ModifierBits.capsLock))
    }

    func testResetForgetsState() {
        var detector = ChordDetector()
        XCTAssertTrue(detector.update(flags: both))
        detector.reset()
        XCTAssertTrue(detector.update(flags: both))
    }
}
