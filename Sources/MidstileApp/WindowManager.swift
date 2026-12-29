import AppKit
import MidstileCore

/// What a single-window action applies to.
enum WindowTarget {
    /// The focused window of this app; nil when there is no app to act on.
    case focusedWindow(pid: pid_t?)
    /// A window picked beforehand, such as the one under the mouse pointer.
    case window(AXWindow)
    /// A window of this app was meant but could not be identified; actions
    /// on a single window do nothing rather than pick another one.
    case unresolved(pid: pid_t?)

    var pid: pid_t? {
        switch self {
        case .focusedWindow(let pid), .unresolved(let pid): return pid
        case .window(let window): return window.pid
        }
    }

    var window: AXWindow? {
        switch self {
        case .focusedWindow(let pid): return pid.flatMap { AXWindow.focused(pid: $0) }
        case .window(let window): return window
        case .unresolved: return nil
        }
    }
}

enum WindowCommand {
    case action(WindowAction)
    case avoidingNotifications(NotificationAvoidingAction)
    case moveToDisplay(CGDirectDisplayID)

    var logName: String {
        switch self {
        case .action(let action): return action.rawValue
        case .avoidingNotifications(let action): return "\(action) avoiding notifications"
        case .moveToDisplay: return "moveToDisplay"
        }
    }
}

/// Carries out a WindowAction against another app's windows. The geometry is
/// decided in MidstileCore; this only reads the windows, asks Core, and writes
/// the answer back through Accessibility.
@MainActor
final class WindowManager {
    private enum DisplayDestination {
        case direction(DisplayDirection)
        case id(CGDirectDisplayID)
    }

    /// How long to wait for a window to leave or enter full screen. The
    /// animation takes about a second; a hung app is given up on after this.
    private let fullScreenTimeout: TimeInterval = 3
    private let pollInterval: UInt64 = 100_000_000 // 0.1 s

    /// Serialises actions: a second shortcut pressed while a full-screen move
    /// is still waiting runs after it rather than interleaving with it.
    private var queue: Task<Void, Never>?
    private var unfinished = 0

    /// Whether an action is under way, or waiting for one that is.
    var isBusy: Bool { unfinished > 0 }
    /// Called when the last action is done.
    var onIdle: (() -> Void)?
    /// Whether Auto Tile keeps the windows of an app tiled on a display.
    var isAutoTiled: ((NSScreen, pid_t) -> Bool)?

    /// What the last action that moved something moved, in one go however
    /// many windows it were. `RestorePoint` names them by their index.
    private var lastMoved: (windows: [AXWindow], point: RestorePoint)?

    func perform(_ command: WindowCommand, target: WindowTarget) {
        let previous = queue
        unfinished += 1
        queue = Task { @MainActor in
            await previous?.value
            await self.run(command, target: target)
            unfinished -= 1
            if unfinished == 0 { onIdle?() }
        }
    }

    private func run(_ command: WindowCommand, target: WindowTarget) async {
        guard AX.isTrusted(prompt: false) else {
            logger.error("\(command.logName, privacy: .public): Accessibility access is not granted")
            NSSound.beep()
            return
        }
        logger.info("action \(command.logName, privacy: .public) target \(target.pid ?? -1, privacy: .public)")
        switch command {
        case .action(.leftHalf):
            await place(.leftHalf, target: target)
        case .action(.rightHalf):
            await place(.rightHalf, target: target)
        case .action(.maximize):
            await place(.maximize, target: target)
        case .avoidingNotifications(.maximize):
            await place(.maximize, target: target, avoidingNotifications: true)
        case .action(.toggleFullScreen):
            toggleFullScreen(target: target)
        case .action(.splitViewLeft):
            await splitView(.left, target: target)
        case .action(.splitViewRight):
            await splitView(.right, target: target)
        case .action(.previousDisplay):
            await moveToDisplay(.direction(.previous), target: target)
        case .action(.nextDisplay):
            await moveToDisplay(.direction(.next), target: target)
        case .moveToDisplay(let id):
            await moveToDisplay(.id(id), target: target)
        case .action(.rescueOffscreenWindows):
            await rescueOffscreenWindows()
        case .action(.tileWindows):
            await arrangeCurrentDisplay(target: target, tile: true)
        case .avoidingNotifications(.tileWindows):
            await arrangeCurrentDisplay(target: target, tile: true, avoidingNotifications: true)
        case .action(.gentleArrange):
            await arrangeCurrentDisplay(target: target, tile: false)
        case .action(.restorePreviousPosition):
            await restorePreviousPosition()
        }
    }

