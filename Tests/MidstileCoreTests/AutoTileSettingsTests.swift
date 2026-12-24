import CoreGraphics
import Foundation
import XCTest
@testable import MidstileCore

final class AutoTileSettingsTests: XCTestCase {
    private let visible = CGRect(x: 100, y: 25, width: 1920, height: 1000)

    func testAnUnknownDisplayIsOff() {
        XCTAssertNil(AutoTileSettings().area(for: "a", visibleFrame: visible))
    }

    func testTheNotificationStripIsLeftFreeOnTheRightOverTheWholeHeight() {
        // Arrange
        var settings = AutoTileSettings()
        settings["a"] = .init(isOn: true)
        settings["b"] = .init(isOn: true, avoidsNotifications: true)

        // Act / Assert
        XCTAssertEqual(settings.area(for: "a", visibleFrame: visible), visible)
        XCTAssertEqual(
            settings.area(for: "b", visibleFrame: visible),
            CGRect(x: 100, y: 25, width: 1920 - AutoTileSettings.notificationStripWidth, height: 1000)
        )
    }

    func testSetAllKeepsTheNotificationSettingAndOtherDisplays() {
        // Arrange
        var settings = AutoTileSettings()
        settings["a"].avoidsNotifications = true
        settings["unplugged"].isOn = true

        // Act
        settings.setAll(true, keys: ["a", "b"])
        settings.setAll(false, keys: ["b"])

        // Assert
        XCTAssertEqual(settings["a"], .init(isOn: true, avoidsNotifications: true))
        XCTAssertFalse(settings["b"].isOn)
        XCTAssertTrue(settings["unplugged"].isOn)
    }

    func testEveryModeReadsBackAndOffKeepsTheNotificationSetting() {
        // Arrange
        var display = AutoTileSettings.Display()

        for mode in AutoTileSettings.Mode.allCases {
            // Act
            display.mode = mode

            // Assert
            XCTAssertEqual(display.mode, mode)
        }
        display.mode = .onAvoidingNotifications
        display.mode = .off
        display.isOn = true
        XCTAssertEqual(display.mode, .onAvoidingNotifications)
    }

    func testSettingsSurviveEncoding() throws {
        // Arrange
        var settings = AutoTileSettings()
        settings["a"] = .init(isOn: true, avoidsNotifications: true)

        // Act
        let decoded = try JSONDecoder().decode(AutoTileSettings.self, from: JSONEncoder().encode(settings))

        // Assert
        XCTAssertEqual(decoded, settings)
    }
}
