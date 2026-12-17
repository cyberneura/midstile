import AppKit
import MidstileCore

/// Stacks windows of several apps in a given order, the last one frontmost.
///
/// Measured on macOS 27: `AXRaise` puts a window of the active app in front of
/// everything, and a window of any other app behind the active app's
/// frontmost window. So the frontmost window's app has to be the active one,
/// and the focus moves to it. A raise is not always in effect when the next
/// one is made, so quick raises can end in another order: the order is read
/// back from the window list and the raises are made again with pauses.
@MainActor
enum WindowStacker {
    /// The pause after each raise, one entry per try.
    private static let pauses: [UInt64] = [0, 40_000_000, 120_000_000]
    /// How long a move or a raise takes to show in the window list.
    private static let settle: UInt64 = 100_000_000
    private static let activationPoll: UInt64 = 20_000_000
    private static let activationPolls = 50

    /// Returns whether the windows ended in the wanted order, as far as the
    /// window list can tell. When they are in it already nothing is raised
    /// and the focus stays where it is.
    @discardableResult
    static func stack(_ windows: [AXWindow], backToFront wanted: [Int]) async -> Bool {
        for pause in pauses {
            guard let isStacked = await isStacked(windows, wanted) else { return false }
            if isStacked { return true }
            await raise(windows, wanted, pause: pause)
        }
        return await isStacked(windows, wanted) ?? false
    }

    /// Brings the windows in front of all others and keeps the order they
    /// have among themselves. The focus moves to the frontmost of them only
    /// when a window of the active app still covers one it should be behind: a
    /// raise alone does not put a window in front of that app's windows. A
    /// window that is not in the window list is left alone: activating its app
    /// could switch to another Space.
    static func bringToFront(_ windows: [AXWindow]) async {
        var order: [Int] = []
        // Read a second time when a window is missing, as in isStacked.
        for _ in 0..<2 {
            order = WindowStacking.backToFront(of: stackingWindows(windows), in: WindowList.onScreen() ?? [])
            if order.count == windows.count { break }
            try? await Task.sleep(nanoseconds: settle)
        }
        let ordered = order.map { windows[$0] }
        for window in ordered {
            window.bringForward()
            try? await Task.sleep(nanoseconds: settle)
        }
        let covering = entriesCovering(ordered)
        if let active = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           active != ProcessInfo.processInfo.processIdentifier,
           await isCovered(ordered, by: active, covering) {
            let covers = AXWindow.windows(pid: active).filter { window in
                guard let frame = window.frame, !window.isFullScreen else { return false }
                let own = WindowStacking.Window(pid: active, frame: frame)
                return !WindowStacking.backToFront(of: [own], in: covering).isEmpty
            }
            await stack(covers + ordered, backToFront: Array(0..<(covers.count + ordered.count)))
        }
        let left = entriesCovering(ordered).count
        if left > 0 {
            logger.info("\(left, privacy: .public) windows still cover the ones brought to the front")
        }
    }

    private static func isCovered(_ ordered: [AXWindow], by active: pid_t, _ covering: [WindowListEntry]) async -> Bool {
        if covering.contains(where: { $0.pid == active }) { return true }
        guard ordered.contains(where: { $0.pid == active }) else { return false }
        return await isStacked(ordered, Array(ordered.indices)) == false
    }

    private static func entriesCovering(_ windows: [AXWindow]) -> [WindowListEntry] {
        WindowStacking.entries(covering: stackingWindows(windows), in: WindowList.onScreen() ?? [])
    }

    private static func stackingWindows(_ windows: [AXWindow]) -> [WindowStacking.Window] {
        windows.map { WindowStacking.Window(pid: $0.pid, frame: $0.frame ?? .null) }
    }

    /// nil when the window list cannot be read. A window that is not found
    /// in the list is not compared, but it is raised like the others.
    private static func isStacked(_ windows: [AXWindow], _ wanted: [Int]) async -> Bool? {
        var found: [WindowStacking.Window] = []
        var actual: [Int] = []
        // Read a second time when a window is missing: a window that has
        // just moved can still be at its old place in the list.
        for _ in 0..<2 {
            try? await Task.sleep(nanoseconds: settle)
            // The frames are read again: an app may have put its window
            // somewhere else than asked, and the list has it where it is.
            found = windows.map { WindowStacking.Window(pid: $0.pid, frame: $0.frame ?? .null) }
            guard let entries = WindowList.onScreen() else {
                logger.info("could not read the window list")
                return nil
            }
            actual = WindowStacking.backToFront(of: found, in: entries)
            if actual.count == windows.count { break }
        }
        if actual.count < windows.count {
            logger.info("\(windows.count - actual.count, privacy: .public) windows are not in the window list")
        }
        return WindowStacking.isRespected(wanted, by: actual, windows: found)
    }

    private static func raise(_ windows: [AXWindow], _ wanted: [Int], pause: UInt64) async {
        guard let top = wanted.last else { return }
        let front = windows[top]
        // Activating an app brings its main window forward, so that has to be
        // the frontmost one.
        front.raise()
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != front.pid {
            NSRunningApplication(processIdentifier: front.pid)?.activate(options: [])
            for _ in 0..<activationPolls
            where NSWorkspace.shared.frontmostApplication?.processIdentifier != front.pid {
                try? await Task.sleep(nanoseconds: activationPoll)
            }
        }
        // With another app active the raises below would put the windows
        // behind that app's window, not behind this one.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front.pid else {
            logger.info("the app of the frontmost window did not become active")
            return
        }
        try? await Task.sleep(nanoseconds: pause)
        for index in wanted.dropLast() {
            windows[index].bringForward()
            try? await Task.sleep(nanoseconds: pause)
            // A window of the active app goes in front of the frontmost one.
            if windows[index].pid == front.pid {
                front.bringForward()
                try? await Task.sleep(nanoseconds: pause)
            }
        }
    }
}
