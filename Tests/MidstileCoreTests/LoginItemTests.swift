import XCTest
@testable import MidstileCore

final class LoginItemTests: XCTestCase {
    func testChoosingTheItemTurnsItOnOrOff() {
        XCTAssertEqual(LoginItem.step(for: .notRegistered), .register)
        XCTAssertEqual(LoginItem.step(for: .notFound), .register)
        XCTAssertEqual(LoginItem.step(for: .enabled), .unregister)
    }

    func testAnItemTurnedOffInSystemSettingsLeadsThere() {
        XCTAssertEqual(LoginItem.step(for: .requiresApproval), .openSettings)
        XCTAssertFalse(LoginItem.isOn(.requiresApproval))
        XCTAssertNotEqual(LoginItem.menuTitle(for: .requiresApproval), LoginItem.menuTitle(for: .enabled))
    }

    func testOnlyAnEnabledItemIsChecked() {
        XCTAssertTrue(LoginItem.isOn(.enabled))
        XCTAssertFalse(LoginItem.isOn(.notRegistered))
        XCTAssertFalse(LoginItem.isOn(.notFound))
    }
}
