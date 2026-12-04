import CoreGraphics
import XCTest
@testable import MidstileCore

final class WindowHitTestTests: XCTestCase {
    private let ownPID: Int32 = 99

    private func entry(_ pid: Int32, _ bounds: CGRect, layer: Int = 0, alpha: Double = 1) -> WindowListEntry {
        WindowListEntry(pid: pid, layer: layer, bounds: bounds, alpha: alpha)
    }

    // MARK: - decide

    /// Dock (pid 9, layer 20) and menu bar (Window Server, pid 0, layer 24).
    private func isSystem(_ entry: WindowListEntry) -> Bool {
        (entry.pid == 9 && entry.layer == 20) || (entry.pid == 0 && entry.layer == 24)
    }

    func testConfirmedAccessibilityWindowWins() {
        // Arrange: AX found a window of app 1 and a click lands on app 1's
        // panel (layer 3), which is the window AX named.
        let panel = entry(1, CGRect(x: 0, y: 0, width: 400, height: 300), layer: 3)

        // Act
        let decision = WindowHitTest.decide(
            ax: .window(pid: 1, containsPoint: true, onScreen: true),
            clickTarget: panel,
            isSystemSurface: isSystem
        )

        // Assert
        XCTAssertEqual(decision, .accessibilityWindow)
    }

    func testHitTestsDisagreeingOnTheAppIsUnresolved() {
        // Arrange: AX names app 1's window, a click would reach app 7's
        // (a Quick Look preview over it, on releases where AX looks through).
        let preview = entry(7, CGRect(x: 100, y: 100, width: 600, height: 400))

        // Act
        let decision = WindowHitTest.decide(
            ax: .window(pid: 1, containsPoint: true, onScreen: true),
            clickTarget: preview,
            isSystemSurface: isSystem
        )

        // Assert
        XCTAssertEqual(decision, .unresolved(pid: 1))
    }

    func testAccessibilityWindowNotInTheListIsTheDesktop() {
        // Act
        let decision = WindowHitTest.decide(
            ax: .window(pid: 1, containsPoint: true, onScreen: false),
            clickTarget: nil,
            isSystemSurface: isSystem
        )

        // Assert
        XCTAssertEqual(decision, .nothing)
    }

    func testUnconfirmedAccessibilityWindowIsUnresolved() {
        // Arrange: the frame could not be read, while a window of another app
        // would match by frame; it must not be picked instead.
        let behind = entry(2, CGRect(x: 0, y: 0, width: 800, height: 600))

        // Act
        let decision = WindowHitTest.decide(
            ax: .window(pid: 1, containsPoint: false, onScreen: true),
            clickTarget: behind,
            isSystemSurface: isSystem
        )

        // Assert
        XCTAssertEqual(decision, .unresolved(pid: 1))
    }

    func testMenuBarMeansNoWindowEvenOverAWindow() {
        // Arrange: a window of the same app reaches under the menu bar.
        let window = entry(1, CGRect(x: 0, y: 0, width: 800, height: 600))

        // Act
        let decision = WindowHitTest.decide(
            ax: .noWindow(pid: 1, isMenuBar: true),
            clickTarget: window,
            isSystemSurface: isSystem
        )

        // Assert
        XCTAssertEqual(decision, .nothing)
    }

    func testWindowlessElementOverAnOrdinaryWindowOfTheSameAppMatchesFrames() {
        // Arrange: web content that does not report its window.
        let window = entry(1, CGRect(x: 0, y: 0, width: 800, height: 600))

        // Act
        let decision = WindowHitTest.decide(
            ax: .noWindow(pid: 1, isMenuBar: false),
            clickTarget: window,
            isSystemSurface: isSystem
        )

        // Assert
        XCTAssertEqual(decision, .matchFrames(window))
    }

    func testWindowlessElementOfAnotherAppIsNoWindow() {
        // Arrange: the Dock (pid 9) answers; the click target is the Dock's
        // own window, or a window of another app.
        let dock = entry(9, CGRect(x: 0, y: 850, width: 1440, height: 50), layer: 20)
        let window = entry(1, CGRect(x: 0, y: 0, width: 800, height: 900))

        // Act
        let onDockWindow = WindowHitTest.decide(ax: .noWindow(pid: 9, isMenuBar: false), clickTarget: dock, isSystemSurface: isSystem)
        let onOtherApp = WindowHitTest.decide(ax: .noWindow(pid: 9, isMenuBar: false), clickTarget: window, isSystemSurface: isSystem)

        // Assert
        XCTAssertEqual(onDockWindow, .nothing)
        XCTAssertEqual(onOtherApp, .nothing)
    }

    func testWindowlessElementOverAPanelOfTheSameAppIsUnresolved() {
        // Arrange
        let panel = entry(1, CGRect(x: 0, y: 0, width: 400, height: 300), layer: 3)

        // Act
        let decision = WindowHitTest.decide(ax: .noWindow(pid: 1, isMenuBar: false), clickTarget: panel, isSystemSurface: isSystem)

        // Assert
        XCTAssertEqual(decision, .unresolved(pid: 1))
    }

    func testWithoutAccessibilityAPanelOnTheStatusItemLayerIsUnresolved() {
        // Arrange: an app's own panel at the status item level (25).
        let panel = entry(5, CGRect(x: 600, y: 0, width: 300, height: 200), layer: 25)

        // Act
        let decision = WindowHitTest.decide(ax: .none, clickTarget: panel, isSystemSurface: isSystem)

        // Assert
        XCTAssertEqual(decision, .unresolved(pid: 5))
    }

