import AppKit
import MidstileCore

/// The displays as MidstileCore sees them, converted from NSScreen.
enum Displays {
    struct Numbered {
        let number: Int
        let screen: NSScreen
        let id: CGDirectDisplayID?
        /// In AX coordinates.
        let frame: CGRect
    }

    /// Every display in AX coordinates, in NSScreen.screens order: index 0 is
    /// the primary display, the one with the menu bar at the origin.
    static func current() -> [Screen] {
        layout(of: NSScreen.screens)
    }

    static func layout(of screens: [NSScreen]) -> [Screen] {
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

    static func numbered() -> [Numbered] {
        let screens = NSScreen.screens
        let layout = layout(of: screens)
        return ScreenLayout.ordered(layout).enumerated().map { offset, index in
            let screen = screens[index]
            return Numbered(number: offset + 1, screen: screen, id: id(of: screen), frame: layout[index].frame)
        }
    }

    static func id(of screen: NSScreen) -> CGDirectDisplayID? {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number?.uint32Value
    }

    /// Names a display in the settings. Its ID can change when it is
    /// connected again or the Mac restarts; its UUID does not.
    static func key(of screen: NSScreen) -> String {
        guard let id = id(of: screen) else { return screen.localizedName }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "display-\(id)" }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// The key of the display at a point in AX coordinates, or under the mouse
    /// pointer when nil.
    static func key(at point: CGPoint?) -> String? {
        let screens = NSScreen.screens
        let layout = layout(of: screens)
        let index = point.map { ScreenLayout.screenIndex(for: CGRect(origin: $0, size: CGSize(width: 1, height: 1)), in: layout) }
            ?? indexUnderMouse(in: layout)
        return index.map { key(of: screens[$0]) }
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
