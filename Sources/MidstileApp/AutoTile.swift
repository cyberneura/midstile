import AppKit
import ApplicationServices
import MidstileCore

/// Keeps the windows of the displays chosen in `AutoTileSettings` tiled.
///
/// Nothing is polled: Accessibility notifications of the running apps and a
/// few of the workspace start a short timer, and when it fires only the apps
/// that reported something are read. With no display switched on there are no
/// observers at all.
@MainActor
final class AutoTile {
    private struct ElementKey: Hashable {
        let element: AXUIElement

        static func == (a: ElementKey, b: ElementKey) -> Bool { CFEqual(a.element, b.element) }
        func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
    }

    private struct TrackedWindow {
        let id: Int
        let window: AXWindow
        /// Whether the window itself reports that it is gone or minimized.
        var isObserved = false
        /// Asked until it is true: a window can be fixed for a while, such as
        /// in full screen.
        var isResizable = false
        /// nil while the window is not one to tile.
        var frame: CGRect?
        /// False when the app did not answer the last time.
        var isCurrent = false
    }

    private final class TrackedApp {
        let app: NSRunningApplication
        let observer: AXObserver
        var windows: [ElementKey: TrackedWindow] = [:]
        var needsReading = true

        init(app: NSRunningApplication, observer: AXObserver) {
            self.app = app
            self.observer = observer
        }
    }

    private static let defaultsKey = "autoTile"
    /// Waits for a burst of notifications (an animation, an app opening
    /// several windows) to end, but not for longer than `longestDelay`.
    private static let delay: TimeInterval = 0.15
    private static let longestDelay: TimeInterval = 1
    /// macOS moves windows between displays after it has reported a change.
    private static let displayChangeDelay: TimeInterval = 1

    /// An app that does not answer is asked again after 1, 2, 4 and 8 s, then
    /// only when it reports something or is activated.
    private static let maximumRetries = 4
    /// While the mouse button is down nothing is tiled.
    private static let mouseDownDelay: TimeInterval = 0.5

    /// Also called when a display comes or goes.
    var onChange: (() -> Void)?

    private(set) var settings: AutoTileSettings
    private let windowManager: WindowManager
    private var tiler = AutoTiler()
    private var apps: [pid_t: TrackedApp] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private(set) var isRunning = false
    private var retries: [pid_t: Int] = [:]
    private var nextID = 0

    private var firstRequest: TimeInterval?
    private var dueAt: TimeInterval = 0
    private var timerDueAt: TimeInterval?
    private var timerNumber = 0
    private var holdUntil: TimeInterval = 0

    /// The windows that moved while the mouse button was down.
    private var dragged: [ElementKey: pid_t] = [:]
    private var mouseUpMonitor: Any?
    private var lastMouseUp: TimeInterval = 0

    init(windowManager: WindowManager) {
        self.windowManager = windowManager
        settings = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(AutoTileSettings.self, from: $0) } ?? AutoTileSettings()
        windowManager.onIdle = { [weak self] in
            guard let self, self.isRunning, self.firstRequest != nil else { return }
            self.schedule()
        }
        windowManager.isAutoTiled = { [weak self] screen, pid in
            guard let self, self.settings[Displays.key(of: screen)].isOn else { return false }
            return !self.settings.leavesAlone(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
        }
    }

    // MARK: - Settings

    var isAnyDisplayOn: Bool {
        NSScreen.screens.contains { settings[Displays.key(of: $0)].isOn }
    }

    /// An app as the settings name it, nil for one Auto Tile does not look at
    /// or that has no bundle identifier to know it by.
    nonisolated static func app(_ app: NSRunningApplication) -> AutoTileSettings.App? {
        guard app.activationPolicy == .regular, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let id = app.bundleIdentifier
        else { return nil }
        return .init(id: id, name: app.localizedName ?? id)
    }

    func update(_ change: (inout AutoTileSettings) -> Void) {
        let old = settings
        change(&settings)
        guard settings != old else { return }
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
        // What is known of an app that did not answer can be out of date.
        if settings.appsLeftAlone != old.appsLeftAlone { readAllApps() }
        refresh()
        onChange?()
    }