    // MARK: - Restoring

    /// Called when an action has moved windows, with their frames and the
    /// displays from before it. Where the windows ended up is read, not taken
    /// from what was asked for: an app may refuse a size, and a window that is
    /// not where it was left counts as moved by the user. Returns whether any
    /// moved.
    @discardableResult
    private func remember(_ windows: [AXWindow], before: [CGRect], on screens: [Screen]) async -> Bool {
        // Some apps apply a move a moment after they accepted it.
        try? await Task.sleep(nanoseconds: settle)
        let after = currentFrames(of: windows, asking: Set(windows.map(\.pid)))
        guard let point = RestorePoint(before: before, after: after, screens: screens) else { return false }
        lastMoved = (windows, point)
        return true
    }

    /// Puts the windows of the last action back. That is an action of its own
    /// to `remember`, so the next one brings them to where they are now.
    private func restorePreviousPosition() async {
        guard let (windows, point) = lastMoved else {
            logger.info("nothing to restore")
            NSSound.beep()
            return
        }
        let displays = NSScreen.screens
        let screens = Displays.layout(of: displays)
        let moved = point.moves.map { windows[$0.index] }
        let frames = currentFrames(of: moved, asking: Set(moved.map(\.pid)))
        var states: [Int: RestorePoint.Window] = [:]
        for (move, frame) in zip(point.moves, frames) {
            guard let frame else { continue }
            let index = ScreenLayout.screenIndex(for: frame, in: screens)
            let window = windows[move.index]
            let isHidden = NSRunningApplication(processIdentifier: window.pid)?.isHidden ?? true
            states[move.index] = RestorePoint.Window(
                frame: frame,
                isAway: isHidden || window.isMinimized || window.isFullScreen,
                isAutoTiled: index.map { isAutoTiled?(displays[$0], window.pid) ?? false } ?? false
            )
        }
        let targets = point.targets(for: states, in: screens, separateSpaces: NSScreen.screensHaveSeparateSpaces)
        for target in targets {
            windows[target.index].setFrame(target.frame)
        }
        let restored = targets.compactMap { target in
            states[target.index].map { (window: windows[target.index], before: $0.frame) }
        }
        guard await remember(restored.map(\.window), before: restored.map(\.before), on: screens) else {
            logger.info("no window could be restored")
            NSSound.beep()
            return
        }
        logger.info("restored \(self.lastMoved?.point.moves.count ?? 0, privacy: .public) of \(point.moves.count, privacy: .public) windows")
    }

    // MARK: - Single window

    private func resolveWindow(_ target: WindowTarget) -> AXWindow? {
        guard let window = target.window else {
            logger.info("no target window")
            NSSound.beep()
            return nil
        }
        return window
    }

    private func place(_ placement: Placement, target: WindowTarget, avoidingNotifications: Bool = false) async {
        guard let window = resolveWindow(target) else { return }
        // A full-screen window cannot be resized; leave full screen first.
        if window.isFullScreen {
            guard await leaveFullScreen(window) else { return }
        }
        let screens = Displays.current()
        guard let frame = window.frame,
              let index = ScreenLayout.screenIndex(for: frame, in: screens)
        else { return }
        let visibleFrame = screens[index].visibleFrame
        window.setFrame(placement.frame(
            in: avoidingNotifications ? NotificationStrip.areaBeside(in: visibleFrame) : visibleFrame
        ))
        await remember([window], before: [frame], on: screens)
    }

