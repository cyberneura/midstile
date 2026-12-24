import AppKit
import ApplicationServices
import os

let logger = Logger(subsystem: "com.cyberneura.midstile", category: "midstile")

/// Thin, defensive wrappers over the Accessibility C API. Every call checks its
/// error and turns a failure into nil or false: an app that is busy, hung, or
/// quitting must never take Midstile down with it.
enum AX {
    /// How long a single AX call may wait for the target app. The default is
    /// six seconds, which a hung app would turn into a frozen menu bar.
    static let messagingTimeout: Float = 0.5

    /// Whether Midstile may use the Accessibility API. With `prompt`, macOS
    /// shows its "would like to control this computer" dialog when it may not.
    static func isTrusted(prompt: Bool) -> Bool {
        // The key's value is spelled out: the kAXTrustedCheckOptionPrompt
        // global is a mutable C variable that strict concurrency rejects.
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func application(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard error == .success else { return nil }
        return value
    }

    static func string(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name) as? String
    }

    static func bool(_ element: AXUIElement, _ name: String) -> Bool? {
        guard let value = attribute(element, name) else { return nil }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }

    static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return withTimeout(value as! AXUIElement)
    }

    static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        guard let value = attribute(element, name), CFGetTypeID(value) == CFArrayGetTypeID() else {
            return []
        }
        let array = value as! CFArray
        var result: [AXUIElement] = []
        for index in 0..<CFArrayGetCount(array) {
            guard let raw = CFArrayGetValueAtIndex(array, index) else { continue }
            let item = Unmanaged<CFTypeRef>.fromOpaque(raw).takeUnretainedValue()
            if CFGetTypeID(item) == AXUIElementGetTypeID() {
                result.append(withTimeout(item as! AXUIElement))
            }
        }
        return result
    }

    /// The messaging timeout belongs to each element, not to the app: an
    /// element read from an attribute starts with the six-second default.
    static func withTimeout(_ element: AXUIElement) -> AXUIElement {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    /// The element at a point in AX coordinates, across all apps.
    static func element(at point: CGPoint) -> AXUIElement? {
        let systemWide = withTimeout(AXUIElementCreateSystemWide())
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &element) == .success,
              let element
        else { return nil }
        return withTimeout(element)
    }

    static func pid(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        return pid
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        elements(element, kAXChildrenAttribute as String)
    }

    /// Several attributes in one round trip to the app, in the order asked;
    /// one the element does not have is nil. nil when the app did not answer,
    /// also if only for one of them.
    static func attributes(_ element: AXUIElement, _ names: [String]) -> [CFTypeRef?]? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &values) == .success,
              let values = values as [CFTypeRef]?, values.count == names.count
        else { return nil }
        var result: [CFTypeRef?] = []
        for value in values {
            // One that could not be read is an AXValue holding the error.
            guard CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError else {
                result.append(value)
                continue
            }
            var error = AXError.failure
            AXValueGetValue(value as! AXValue, .axError, &error)
            guard error == .noValue || error == .attributeUnsupported else { return nil }
            result.append(nil)
        }
        return result
    }

    @discardableResult
    static func set(_ element: AXUIElement, _ name: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, name as CFString, value) == .success
    }

    @discardableResult
    static func perform(_ element: AXUIElement, _ action: String) -> Bool {
        AXUIElementPerformAction(element, action as CFString) == .success
    }
}

/// One window of another app, addressed through Accessibility. Positions and
/// sizes are in AX coordinates (top-left origin of the primary display).
struct AXWindow {
    let element: AXUIElement
    let pid: pid_t

    var frame: CGRect? {
        guard let positionValue = AX.attribute(element, kAXPositionAttribute as String),
              let sizeValue = AX.attribute(element, kAXSizeAttribute as String)
        else { return nil }
        return Self.frame(position: positionValue, size: sizeValue)
    }

    private static func frame(position positionValue: CFTypeRef, size sizeValue: CFTypeRef) -> CGRect? {
        guard CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    struct State {
        var frame: CGRect
        /// Standard, and neither minimized nor full screen.
        var isTileable: Bool
    }

    /// What tiling has to know, read at once. nil when it cannot be read.
    func state() -> State? {
        guard let values = AX.attributes(element, [
            kAXPositionAttribute as String, kAXSizeAttribute as String, kAXSubroleAttribute as String,
            kAXMinimizedAttribute as String, Self.fullScreenAttribute
        ]), let position = values[0], let size = values[1], let frame = Self.frame(position: position, size: size)
        else { return nil }
        let isStandard = values[2] as? String == (kAXStandardWindowSubrole as String)
        let isAway = [values[3], values[4]].contains { ($0 as? NSNumber)?.boolValue == true }
        return State(frame: frame, isTileable: isStandard && !isAway && frame.width > 0 && frame.height > 0)
    }

    /// nil when the app did not answer.
    var isResizable: Bool? {
        var settable: DarwinBoolean = false
        switch AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &settable) {
        case .success: return settable.boolValue
        case .noValue, .attributeUnsupported: return false
        default: return nil
        }
    }