    func testWithoutAccessibilityAnOrdinaryClickTargetMatchesFrames() {
        // Arrange
        let window = entry(1, CGRect(x: 0, y: 0, width: 800, height: 600))

        // Act
        let decision = WindowHitTest.decide(ax: .none, clickTarget: window, isSystemSurface: isSystem)

        // Assert
        XCTAssertEqual(decision, .matchFrames(window))
    }

    func testWithoutAccessibilityAPanelIsUnresolved() {
        // Arrange: a floating panel (layer 3) of a hung app over another app's window.
        let panel = entry(5, CGRect(x: 0, y: 0, width: 400, height: 300), layer: 3)

        // Act
        let decision = WindowHitTest.decide(ax: .none, clickTarget: panel, isSystemSurface: isSystem)

        // Assert
        XCTAssertEqual(decision, .unresolved(pid: 5))
    }

    func testWithoutAccessibilityAnAppWindowOnTheMenuBarLayerIsUnresolved() {
        // Arrange: an app (pid 4) puts a window on the menu bar's layer.
        let window = entry(4, CGRect(x: 0, y: 100, width: 400, height: 300), layer: 24)

        // Act
        let decision = WindowHitTest.decide(ax: .none, clickTarget: window, isSystemSurface: isSystem)

        // Assert
        XCTAssertEqual(decision, .unresolved(pid: 4))
    }

    func testWithoutAccessibilityTheDockOrMenuBarIsNoWindow() {
        // Arrange
        let menuBar = entry(0, CGRect(x: 0, y: 0, width: 1440, height: 33), layer: 24)

        // Act
        let onMenuBar = WindowHitTest.decide(ax: .none, clickTarget: menuBar, isSystemSurface: isSystem)
        let onDesktop = WindowHitTest.decide(ax: .none, clickTarget: nil, isSystemSurface: isSystem)

        // Assert
        XCTAssertEqual(onMenuBar, .nothing)
        XCTAssertEqual(onDesktop, .nothing)
    }

    // MARK: - hasWindow

    func testHasWindowOnAnyLayerOfThatApp() {
        // Arrange: a floating panel (layer 3) of app 5 over a window of app 1.
        let panel = entry(5, CGRect(x: 0, y: 0, width: 400, height: 300), layer: 3)
        let window = entry(1, CGRect(x: 0, y: 0, width: 800, height: 600))
        let point = CGPoint(x: 100, y: 100)

        // Act
        let panelApp = WindowHitTest.hasWindow(of: 5, containing: point, in: [panel, window])
        let otherApp = WindowHitTest.hasWindow(of: 7, containing: point, in: [panel, window])

        // Assert
        XCTAssertTrue(panelApp)
        XCTAssertFalse(otherApp)
    }

    func testHasWindowIgnoresWindowsElsewhereAndTransparentOnes() {
        // Arrange: app 1's only windows are beside the point or invisible.
        let beside = entry(1, CGRect(x: 1000, y: 0, width: 400, height: 300))
        let invisible = entry(1, CGRect(x: 0, y: 0, width: 400, height: 300), alpha: 0)

        // Act
        let result = WindowHitTest.hasWindow(of: 1, containing: CGPoint(x: 100, y: 100), in: [beside, invisible])

        // Assert
        XCTAssertFalse(result)
    }

    // MARK: - matchingIndex

    func testMatchesFrameWithinTolerance() {
        // Arrange
        let bounds = CGRect(x: 100, y: 50, width: 800, height: 600)
        let frames: [CGRect?] = [
            CGRect(x: 0, y: 25, width: 1440, height: 875),
            CGRect(x: 101, y: 49, width: 800, height: 601)
        ]

        // Act
        let index = WindowHitTest.matchingIndex(for: bounds, in: frames)

        // Assert
        XCTAssertEqual(index, 1)
    }

    func testRightEdgeCountsTowardsTheTolerance() {
        // Arrange: left edge 1 pt off and width 2 pt off put the right edge 3 pt off.
        let bounds = CGRect(x: 100, y: 50, width: 800, height: 600)
        let frames: [CGRect?] = [CGRect(x: 101, y: 50, width: 802, height: 600)]

        // Act
        let index = WindowHitTest.matchingIndex(for: bounds, in: frames)

        // Assert
        XCTAssertNil(index)
    }

    func testTwoFramesWithinToleranceAreAmbiguous() {
        // Arrange
        let bounds = CGRect(x: 100, y: 50, width: 800, height: 600)
        let frames: [CGRect?] = [
            CGRect(x: 101, y: 51, width: 800, height: 600),
            bounds
        ]

        // Act
        let index = WindowHitTest.matchingIndex(for: bounds, in: frames)

        // Assert: frames alone cannot say which one is on top.
        XCTAssertNil(index)
    }

    func testFrameOutsideToleranceDoesNotMatch() {
        // Arrange
        let bounds = CGRect(x: 100, y: 50, width: 800, height: 600)
        let frames: [CGRect?] = [CGRect(x: 100, y: 50, width: 803, height: 600)]

        // Act
        let index = WindowHitTest.matchingIndex(for: bounds, in: frames)

        // Assert
        XCTAssertNil(index)
    }

    func testNilFramesAreSkipped() {
        // Arrange: frames that could not be read do not count as candidates.
        let bounds = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let frames: [CGRect?] = [nil, bounds, nil]

        // Act
        let index = WindowHitTest.matchingIndex(for: bounds, in: frames)

        // Assert
        XCTAssertEqual(index, 1)
    }
}
