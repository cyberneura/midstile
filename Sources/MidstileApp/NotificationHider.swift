import AppKit
import ApplicationServices
import MidstileCore

/// Moves the window with macOS's notifications off the displays and back.
/// Notification Center is only observed while they are hidden.
@MainActor
final class NotificationHider {
    private static let bundleIdentifier = "com.apple.notificationcenterui"
    /// Of the subroles of a banner, an alert and a stack of either.
    private static let subrolePrefix = "AXNotificationCenter"
    /// One change is reported many times over.
    private static let delay: TimeInterval = 0.1
    private static let retryDelay: TimeInterval = 1

    enum Outcome {
        case hidden
        case nothingToHide
        case failed
    }

    /// Set while the notifications are hidden, and until they are seen to be
    /// back.
    private var observer: AXObserver?
    private var known: Set<String> = []
    private var isBringingBack = false
    private var isUpdatePending = false

    /// Read anew, for a menu about to show it.
    var isHidden: Bool {
        update()
        return observer != nil || isBringingBack
    }

    func hide() -> Outcome {
        guard !isHidden else { return .hidden }
        guard let pid = Self.pid(), let before = Self.windows(pid: pid) else { return .failed }
        guard !before.isEmpty else { return .nothingToHide }
        guard startObserving(pid) else { return .failed }
        // Only what was there before the observer: one that arrives from here
        // on counts as new, whether or not its report is received.
        known = before.reduce(into: []) { $0.formUnion($1.state.notifications) }
        for (window, state) in before {
            window.setPosition(NotificationHiding.hiddenOrigin(for: state.origin))
        }
        update()
        return observer == nil ? .failed : .hidden
    }

    /// Also brings back a window that an earlier run of Midstile left hidden.
    /// Tries again later when Notification Center does not answer.
    func show() {
        isBringingBack = true
        update()
    }

    /// For the end of the app, when there is no later.
    func showBeforeQuitting() {
        for _ in 0..<3 {
            show()
            guard isBringingBack else { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    private func update() {
        guard observer != nil || isBringingBack else { return }
        guard let pid = Self.pid() else {
            finish()
            return
        }
        guard var windows = Self.windows(pid: pid) else {
            scheduleUpdate(after: Self.retryDelay)
            return
        }
        if !isBringingBack {
            switch NotificationHiding.step(known: known, windows: windows.map(\.state)) {
            case .keepHidden: return
            case .finished:
                finish()
                return
            case .showAgain: isBringingBack = true
            }
        }
        let hidden = windows.filter { NotificationHiding.isHidden($0.state.origin) }
        if !hidden.isEmpty {
            for (window, state) in hidden {
                window.setPosition(NotificationHiding.shownOrigin(for: state.origin))
            }
            windows = Self.windows(pid: pid) ?? hidden
        }
        guard !windows.contains(where: { NotificationHiding.isHidden($0.state.origin) }) else {
            logger.error("notifications could not be brought back yet")
            scheduleUpdate(after: Self.retryDelay)
            return
        }
        finish()
    }

    private func finish() {
        isBringingBack = false
        stopObserving()
    }

    private func scheduleUpdate(after delay: TimeInterval) {
        guard !isUpdatePending else { return }
        isUpdatePending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                self?.isUpdatePending = false
                self?.update()
            }
        }
    }

    // MARK: - Notification Center

    private static func pid() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first?.processIdentifier
    }

    /// The windows with notifications in them, and any that is hidden. nil
    /// when not everything could be read: a part would look as if the rest
    /// had gone.
    private static func windows(pid: pid_t) -> [(window: AXWindow, state: NotificationHiding.Window)]? {
        guard let windows = AXWindow.windowsIfAnswered(pid: pid) else { return nil }
        var result: [(window: AXWindow, state: NotificationHiding.Window)] = []
        for window in windows {
            guard let origin = window.frame?.origin,
                  let notifications = notifications(in: window.element, depth: 0)
            else { return nil }
            // Desktop widgets are windows of Notification Center too.
            guard !notifications.isEmpty || NotificationHiding.isHidden(origin) else { continue }
            result.append((window, NotificationHiding.Window(origin: origin, notifications: notifications)))
        }
        return result
    }

    private static func notifications(in element: AXUIElement, depth: Int) -> Set<String>? {
        // They are four levels down on macOS 27.
        guard depth < 8 else { return [] }
        guard let values = AX.attributes(element, [
            kAXSubroleAttribute as String, kAXIdentifierAttribute as String, kAXChildrenAttribute as String
        ]) else { return nil }
        let subrole = values[0] as? String ?? ""
        let children = (values[2] as? [AXUIElement] ?? []).map(AX.withTimeout)
        if subrole.hasPrefix(subrolePrefix) {
            // One without an identifier cannot be told from a new one.
            let identifier = values[1] as? String ?? UUID().uuidString
            guard subrole.hasSuffix("Stack") else { return [identifier] }
            // Not measured: whether a stack changes its identifier when one
            // is added. Its texts are those of the newest.
            var parts = [identifier]
            for child in children {
                guard let text = AX.attributes(child, [kAXValueAttribute as String]) else { return nil }
                if let text = text[0] as? String { parts.append(text) }
            }
            return [parts.joined(separator: "\n")]
        }
        var result: Set<String> = []
        for child in children {
            guard let found = notifications(in: child, depth: depth + 1) else { return nil }
            result.formUnion(found)
        }
        return result
    }

    private func startObserving(_ pid: pid_t) -> Bool {
        var created: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, context in
            guard let context else { return }
            let hider = Unmanaged<NotificationHider>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hider.scheduleUpdate(after: NotificationHider.delay) }
        }, &created) == .success, let created else { return false }
        // The hider lives as long as the app.
        let context = Unmanaged.passUnretained(self).toOpaque()
        let app = AX.application(pid)
        for name in [kAXLayoutChangedNotification, kAXWindowCreatedNotification, kAXWindowMovedNotification, kAXUIElementDestroyedNotification] {
            let error = AXObserverAddNotification(created, app, name as CFString, context)
            guard error == .success else {
                logger.error("Notification Center cannot be observed (\(error.rawValue, privacy: .public))")
                return false
            }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        return true
    }

    private func stopObserving() {
        guard let observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = nil
        known = []
    }
}
