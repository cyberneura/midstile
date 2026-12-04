import AppKit
import MidstileCore

/// The window under the mouse pointer. Two hit tests that skip click-through
/// windows are asked (Accessibility's element at the point, and the window a
/// click there would reach) and MidstileCore's `WindowHitTest.decide`
/// combines them.
enum PointerWindow {
    enum Hit {
        /// The window under the pointer.
        case window(AXWindow)
        /// No window is under the pointer: the desktop, the Dock, the menu
        /// bar or a status item.
        case nothing
        /// Something is under the pointer but which window it is could not be
        /// established. Acting on some other window instead would surprise
        /// the user, so callers should not fall back.
        case unresolved(pid: pid_t?)
    }

    /// How many parents are followed from the element at the point to find
    /// its window, for elements that do not report their window directly.
    private static let maximumParentDepth = 30

    /// The pointer location in AX coordinates, which CGWindowList bounds
    /// share (top-left origin of the primary display).
    static func location() -> CGPoint? {
        CGEvent(source: nil)?.location
    }

    /// The window at `point`, a location from `location()`.
    static func find(at point: CGPoint) -> Hit {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else {
            logger.info("could not read the window list")
            return .unresolved(pid: nil)
        }
        let entries = list.compactMap(entry(from:))
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // Over one of Midstile's own windows (About, licenses) the user means
        // no other window; the frontmost app's window is the target, as before
        // this lookup existed. Looking through to the window hidden behind
        // would act on something the user cannot see.
        let target = clickTarget(at: point, in: entries)
        if target?.pid == ownPID { return .nothing }

        var answer = WindowHitTest.AXAnswer.none
        var axWindow: AXWindow?
        if let element = AX.element(at: point), let pid = AX.pid(of: element) {
            if pid == ownPID { return .nothing }
            if let windowElement = window(of: element) {
                let window = AXWindow(element: windowElement, pid: pid)
                axWindow = window
                answer = .window(
                    pid: pid,
                    containsPoint: window.frame?.contains(point) ?? false,
                    onScreen: WindowHitTest.hasWindow(of: pid, containing: point, in: entries)
                )
            } else {
                answer = .noWindow(pid: pid, isMenuBar: isMenuBar(element))
            }
        }

        // The Dock and the menu bar, by layer and by owner: apps can put
        // ordinary windows on the menu bar's layer (Electron allows it), and
        // put panels of their own on the status item layer, so status items
        // are recognised by their AX role instead.
        let systemLevels: Set<Int> = [
            Int(CGWindowLevelForKey(.dockWindow)),
            Int(CGWindowLevelForKey(.mainMenuWindow))
        ]
        let systemPIDs = Set(
            list.filter { ($0[kCGWindowOwnerName as String] as? String) == "Window Server" }
                .compactMap { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value }
            + NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").map(\.processIdentifier)
        )
        let decision = WindowHitTest.decide(ax: answer, clickTarget: target) { entry in
            systemLevels.contains(entry.layer) && systemPIDs.contains(entry.pid)
        }
        switch decision {
        case .accessibilityWindow:
            guard let axWindow else { return .unresolved(pid: nil) }
            return .window(axWindow)
        case .matchFrames(let entry):
            let windows = AXWindow.windows(pid: entry.pid)
            if let index = WindowHitTest.matchingIndex(for: entry.bounds, in: windows.map(\.frame)) {
                return .window(windows[index])
            }
            logger.info("no AX window matches the window under the pointer")
            return .unresolved(pid: entry.pid)
        case .nothing:
            return .nothing
        case .unresolved(let pid):
            logger.info("the window under the pointer could not be identified")
            return .unresolved(pid: pid)
        }
    }

    /// The window a click at `point` would reach.
    /// `NSWindow.windowNumber(at:belowWindowWithWindowNumber:)` leaves out
    /// windows that ignore the mouse, unlike a walk down the window list.
    private static func clickTarget(at point: CGPoint, in entries: [WindowListEntry]) -> WindowListEntry? {
        guard let primary = NSScreen.screens.first else { return nil }
        let cocoaPoint = CoordinateConverter.cocoaRect(
            fromAX: CGRect(origin: point, size: .zero),
            primaryScreenHeight: primary.frame.maxY
        ).origin
        let number = NSWindow.windowNumber(at: cocoaPoint, belowWindowWithWindowNumber: 0)
        guard number > 0 else { return nil }
        return entries.first { $0.number == number }
    }

    private static func isMenuBar(_ element: AXUIElement) -> Bool {
        let role = AX.string(element, kAXRoleAttribute as String)
        return role == (kAXMenuBarRole as String) || role == (kAXMenuBarItemRole as String)
    }

    /// The window an element belongs to: the element itself if it is one,
    /// its AXWindow attribute, or the nearest window among its parents. Over
    /// a sheet this is the sheet's parent window, which is the one to move.
    private static func window(of element: AXUIElement) -> AXUIElement? {
        var current: AXUIElement? = element
        for _ in 0..<maximumParentDepth {
            guard let candidate = current else { return nil }
            if AX.string(candidate, kAXRoleAttribute as String) == (kAXWindowRole as String) {
                return candidate
            }
            if let window = AX.element(candidate, kAXWindowAttribute as String) {
                return window
            }
            current = AX.element(candidate, kAXParentAttribute as String)
        }
        return nil
    }

    private static func entry(from info: [String: Any]) -> WindowListEntry? {
        guard let number = (info[kCGWindowNumber as String] as? NSNumber)?.intValue,
              let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
              let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)
        else { return nil }
        let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
        return WindowListEntry(number: number, pid: pid, layer: layer, bounds: bounds, alpha: alpha)
    }
}