    private func toggleFullScreen(target: WindowTarget) {
        guard let window = resolveWindow(target) else { return }
        if !window.setFullScreen(!window.isFullScreen) {
            logger.info("the window does not support AXFullScreen")
            NSSound.beep()
        }
    }

    private func splitView(_ side: SplitSide, target: WindowTarget) async {
        guard let window = resolveWindow(target) else { return }
        let pid = window.pid
        // The Window menu acts on the app's main window, so make sure that is
        // the one the user meant, and that the app is frontmost.
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        // Pressing the menu item while another window is main would tile that
        // one instead; the plain half acts on this window by its AX element.
        if window.raise() {
            if SplitViewPresser.press(side: side, pid: pid, stillTargeted: { window.isMain }) { return }
            logger.info("Split View menu item not pressed; falling back to a plain half")
        } else {
            logger.info("the window did not become main; falling back to a plain half")
        }
        await place(side == .left ? .leftHalf : .rightHalf, target: .window(window))
    }

    /// Moves the window to the chosen display, keeping its relative
    /// position and size. A full-screen window cannot be moved, so it is taken
    /// out of full screen, moved, and put back:
    ///
    /// 1. set AXFullScreen to false and poll until it reads false
    /// 2. wait for the exit animation to settle so the frame is the restored one
    /// 3. move the restored frame to the target display
    /// 4. set AXFullScreen to true; macOS enters full screen on the display
    ///    the window is now on
    private func moveToDisplay(_ destination: DisplayDestination, target: WindowTarget) async {
        guard let window = resolveWindow(target) else { return }
        let wasFullScreen = window.isFullScreen
        if case .id(let id) = destination {
            let displays = NSScreen.screens
            guard let destinationIndex = displays.firstIndex(where: { Displays.id(of: $0) == id }) else {
                logger.info("the selected display is no longer connected")
                NSSound.beep()
                return
            }
            if wasFullScreen, let frame = window.frame {
                let screens = Displays.layout(of: displays)
                if frame.intersects(screens[destinationIndex].frame),
                   ScreenLayout.screenIndex(for: frame, in: screens) == destinationIndex {
                    return
                }
            }
        }
        if wasFullScreen {
            guard await leaveFullScreen(window) else { return }
        }
        let before = window.frame
        let screens = Displays.current()
        if !moveFrame(of: window, to: destination) {
            logger.info("could not move the window to the requested display")
            NSSound.beep()
        }
        // Also after a failure, which can leave the window changed.
        if let before { await remember([window], before: [before], on: screens) }
        if wasFullScreen {
            await pause(seconds: 0.3)
            window.setFullScreen(true)
            if !(await waitForFullScreen(window, toBe: true)) {
                logger.info("the window did not report full screen again within the timeout")
            }
        }
    }

    private func moveFrame(of window: AXWindow, to destination: DisplayDestination) -> Bool {
        let displays = NSScreen.screens
        let screens = Displays.layout(of: displays)
        guard let frame = window.frame, let from = ScreenLayout.screenIndex(for: frame, in: screens) else { return false }
        let to: Int?
        switch destination {
        case .direction(let direction):
            to = ScreenLayout.neighbor(of: from, in: screens, direction: direction)
        case .id(let id):
            to = displays.firstIndex(where: { Displays.id(of: $0) == id })
        }
        guard let to else { return false }
        if from == to, frame.intersects(screens[to].frame) { return true }
        let moved = ScreenLayout.moveRect(frame, from: screens[from].visibleFrame, to: screens[to].visibleFrame)
        guard window.setFrame(moved), let updated = window.frame else { return false }
        if updated.intersects(screens[to].frame), ScreenLayout.screenIndex(for: updated, in: screens) == to { return true }
        // Some apps accept the size but refuse the position.
        window.setFrame(frame)
        return false
    }

    private func leaveFullScreen(_ window: AXWindow) async -> Bool {
        guard window.setFullScreen(false) else {
            logger.info("could not take the window out of full screen")
            NSSound.beep()
            return false
        }
        guard await waitForFullScreen(window, toBe: false) else {
            logger.info("the window did not leave full screen within the timeout")
            NSSound.beep()
            return false
        }
        // AXFullScreen turns false when the transition starts; the frame is
        // only the restored one once the animation has finished.
        await pause(seconds: 0.7)
        return true
    }

