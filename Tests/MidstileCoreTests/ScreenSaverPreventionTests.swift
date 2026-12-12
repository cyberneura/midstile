import XCTest
@testable import MidstileCore

final class ScreenSaverPreventionTests: XCTestCase {
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// 2026-12-31 23:10:20 in Tokyo.
    private let now = ISO8601DateFormatter().date(from: "2026-12-31T14:10:20Z")!

    private func seconds(_ text: String, _ unit: ScreenSaverPrevention.TimeUnit) -> TimeInterval? {
        ScreenSaverPrevention.end(afterAmount: text, unit: unit, from: now)?.timeIntervalSince(now)
    }

    func testAmountIsCountedInItsUnit() {
        XCTAssertEqual(seconds("45", .minutes), 2700)
        XCTAssertEqual(seconds("3", .hours), 10800)
        XCTAssertEqual(seconds("2", .days), 172_800)
    }

    func testAmountAcceptsFullWidthDigitsAndSpaces() {
        XCTAssertEqual(seconds("４５", .minutes), 2700)
        XCTAssertEqual(seconds(" 5 ", .minutes), 300)
    }

    func testInvalidAmountsAreRefused() {
        for text in ["", "0", "-5", "1.5", "abc", "99999999999999999999", "\(Int.max)"] {
            XCTAssertNil(seconds(text, .minutes), text)
        }
    }

    func testEndIsLessThanAYearAway() {
        XCTAssertNotNil(seconds("364", .days))
        XCTAssertNil(seconds("365", .days))
        XCTAssertNil(ScreenSaverPrevention.end(atMinuteOf: now.addingTimeInterval(365 * 86400), now: now))
    }

    func testPickedDateDropsItsSeconds() {
        let end = ScreenSaverPrevention.end(atMinuteOf: now.addingTimeInterval(600), now: now)
        XCTAssertEqual(end?.timeIntervalSince(now), 580)
    }

    func testPickedDateMustBeInTheFuture() {
        XCTAssertNil(ScreenSaverPrevention.end(atMinuteOf: now.addingTimeInterval(-600), now: now))
        // Still 23:10, the minute that has already started.
        XCTAssertNil(ScreenSaverPrevention.end(atMinuteOf: now.addingTimeInterval(30), now: now))
    }

    func testUntilTextShowsTheLocalEndAndTheTimeLeft() {
        func text(_ after: TimeInterval) -> String {
            ScreenSaverPrevention.untilText(now.addingTimeInterval(after), now: now, timeZone: tokyo)
        }
        XCTAssertEqual(text(1800), "Until 12-31 23:40 (00:30)")
        XCTAssertEqual(text(1799), "Until 12-31 23:40 (00:30)")
        XCTAssertEqual(text(3600), "Until 01-01 00:10 (01:00)")
        XCTAssertEqual(text(2 * 86400 + 60), "Until 01-02 23:11 (48:01)")
        XCTAssertEqual(text(1), "Until 12-31 23:10 (00:01)")
        XCTAssertEqual(text(-90), "Until 12-31 23:08 (00:00)")
    }
}
