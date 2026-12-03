import CoreGraphics
import XCTest
@testable import MidstileCore

final class CoordinateTests: XCTestCase {
    // The primary display: 1440x900 with a 25pt menu bar and no Dock.
    private let primaryHeight: CGFloat = 900

    func testPrimaryDisplayFlipsAboutItsOwnHeight() {
        let cocoaVisible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let ax = CoordinateConverter.axRect(fromCocoa: cocoaVisible, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(ax, CGRect(x: 0, y: 25, width: 1440, height: 875))
    }

    func testDisplayLeftOfPrimaryKeepsNegativeX() {
        // 1920x1080 to the left, bottoms aligned.
        let cocoa = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let ax = CoordinateConverter.axRect(fromCocoa: cocoa, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(ax, CGRect(x: -1920, y: -180, width: 1920, height: 1080))
    }

    func testDisplayAbovePrimaryHasNegativeAXY() {
        // 2560x1440 directly above the primary.
        let cocoa = CGRect(x: 0, y: 900, width: 2560, height: 1440)
        let ax = CoordinateConverter.axRect(fromCocoa: cocoa, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(ax, CGRect(x: 0, y: -1440, width: 2560, height: 1440))
    }

    func testDisplayBelowPrimaryHasAXYPastPrimary() {
        let cocoa = CGRect(x: 100, y: -768, width: 1024, height: 768)
        let ax = CoordinateConverter.axRect(fromCocoa: cocoa, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(ax, CGRect(x: 100, y: 900, width: 1024, height: 768))
    }

    func testConversionRoundTrips() {
        let rects = [
            CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            CGRect(x: 0, y: 900, width: 2560, height: 1440),
            CGRect(x: 37, y: -500, width: 300, height: 200)
        ]
        for rect in rects {
            let ax = CoordinateConverter.axRect(fromCocoa: rect, primaryScreenHeight: primaryHeight)
            XCTAssertEqual(CoordinateConverter.cocoaRect(fromAX: ax, primaryScreenHeight: primaryHeight), rect)
        }
    }

    func testScreenConvertsBothFrames() {
        let screen = CoordinateConverter.screen(
            cocoaFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            cocoaVisibleFrame: CGRect(x: -1920, y: 70, width: 1920, height: 985),
            primaryScreenHeight: primaryHeight
        )
        XCTAssertEqual(screen.frame, CGRect(x: -1920, y: -180, width: 1920, height: 1080))
        // Menu bar of 25 at the top, Dock of 70 at the bottom.
        XCTAssertEqual(screen.visibleFrame, CGRect(x: -1920, y: -155, width: 1920, height: 985))
    }
}