    private func waitForFullScreen(_ window: AXWindow, toBe expected: Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(fullScreenTimeout)
        while Date() < deadline {
            if window.isFullScreen == expected { return true }
            try? await Task.sleep(nanoseconds: pollInterval)
        }
        return window.isFullScreen == expected
    }

    private func pause(seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    // MARK: - Many windows

    /// How long a move takes to show in the window server's list, as a rule.
    private let settle: UInt64 = 100_000_000
    private let readBacks = 3

    private func rescueOffscreenWindows() async {
        let all = AXWindow.allStandardWindows()
        let windows = all.map(\.window)
        var before = all.map(\.frame)
        let screens = Displays.current()
        // A full-screen window is never rescued, but it has to be among the
        // windows the list is compared with.
        var rescues = rescues(of: windows, frames: all.map(\.frame), in: WindowList.onScreen() ?? [])
            .filter { !windows[$0.index].isFullScreen }
        if rescues.contains(where: \.isDisplaced) {
            // A window that is just moving is also in two places for a moment.
            try? await Task.sleep(nanoseconds: settle)
            let found = Set(rescues.map(\.index))
            let frames = currentFrames(of: windows, for: rescues)
            before = zip(frames, before).map { $0 ?? $1 }
            rescues = self.rescues(
                of: windows,
                frames: before,
                in: WindowList.onScreen() ?? []
            ).filter { found.contains($0.index) }
        }
        guard !rescues.isEmpty else {
            logger.info("no off-screen windows")
            NSSound.beep()
            return
        }
        for rescue in rescues {
            if rescue.isDisplaced {
                windows[rescue.index].setPosition(rescue.target.offsetBy(dx: 1, dy: 0).origin)
            } else {
                windows[rescue.index].setFrame(rescue.target)
            }
        }
        let displaced = rescues.filter(\.isDisplaced)
        if !displaced.isEmpty { try? await Task.sleep(nanoseconds: settle) }
        for rescue in displaced {
            windows[rescue.index].setFrame(rescue.target)
        }

        // setFrame reports success when either the size or the position took,
        // so look where the windows actually are.
        var rescued: [AXWindow] = []
        for _ in 0..<readBacks {
            try? await Task.sleep(nanoseconds: settle)
            rescued = confirmed(rescues, of: windows, knownFrames: all.map(\.frame))
            if rescued.count == rescues.count { break }
        }
        await remember(rescues.map { windows[$0.index] }, before: rescues.map { before[$0.index] }, on: screens)
        logger.info("rescued \(rescued.count, privacy: .public) of \(rescues.count, privacy: .public) off-screen windows (\(displaced.count, privacy: .public) displaced)")
        guard !rescued.isEmpty else {
            NSSound.beep()
            return
        }
        await WindowStacker.bringToFront(rescued)
    }

    /// The rescued windows that can be seen to need no rescue any more. One
    /// whose frame cannot be read is not among them, nor is a displaced one
    /// that the list does not have where its app says.
    private func confirmed(
        _ rescues: [OffscreenRescue.Rescue],
        of windows: [AXWindow],
        knownFrames: [CGRect]
    ) -> [AXWindow] {
        let frames = currentFrames(of: windows, for: rescues)
        let entries = WindowList.onScreen() ?? []
        let stillOut = Set(self.rescues(
            of: windows,
            frames: zip(frames, knownFrames).map { $0 ?? $1 },
            in: entries
        ).map(\.index))
        return rescues.filter { rescue in
            guard let frame = frames[rescue.index], frame.width > 0, frame.height > 0 else { return false }
            let window = WindowStacking.Window(pid: windows[rescue.index].pid, frame: frame)
            if rescue.isDisplaced && WindowStacking.backToFront(of: [window], in: entries).isEmpty { return false }
            return !stillOut.contains(rescue.index)
        }.map { windows[$0.index] }
    }

    /// Only the apps with a window to rescue are asked; the list is compared
    /// app by app, so the others do not matter.
    private func currentFrames(of windows: [AXWindow], for rescues: [OffscreenRescue.Rescue]) -> [CGRect?] {
        currentFrames(of: windows, asking: Set(rescues.map { windows[$0.index].pid }))
    }

    /// The frames as they are now, nil where one cannot be read or its app is
    /// not to be asked. An app that lets one read time out is not asked
    /// again: with many windows the timeouts would add up.
    private func currentFrames(of windows: [AXWindow], asking pids: Set<pid_t>) -> [CGRect?] {
        var pids = pids
        return windows.map { window in
            guard pids.contains(window.pid) else { return nil }
            let start = Date()
            let frame = window.frame
            if frame == nil, Date().timeIntervalSince(start) >= TimeInterval(AX.messagingTimeout) * 0.9 {
                pids.remove(window.pid)
            }
            return frame
        }
    }

    private func rescues(
        of windows: [AXWindow],
        frames: [CGRect],
        in entries: [WindowListEntry]
    ) -> [OffscreenRescue.Rescue] {
        OffscreenRescue.rescues(
            of: zip(windows, frames).map { WindowStacking.Window(pid: $0.pid, frame: $1) },
            in: entries,
            visibleFrames: Displays.current().map(\.visibleFrame),
            separateSpaces: NSScreen.screensHaveSeparateSpaces
        )
    }

    /// Tiles (or gently arranges) the windows on the display of the target
    /// window. Only the frontmost-app target falls back to the display under
    /// the mouse when it has no window: for a window picked under the pointer
    /// (or one that could not be identified) the pointer may have moved to
    /// another display since the panel opened.
    private func arrangeCurrentDisplay(target: WindowTarget, tile: Bool, avoidingNotifications: Bool = false) async {
        let screens = Displays.current()
        let frame = target.window?.frame
        let index: Int?
        switch target {
        case .focusedWindow:
            index = frame.flatMap { ScreenLayout.screenIndex(for: $0, in: screens) } ?? Displays.indexUnderMouse(in: screens)
        case .window, .unresolved:
            index = frame.flatMap { ScreenLayout.screenIndex(for: $0, in: screens) }
        }
        guard let index else {
            logger.info("no display to arrange")
            NSSound.beep()
            return
        }
        let visibleFrame = screens[index].visibleFrame
        let area = avoidingNotifications ? NotificationStrip.areaBeside(in: visibleFrame) : visibleFrame
        let windows = AXWindow.allStandardWindows().filter { entry in
            !entry.window.isFullScreen && ScreenLayout.screenIndex(for: entry.frame, in: screens) == index
        }
        guard !windows.isEmpty else {
            NSSound.beep()
            return
        }
        let frames = windows.map(\.frame)
        if tile {
            let moved = zip(windows, GridTiling.tile(frames, in: area)).filter { $0.frame != $1 }
            for (entry, target) in moved {
                entry.window.setFrame(target)
            }
            await remember(moved.map(\.0.window), before: moved.map(\.0.frame), on: screens)
        } else {
            let targets = GentleArrange.arrange(frames, in: area)
            var refused = 0
            let moved = zip(windows, targets).filter { $0.frame != $1 }
            for (entry, target) in moved {
                if !entry.window.setPosition(target.origin) { refused += 1 }
            }
            if refused > 0 {
                logger.info("\(refused, privacy: .public) windows could not be moved")
            }
            await remember(moved.map(\.0.window), before: moved.map(\.0.frame), on: screens)
            // Stacked by where the windows are now: an app may have refused
            // the move or put its window somewhere else.
            let reached = zip(windows, targets).map { $0.window.frame ?? $1 }
            let order = GentleArrange.stackingOrder(of: reached)
            if await !WindowStacker.stack(windows.map(\.window), backToFront: order) {
                logger.info("the windows could not be stacked with the lower ones in front")
            }
        }
        logger.info("\(tile ? "tiled" : "arranged", privacy: .public) \(windows.count, privacy: .public) windows")
    }
}
