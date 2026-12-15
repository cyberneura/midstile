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
    case moveToDisplay(CGDirectDisplayID)

    var logName: String {
        switch self {
        case .action(let action): return action.rawValue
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

    func perform(_ command: WindowCommand, target: WindowTarget) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            await self.run(command, target: target)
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
            rescueOffscreenWindows()
        case .action(.tileWindows):
            await arrangeCurrentDisplay(target: target, tile: true)
        case .action(.gentleArrange):
            await arrangeCurrentDisplay(target: target, tile: false)
        }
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

    private func place(_ placement: Placement, target: WindowTarget) async {
        guard let window = resolveWindow(target) else { return }
        // A full-screen window cannot be resized; leave full screen first.
        if window.isFullScreen {
            guard await leaveFullScreen(window) else { return }
        }
        let screens = Displays.current()
        guard let frame = window.frame,
              let index = ScreenLayout.screenIndex(for: frame, in: screens)
        else { return }
        window.setFrame(placement.frame(in: screens[index].visibleFrame))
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
        if !moveFrame(of: window, to: destination) {
            logger.info("could not move the window to the requested display")
            NSSound.beep()
        }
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

    private func rescueOffscreenWindows() {
        let visibleFrames = Displays.current().map(\.visibleFrame)
        var rescued = 0
        for (window, frame) in AXWindow.allStandardWindows() where !window.isFullScreen {
            guard OffscreenRescue.isOffscreen(frame, visibleFrames: visibleFrames),
                  let target = OffscreenRescue.rescuedFrame(for: frame, visibleFrames: visibleFrames)
            else { continue }
            window.setFrame(target)
            // setFrame reports success when either the size or the position
            // took, so read back where the window actually is.
            if let moved = window.frame, moved.width > 0, moved.height > 0,
               !OffscreenRescue.isOffscreen(moved, visibleFrames: visibleFrames) {
                rescued += 1
            } else {
                logger.info("could not move a window at \(String(describing: frame), privacy: .public) fully on screen")
            }
        }
        logger.info("rescued \(rescued, privacy: .public) off-screen windows")
        if rescued == 0 { NSSound.beep() }
    }

    /// Tiles (or gently arranges) the windows on the display of the target
    /// window. Only the frontmost-app target falls back to the display under
    /// the mouse when it has no window: for a window picked under the pointer
    /// (or one that could not be identified) the pointer may have moved to
    /// another display since the panel opened.
    private func arrangeCurrentDisplay(target: WindowTarget, tile: Bool) async {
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
        let windows = AXWindow.allStandardWindows().filter { entry in
            !entry.window.isFullScreen && ScreenLayout.screenIndex(for: entry.frame, in: screens) == index
        }
        guard !windows.isEmpty else {
            NSSound.beep()
            return
        }
        let frames = windows.map(\.frame)
        if tile {
            for (entry, target) in zip(windows, GridTiling.tile(frames, in: visibleFrame)) where entry.frame != target {
                entry.window.setFrame(target)
            }
        } else {
            let targets = GentleArrange.arrange(frames, in: visibleFrame)
            var refused = 0
            for (entry, target) in zip(windows, targets) where entry.frame != target {
                if !entry.window.setPosition(target.origin) { refused += 1 }
            }
            if refused > 0 {
                logger.info("\(refused, privacy: .public) windows could not be moved")
            }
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
