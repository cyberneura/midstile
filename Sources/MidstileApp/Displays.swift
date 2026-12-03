import AppKit
import MidstileCore

/// The displays as MidstileCore sees them, converted from NSScreen.
enum Displays {
    /// Every display in AX coordinates, in NSScreen.screens order: index 0 is
    /// the primary display, the one with the menu bar at the origin.
    static func current() -> [Screen] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        let primaryHeight = primary.frame.maxY
        return screens.map { screen in
            CoordinateConverter.screen(
                cocoaFrame: screen.frame,
                cocoaVisibleFrame: screen.visibleFrame,
                primaryScreenHeight: primaryHeight
            )
        }
    }

    /// The display under the mouse pointer, for actions that have no window to
    /// go by.
    static func indexUnderMouse(in screens: [Screen]) -> Int? {
        let mouse = NSEvent.mouseLocation
        guard let primary = NSScreen.screens.first else { return nil }
        let point = CGRect(x: mouse.x, y: mouse.y, width: 1, height: 1)
        let ax = CoordinateConverter.axRect(fromCocoa: point, primaryScreenHeight: primary.frame.maxY)
        return ScreenLayout.screenIndex(for: ax, in: screens)
    }
}