    /// Starts or stops to match the settings, the displays and the
    /// Accessibility permission.
    func refresh() {
        guard isAnyDisplayOn, AX.isTrusted(prompt: false) else {
            stop()
            return
        }
        start()
        schedule()
    }

    func displaysChanged() {
        refresh()
        if isRunning {
            readAllApps()
            holdUntil = Self.now + Self.displayChangeDelay
            schedule()
        }
        onChange?()
    }

    // MARK: - Observing

    private func start() {
        guard !isRunning else { return }
        isRunning = true
        logger.info("auto tile started")
        for app in NSWorkspace.shared.runningApplications { track(app) }

        let center = NSWorkspace.shared.notificationCenter
        func observe(_ name: Notification.Name, _ handler: @escaping @MainActor (AutoTile, NSRunningApplication?) -> Void) {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    guard let self else { return }
                    handler(self, app)
                }
            })
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            observe(name) { controller, app in
                guard let app else { return }
                let pid = app.processIdentifier
                if let tracked = controller.apps[pid] {
                    guard controller.retries.removeValue(forKey: pid) != nil else { return }
                    tracked.needsReading = true
                } else if !controller.track(app) {
                    return
                }
                controller.schedule()
            }
        }
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            observe(name) { controller, app in
                guard let app, let tracked = controller.apps[app.processIdentifier] else { return }
                tracked.needsReading = true
                controller.schedule()
            }
        }
        observe(NSWorkspace.didTerminateApplicationNotification) { controller, app in
            guard let app else { return }
            controller.retries[app.processIdentifier] = nil
            guard let tracked = controller.apps.removeValue(forKey: app.processIdentifier) else { return }
            controller.stopObserving(tracked)
            controller.schedule()
        }
        observe(NSWorkspace.activeSpaceDidChangeNotification) { controller, _ in
            controller.tiler.spaceDidChange()
            controller.readAllApps()
            controller.schedule()
        }
    }

    private func stop() {
        guard isRunning else { return }
        isRunning = false
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers = []
        apps.values.forEach(stopObserving)
        apps = [:]
        retries = [:]
        tiler = AutoTiler()
        firstRequest = nil
        endDrag()
        logger.info("auto tile stopped")
    }

    private func readAllApps() {
        apps.values.forEach { $0.needsReading = true }
    }

    @discardableResult
    private func track(_ app: NSRunningApplication) -> Bool {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != ProcessInfo.processInfo.processIdentifier, apps[pid] == nil else { return false }
        var created: AXObserver?
        let error = AXObserverCreate(pid, { _, element, name, context in
            guard let context else { return }
            let controller = Unmanaged<AutoTile>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { controller.received(name as String, from: element) }
        }, &created)
        guard error == .success, let observer = created else {
            retry(pid)
            return false
        }
        let element = AX.application(pid)
        // A window is resized or moved in the app's name, but only the window
        // itself reports that it is minimized or gone (see `read`).
        for name in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification] {
            let error = AXObserverAddNotification(observer, element, name as CFString, context)
            // An app that does not know one of them still reports the others.
            guard error == .success || error == .notificationUnsupported else {
                logger.info("auto tile: pid \(pid, privacy: .public) cannot be observed (\(error.rawValue, privacy: .public))")
                // Common right after the app's launch.
                retry(pid)
                return false
            }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        apps[pid] = TrackedApp(app: app, observer: observer)
        return true
    }

    private func retry(_ pid: pid_t) {
        let count = retries[pid, default: 0]
        guard count < Self.maximumRetries else { return }
        retries[pid] = count + 1
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(1 << count)) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, self.retries[pid] != nil else { return }
                if let tracked = self.apps[pid] {
                    tracked.needsReading = true
                } else {
                    guard let app = NSRunningApplication(processIdentifier: pid), self.track(app) else { return }
                }
                self.schedule()
            }
        }
    }

    private func stopObserving(_ tracked: TrackedApp) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(tracked.observer), .commonModes)
    }

    /// The controller lives as long as the app.
    private var context: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    /// Called many times a second while a window is dragged, so it must not
    /// ask the app anything.
    private func received(_ name: String, from element: AXUIElement) {
        guard isRunning, let pid = AX.pid(of: element), let tracked = apps[pid] else { return }
        // A window that is left alone has no tile to change.
        if name == kAXWindowMovedNotification || name == kAXWindowResizedNotification,
           !settings.leavesAlone(tracked.app.bundleIdentifier) {
            if Self.isMouseDown {
                dragged[ElementKey(element: element)] = pid
                waitForMouseUp()
                return
            }
            if isRightAfterDrag {
                // The app reported a quick drag only once it was over.
                dragged[ElementKey(element: element)] = pid
                finishDrag()
                return
            }
        }
        tracked.needsReading = true
        retries[pid] = nil
        schedule()
    }

    // MARK: - Dragging

    private static var isMouseDown: Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    private var isRightAfterDrag: Bool {
        func age(_ type: CGEventType) -> TimeInterval {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
        }
        let mouseUp = age(.leftMouseUp)
        // The tiles moved after a drop report it too.
        guard Self.now - mouseUp > lastMouseUp else { return false }
        return mouseUp < 0.3 && age(.leftMouseDragged) < 0.5
    }

    private func waitForMouseUp() {
        guard mouseUpMonitor == nil else { return }
        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishDrag() }
        }
        // The monitor misses a button that was let go before it was there, or
        // over one of Midstile's own windows. `tile` looks for itself.
        schedule()
    }

    private func finishDrag() {
        let windows = dragged
        endDrag()
        guard isRunning, !windows.isEmpty else { return }
        lastMouseUp = Self.now
        for pid in windows.values { apps[pid]?.needsReading = true }
        schedule()
        // An action under way, or macOS after a change of the displays,
        // decides where the window goes.
        guard !windowManager.isBusy, Self.now >= holdUntil, let pointer = PointerWindow.location() else { return }
        let previous = windows.map { key, pid in (key, pid, apps[pid]?.windows[key]?.frame) }
        for pid in Set(windows.values) { apps[pid].map(read) }
        let displays = displays()
        for (key, pid, previous) in previous {
            guard let app = apps[pid], !settings.leavesAlone(app.app.bundleIdentifier),
                  let tracked = app.windows[key], tracked.isCurrent, let frame = tracked.frame
            else { continue }
            tiler.drop(.init(id: tracked.id, pid: pid, frame: frame), previous: previous, at: pointer, displays: displays)
        }
    }

    private func endDrag() {
        dragged = [:]
        if let mouseUpMonitor { NSEvent.removeMonitor(mouseUpMonitor) }
        mouseUpMonitor = nil
    }

    // MARK: - Tiling

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func schedule() {
        let now = Self.now
        let first = firstRequest ?? now
        firstRequest = first
        dueAt = max(min(now + Self.delay, first + Self.longestDelay), now, holdUntil)
        setTimer()
    }

    /// One timer counts at a time. It is set again when it fires too early,
    /// and replaced only when it would fire too late.
    private func setTimer() {
        if let timerDueAt, timerDueAt <= dueAt { return }
        timerDueAt = dueAt
        timerNumber += 1
        let number = timerNumber
        DispatchQueue.main.asyncAfter(deadline: .now() + max(dueAt - Self.now, 0)) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.timerNumber == number else { return }
                self.timerDueAt = nil
                guard self.isRunning, self.firstRequest != nil else { return }
                if Self.now < self.dueAt - 0.005 {
                    self.setTimer()
                } else {
                    self.tile()
                }
            }
        }
    }

    private func tile() {
        // Its windows are on their way, also in and out of full screen;
        // `onIdle` comes back here.
        guard !windowManager.isBusy else { return }
        // A drag can have begun without a report of it yet.
        guard !waitsForMouse() else { return }
        finishDrag()
        for tracked in apps.values where tracked.needsReading { read(tracked) }
        // Reading takes a while when an app is slow.
        guard !waitsForMouse() else { return }
        firstRequest = nil

        var windows: [AutoTiler.Window] = []
        var places: [Int: (app: TrackedApp, key: ElementKey)] = [:]
        // The windows of an app that is left alone are read all the same, so
        // that they are known once it no longer is.
        for (pid, tracked) in apps where !settings.leavesAlone(tracked.app.bundleIdentifier) {
            for (key, window) in tracked.windows {
                guard let frame = window.frame else { continue }
                windows.append(.init(id: window.id, pid: pid, frame: frame, isCurrent: window.isCurrent))
                places[window.id] = (tracked, key)
            }
        }
        // Dictionaries have no order of their own.
        windows.sort { $0.id < $1.id }
        let placements = tiler.plan(windows: windows, displays: displays(), now: Self.now)
        for placement in placements {
            guard let (tracked, key) = places[placement.id], let entry = tracked.windows[key], let before = entry.frame else { continue }
            let window = entry.window
            guard let reached = place(window, as: placement, before: before) else {
                tiler.didPlace(placement.id, reached: nil)
                tracked.windows[key]?.isCurrent = false
                retry(tracked.app.processIdentifier)
                continue
            }
            tiler.didPlace(placement.id, reached: reached)
            tracked.windows[key]?.frame = reached
        }
        if !placements.isEmpty {
            logger.info("auto tile moved \(placements.count, privacy: .public) windows")
        }
    }

    /// Returns where the window is afterwards; nil when the app refused a
    /// step or did not answer.
    private func place(_ window: AXWindow, as placement: AutoTiler.Placement, before: CGRect) -> CGRect? {
        guard window.setFrame(placement.frame), let reached = window.frame else { return nil }
        guard let origin = AutoTiler.origin(for: placement, before: before, reached: reached) else { return reached }
        return window.setPosition(origin) ? window.frame : nil
    }

    private func waitsForMouse() -> Bool {
        guard Self.isMouseDown else { return false }
        dueAt = Self.now + Self.mouseDownDelay
        setTimer()
        return true
    }

    private func read(_ tracked: TrackedApp) {
        tracked.needsReading = false
        let pid = tracked.app.processIdentifier
        guard !tracked.app.isHidden else {
            tracked.windows = tracked.windows.mapValues { window in
                var window = window
                window.frame = nil
                return window
            }
            return
        }
        // An app that does not answer keeps the windows it had: without them
        // all the others would be tiled anew, and again when it answers.
        guard let list = AXWindow.windowsIfAnswered(pid: pid) else {
            for key in tracked.windows.keys { tracked.windows[key]?.isCurrent = false }
            retry(pid)
            return
        }
        var windows: [ElementKey: TrackedWindow] = [:]
        var isComplete = true
        for window in list {
            let key = ElementKey(element: window.element)
            var entry = tracked.windows[key] ?? newWindow(window)
            if !read(&entry, of: tracked) { isComplete = false }
            windows[key] = entry
        }
        tracked.windows = windows
        if isComplete {
            retries[pid] = nil
        } else {
            retry(pid)
        }
    }

    /// Returns false when the app did not answer.
    private func read(_ entry: inout TrackedWindow, of tracked: TrackedApp) -> Bool {
        if !entry.isObserved { entry.isObserved = observe(entry.window, of: tracked) }
        entry.isCurrent = false
        guard let state = entry.window.state() else { return false }
        if state.isTileable, !entry.isResizable {
            guard let isResizable = entry.window.isResizable else { return false }
            entry.isResizable = isResizable
        }
        entry.frame = state.isTileable && entry.isResizable ? state.frame : nil
        entry.isCurrent = true
        return entry.isObserved
    }

    private func newWindow(_ window: AXWindow) -> TrackedWindow {
        nextID += 1
        return TrackedWindow(id: nextID, window: window)
    }

    private func observe(_ window: AXWindow, of tracked: TrackedApp) -> Bool {
        [kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification].allSatisfy { name in
            let error = AXObserverAddNotification(tracked.observer, window.element, name as CFString, context)
            return [.success, .notificationAlreadyRegistered, .notificationUnsupported].contains(error)
        }
    }

    private func displays() -> [AutoTiler.Display] {
        let screens = NSScreen.screens
        return zip(screens, Displays.layout(of: screens)).map { screen, layout in
            let key = Displays.key(of: screen)
            return AutoTiler.Display(
                key: key,
                frame: layout.frame,
                area: settings.area(for: key, visibleFrame: layout.visibleFrame)
            )
        }
    }
}
