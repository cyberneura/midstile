import AppKit
import MidstileCore

/// Carries out a WindowAction against another app's windows. The geometry is
/// decided in MidstileCore; this only reads the windows, asks Core, and writes
/// the answer back through Accessibility.
@MainActor
final class WindowManager {
    /// How long to wait for a window to leave or enter full screen. The
    /// animation takes about a second; a hung app is given up on after this.
    private let fullScreenTimeout: TimeInterval = 3
    private let pollInterval: UInt64 = 100_000_000 // 0.1 s

    /// Serialises actions: a second shortcut pressed while a full-screen move
    /// is still waiting runs after it rather than interleaving with it.
    private var queue: Task<Void, Never>?

    func perform(_ action: WindowAction, targetPID: pid_t?) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            await self.run(action, targetPID: targetPID)
        }
    }

    private func run(_ action: WindowAction, targetPID: pid_t?) async {
        guard AX.isTrusted(prompt: false) else {
            logger.error("\(action.rawValue, privacy: .public): Accessibility access is not granted")
            NSSound.beep()
            return
        }
        logger.info("action \(action.rawValue, privacy: .public) target \(targetPID ?? -1, privacy: .public)")
        switch action {
        case .leftHalf:
            await place(.leftHalf, pid: targetPID)
        case .rightHalf:
            await place(.rightHalf, pid: targetPID)
        case .maximize:
            await place(.maximize, pid: targetPID)
        case .toggleFullScreen:
            toggleFullScreen(pid: targetPID)
        case .splitViewLeft:
            await splitView(.left, pid: targetPID)
        case .splitViewRight:
            await splitView(.right, pid: targetPID)
        case .previousDisplay:
            await moveToDisplay(.previous, pid: targetPID)
        case .nextDisplay:
            await moveToDisplay(.next, pid: targetPID)
        case .rescueOffscreenWindows:
            rescueOffscreenWindows()
        case .tileWindows:
            arrangeCurrentDisplay(pid: targetPID, tile: true)
        case .gentleArrange:
            arrangeCurrentDisplay(pid: targetPID, tile: false)
        }
    }

    // MARK: - Single window

    private func focusedWindow(pid: pid_t?) -> AXWindow? {
        guard let pid, let window = AXWindow.focused(pid: pid) else {
            logger.info("no focused window")
            NSSound.beep()
            return nil
        }
        return window
    }

    private func place(_ placement: Placement, pid: pid_t?) async {
        guard let window = focusedWindow(pid: pid) else { return }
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

    private func toggleFullScreen(pid: pid_t?) {
        guard let window = focusedWindow(pid: pid) else { return }
        if !window.setFullScreen(!window.isFullScreen) {
            logger.info("the window does not support AXFullScreen")
            NSSound.beep()
        }
    }

    private func splitView(_ side: SplitSide, pid: pid_t?) async {
        guard let pid, let window = focusedWindow(pid: pid) else { return }
        // The Window menu acts on the app's main window, so make sure that is
        // the one the user meant, and that the app is frontmost.
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        window.raise()
        if SplitViewPresser.press(side: side, pid: pid) { return }
        logger.info("Split View menu item not found; falling back to a plain half")
        await place(side == .left ? .leftHalf : .rightHalf, pid: pid)
    }

    /// Moves the window to the next or previous display, keeping its relative
    /// position and size. A full-screen window cannot be moved, so it is taken
    /// out of full screen, moved, and put back:
    ///
    /// 1. set AXFullScreen to false and poll until it reads false
    /// 2. wait for the exit animation to settle so the frame is the restored one
    /// 3. move the restored frame to the target display
    /// 4. set AXFullScreen to true; macOS enters full screen on the display
    ///    the window is now on
    private func moveToDisplay(_ direction: DisplayDirection, pid: pid_t?) async {
        guard let window = focusedWindow(pid: pid) else { return }
        let wasFullScreen = window.isFullScreen
        if wasFullScreen {
            guard await leaveFullScreen(window) else { return }
        }
        let screens = Displays.current()
        guard let frame = window.frame,
              let from = ScreenLayout.screenIndex(for: frame, in: screens),
              let to = ScreenLayout.neighbor(of: from, in: screens, direction: direction)
        else {
            logger.info("no other display to move to")
            if wasFullScreen { window.setFullScreen(true) }
            NSSound.beep()
            return
        }
        let target = ScreenLayout.moveRect(frame, from: screens[from].visibleFrame, to: screens[to].visibleFrame)
        window.setFrame(target)
        if wasFullScreen {
            await pause(seconds: 0.3)
            window.setFullScreen(true)
            if !(await waitForFullScreen(window, toBe: true)) {
                logger.info("the window did not report full screen again within the timeout")
            }
        }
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
        let screens = Displays.current()
        guard let primary = screens.first else { return }
        let visibleFrames = screens.map(\.visibleFrame)
        var rescued = 0
        for (window, frame) in AXWindow.allStandardWindows() where !window.isFullScreen {
            guard OffscreenRescue.isOffscreen(frame, visibleFrames: visibleFrames) else { continue }
            window.setFrame(OffscreenRescue.rescuedFrame(for: frame, into: primary.visibleFrame))
            rescued += 1
        }
        logger.info("rescued \(rescued, privacy: .public) off-screen windows")
        if rescued == 0 { NSSound.beep() }
    }

    /// Tiles (or gently arranges) the windows on the display of the focused
    /// window, or on the display under the mouse when there is none.
    private func arrangeCurrentDisplay(pid: pid_t?, tile: Bool) {
        let screens = Displays.current()
        var screenIndex: Int?
        if let pid, let window = AXWindow.focused(pid: pid), let frame = window.frame {
            screenIndex = ScreenLayout.screenIndex(for: frame, in: screens)
        }
        guard let index = screenIndex ?? Displays.indexUnderMouse(in: screens) else { return }
        let visibleFrame = screens[index].visibleFrame
        let windows = AXWindow.allStandardWindows().filter { entry in
            !entry.window.isFullScreen && ScreenLayout.screenIndex(for: entry.frame, in: screens) == index
        }
        guard !windows.isEmpty else {
            NSSound.beep()
            return
        }
        let frames = windows.map(\.frame)
        let targets = tile
            ? GridTiling.tile(frames, in: visibleFrame)
            : GentleArrange.arrange(frames, in: visibleFrame)
        for (entry, target) in zip(windows, targets) where entry.frame != target {
            entry.window.setFrame(target)
        }
        logger.info("\(tile ? "tiled" : "arranged", privacy: .public) \(windows.count, privacy: .public) windows")
    }
}