    /// Moves and resizes the window. The size is set before and after the
    /// position: shrinking first lets a window that is moving to a smaller
    /// display get there (apps refuse a position that would leave a large
    /// window hanging off every display), and setting it again afterwards
    /// applies the size the old display may have clamped.
    @discardableResult
    func setFrame(_ rect: CGRect) -> Bool {
        var position = rect.origin
        var size = rect.size
        guard let positionValue = AXValueCreate(.cgPoint, &position),
              let sizeValue = AXValueCreate(.cgSize, &size)
        else { return false }
        AX.set(element, kAXSizeAttribute as String, sizeValue)
        let moved = AX.set(element, kAXPositionAttribute as String, positionValue)
        let resized = AX.set(element, kAXSizeAttribute as String, sizeValue)
        if !moved || !resized {
            logger.info("setFrame partly failed (moved: \(moved, privacy: .public), resized: \(resized, privacy: .public))")
        }
        return moved || resized
    }

    /// Moves the window and leaves its size alone.
    @discardableResult
    func setPosition(_ origin: CGPoint) -> Bool {
        var position = origin
        guard let value = AXValueCreate(.cgPoint, &position) else { return false }
        return AX.set(element, kAXPositionAttribute as String, value)
    }

    var isMinimized: Bool {
        AX.bool(element, kAXMinimizedAttribute as String) ?? false
    }

    /// A normal document or app window, as opposed to a panel, sheet, popover,
    /// or the invisible helper windows many apps keep around.
    var isStandard: Bool {
        AX.string(element, kAXSubroleAttribute as String) == (kAXStandardWindowSubrole as String)
    }

    /// AXFullScreen is not in the AX headers but every AppKit window has it.
    static let fullScreenAttribute = "AXFullScreen"

    var isFullScreen: Bool {
        AX.bool(element, Self.fullScreenAttribute) ?? false
    }

    @discardableResult
    func setFullScreen(_ on: Bool) -> Bool {
        let value: CFBoolean = on ? kCFBooleanTrue! : kCFBooleanFalse!
        return AX.set(element, Self.fullScreenAttribute, value)
    }

    var isMain: Bool {
        AX.bool(element, kAXMainAttribute as String) ?? false
    }

    /// Brings the window to the front of its app and makes it the main window,
    /// which the Window menu items act on. Returns whether it reads back as
    /// the main window (false when the window has gone or the app refused).
    @discardableResult
    func raise() -> Bool {
        let yes: CFBoolean = kCFBooleanTrue!
        AX.set(element, kAXMainAttribute as String, yes)
        AX.perform(element, kAXRaiseAction as String)
        return isMain
    }

    /// Raises the window without making it main and without activating its
    /// app. Where it ends up depends on which app is active: see
    /// `WindowStacker`.
    @discardableResult
    func bringForward() -> Bool {
        AX.perform(element, kAXRaiseAction as String)
    }

    /// The window the user is working in: the focused window of the app, or
    /// its main window, or failing both its first standard window.
    static func focused(pid: pid_t) -> AXWindow? {
        let app = AX.application(pid)
        if let window = AX.element(app, kAXFocusedWindowAttribute as String) {
            return AXWindow(element: window, pid: pid)
        }
        if let window = AX.element(app, kAXMainWindowAttribute as String) {
            return AXWindow(element: window, pid: pid)
        }
        return windows(pid: pid).first { $0.isStandard && !$0.isMinimized }
    }

    static func windows(pid: pid_t) -> [AXWindow] {
        AX.elements(AX.application(pid), kAXWindowsAttribute as String).map { AXWindow(element: $0, pid: pid) }
    }

    /// Like `windows(pid:)`, but nil when the app did not answer.
    static func windowsIfAnswered(pid: pid_t) -> [AXWindow]? {
        let app = AX.application(pid)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) {
        case .success:
            return (value as? [AXUIElement])?.map { AXWindow(element: AX.withTimeout($0), pid: pid) }
        case .noValue, .attributeUnsupported:
            return []
        default:
            return nil
        }
    }

    /// Standard, unminimized windows of every visible regular app other than
    /// Midstile itself, with their frames.
    static func allStandardWindows() -> [(window: AXWindow, frame: CGRect)] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var result: [(window: AXWindow, frame: CGRect)] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && !app.isHidden && app.processIdentifier != ownPID {
            for window in windows(pid: app.processIdentifier) where window.isStandard && !window.isMinimized {
                guard let frame = window.frame, frame.width > 0, frame.height > 0 else { continue }
                result.append((window, frame))
            }
        }
        return result
    }
}
