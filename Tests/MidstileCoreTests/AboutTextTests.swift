import XCTest
@testable import MidstileCore

final class AboutTextTests: XCTestCase {
    func testVersionLineNamesTheVersion() {
        XCTAssertEqual(AboutText.versionLine("0.6.0"), "Version 0.6.0")
    }

    func testVersionLineOfABuildWithoutVersion() {
        XCTAssertEqual(AboutText.versionLine(nil), "Development build")
        XCTAssertEqual(AboutText.versionLine(""), "Development build")
    }

    func testBuildLineIsZeroPaddedInParentheses() {
        // Arrange
        let time = AboutText.LocalTime(year: 2026, month: 3, day: 4, hour: 5, minute: 6, zone: "JST")

        // Act
        let line = AboutText.buildLine(time)

        // Assert
        XCTAssertEqual(line, "(2026-03-04 05:06 JST)")
    }

    func testBuildLineWithoutAZoneHasNoTrailingSpace() {
        let time = AboutText.LocalTime(year: 2026, month: 12, day: 14, hour: 10, minute: 0, zone: "")

        XCTAssertEqual(AboutText.buildLine(time), "(2026-12-14 10:00)")
    }

    func testBuiltAtReadsUnixSecondsFromAString() {
        XCTAssertEqual(AboutText.builtAt(infoValue: "1797210000"), 1_797_210_000)
        XCTAssertEqual(AboutText.builtAt(infoValue: "0"), 0)
    }

    func testBuiltAtRefusesEverythingElse() {
        for value: Any? in [nil, "__BUILT_AT__", "", "-5", "2026-12-14", "99999999999999999999", 1_797_210_000] {
            XCTAssertNil(AboutText.builtAt(infoValue: value), String(describing: value))
        }
    }

    /// `localTime` answers for the system's zone, which the C library takes
    /// from TZ when it is set.
    private func buildLine(at seconds: Int, zone: String) throws -> String {
        let previous = ProcessInfo.processInfo.environment["TZ"]
        setenv("TZ", zone, 1)
        defer {
            if let previous { setenv("TZ", previous, 1) } else { unsetenv("TZ") }
        }
        return AboutText.buildLine(try XCTUnwrap(AboutText.localTime(unixSeconds: seconds)))
    }

    func testLocalTimeIsInTheSystemZoneWithItsAbbreviation() throws {
        XCTAssertEqual(try buildLine(at: 1_797_210_000, zone: "Asia/Tokyo"), "(2026-12-14 10:00 JST)")
        XCTAssertEqual(try buildLine(at: 1_797_210_000, zone: "America/Los_Angeles"), "(2026-12-13 17:00 PST)")
    }

    func testLocalTimeFollowsDaylightSavingTime() throws {
        XCTAssertEqual(try buildLine(at: 1_781_000_000, zone: "America/Los_Angeles"), "(2026-06-09 03:13 PDT)")
    }

    func testAZoneWithoutLettersShowsItsOffset() throws {
        XCTAssertEqual(try buildLine(at: 1_797_210_000, zone: "Asia/Dubai"), "(2026-12-14 05:00 +04)")
    }
}
