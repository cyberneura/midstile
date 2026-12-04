import CoreGraphics

/// One entry of the window server's on-screen window list
/// (`CGWindowListCopyWindowInfo`), reduced to what the hit test needs. Bounds
/// are in the same top-left-origin space as Accessibility.
public struct WindowListEntry: Equatable {
    public var number: Int
    public var pid: Int32
    public var layer: Int
    public var bounds: CGRect
    public var alpha: Double

    public init(number: Int = 0, pid: Int32, layer: Int, bounds: CGRect, alpha: Double) {
        self.number = number
        self.pid = pid
        self.layer = layer
        self.bounds = bounds
        self.alpha = alpha
    }
}

/// Decides which window is under the pointer. The window list alone cannot
/// tell (the system keeps invisible, click-through windows over the screen,
/// such as Notification Center's on layer 21), so two hit tests that skip
/// click-through windows are combined: Accessibility's element at the point,
/// and the window server's window that a click there would reach.
public enum WindowHitTest {
    /// How far apart, per edge, the window server's bounds and the AX frame of
    /// the same window may be. Both report whole points, but some apps round
    /// their AX frame differently.
    public static let defaultTolerance: CGFloat = 2

    /// What Accessibility's hit test found at the point.
    public enum AXAnswer: Equatable {
        /// An element inside a window of `pid`. `containsPoint`: the window's
        /// frame could be read and contains the point. `onScreen`: the window
        /// list has a visible window of `pid` there (Finder's desktop, a
        /// window to AX, is not in the list).
        case window(pid: Int32, containsPoint: Bool, onScreen: Bool)
        /// An element of `pid` that belongs to no window. `isMenuBar`: the
        /// menu bar or a status item.
        case noWindow(pid: Int32, isMenuBar: Bool)
        /// No answer: the app at the point did not respond.
        case none
    }

    public enum Decision: Equatable {
        /// The window Accessibility found.
        case accessibilityWindow
        /// The window a click would reach; find its AX window by its frame.
        case matchFrames(WindowListEntry)
        /// No window is under the point (desktop, Dock, menu bar).
        case nothing
        /// Something is there but which window could not be established.
        case unresolved(pid: Int32?)
    }

    /// Combines the two hit tests. `clickTarget` is the window a click at the
    /// point would reach. `isSystemSurface` tells the Dock's and the menu
    /// bar's own windows, where no window is meant.
    public static func decide(
        ax: AXAnswer,
        clickTarget: WindowListEntry?,
        isSystemSurface: (WindowListEntry) -> Bool
    ) -> Decision {
        switch ax {
        case .window(let pid, let containsPoint, let onScreen):
            // Both hit tests skip click-through windows, so they agree in
            // practice; when they do not (some macOS releases answer AX hit
            // tests with the window behind a Quick Look preview), neither is
            // trusted.
            if let target = clickTarget, target.pid != pid { return .unresolved(pid: pid) }
            if !onScreen { return .nothing }
            return containsPoint ? .accessibilityWindow : .unresolved(pid: pid)
        case .noWindow(let pid, let isMenuBar):
            if isMenuBar { return .nothing }
            // Some apps' content does not lead to its window; the window a
            // click reaches identifies it when it is an ordinary window of the
            // same app. A panel of the same app cannot be identified that way.
            // Anything else (the Dock's own surface, another app's window
            // under an element that is not in it) means no window.
            guard let target = clickTarget, target.pid == pid else { return .nothing }
            if target.layer == 0 { return .matchFrames(target) }
            if isSystemSurface(target) { return .nothing }
            return .unresolved(pid: pid)
        case .none:
            guard let target = clickTarget else { return .nothing }
            if target.layer == 0 { return .matchFrames(target) }
            if isSystemSurface(target) { return .nothing }
            // A panel or other floating window: Midstile cannot identify it
            // without Accessibility, and must not act on what is behind it.
            return .unresolved(pid: target.pid)
        }
    }

    /// Whether `pid` has a visible window, on any layer, containing `point`.
    public static func hasWindow(of pid: Int32, containing point: CGPoint, in entries: [WindowListEntry]) -> Bool {
        entries.contains { entry in
            entry.pid == pid && entry.alpha > 0 && entry.bounds.area > 0 && entry.bounds.contains(point)
        }
    }

    /// Which of an app's AX window frames is the window with `bounds`, by all
    /// four edges within `tolerance`. Frames alone cannot tell apart two
    /// windows of the same app stacked on the same spot, so when more than
    /// one frame is within the tolerance the answer is nil rather than a
    /// guess. A nil frame (a window whose frame could not be read) never
    /// matches.
    public static func matchingIndex(
        for bounds: CGRect,
        in frames: [CGRect?],
        tolerance: CGFloat = defaultTolerance
    ) -> Int? {
        let candidates = frames.indices.filter { index in
            guard let frame = frames[index] else { return false }
            let deviation = max(
                abs(frame.minX - bounds.minX),
                abs(frame.minY - bounds.minY),
                abs(frame.maxX - bounds.maxX),
                abs(frame.maxY - bounds.maxY)
            )
            return deviation <= tolerance
        }
        return candidates.count == 1 ? candidates[0] : nil
    }
}
