import CoreGraphics

/// Decides which windows stick out past the visible area of the displays and
/// where to put them so they are entirely visible.
public enum OffscreenRescue {
    /// How far, per edge, a window may reach past the visible area and still
    /// count as inside. Visible frames can be fractional while windows sit on
    /// whole points, so an exact comparison would flag windows that only
    /// rounding puts outside.
    public static let defaultTolerance: CGFloat = 1

    /// How much of the window is on some display, from 0 to 1. Displays do not
    /// overlap, so the parts on each display add up; an exact duplicate (a
    /// mirrored display, should one be listed) is counted once. A window with
    /// no area at all reports 1: there is nothing to rescue.
    public static func visibleFraction(of rect: CGRect, visibleFrames: [CGRect]) -> CGFloat {
        let total = rect.area
        guard total > 0 else { return 1 }
        var distinct: [CGRect] = []
        for frame in visibleFrames where !distinct.contains(frame) {
            distinct.append(frame)
        }
        let shown = distinct.reduce(CGFloat(0)) { $0 + rect.overlapArea(with: $1) }
        return min(1, shown / total)
    }

    /// Whether any part of the window is outside the visible frames (under the
    /// menu bar, behind the Dock, or past the edge of every display). A window
    /// spanning two displays is inside as long as every part of it is on one
    /// of them, unless the displays have separate Spaces: macOS then draws a
    /// window only on the display of its Space, so it has to be on one display
    /// as a whole.
    public static func isOffscreen(
        _ rect: CGRect,
        visibleFrames: [CGRect],
        separateSpaces: Bool = false,
        tolerance: CGFloat = defaultTolerance
    ) -> Bool {
        let inner = rect.insetBy(dx: tolerance, dy: tolerance)
        guard inner.area > 0 else { return false }
        if separateSpaces {
            return !visibleFrames.contains { visibleFraction(of: inner, visibleFrames: [$0]) >= 1 - 1e-9 }
        }
        return visibleFraction(of: inner, visibleFrames: visibleFrames) < 1 - 1e-9
    }

    /// Where a sticking-out window goes: into the visible frame of the display
    /// holding most of it (or, when it is on none, the nearest one), moved by
    /// the least amount that makes it entirely visible and shrunk only if it
    /// is larger than that display. A window spanning two displays is pulled
    /// onto one of them. nil when there are no displays, or when the chosen
    /// visible frame has no whole-point area to put a window in.
    public static func rescuedFrame(for rect: CGRect, visibleFrames: [CGRect]) -> CGRect? {
        guard let target = ScreenLayout.bestIndex(for: rect, among: visibleFrames) else { return nil }
        // Clamped in whole points inside the visible frame: rounding after
        // clamping could put a window a fraction of a point outside a visible
        // frame with fractional edges.
        let area = visibleFrames[target].shrunkToWholePoints
        guard area.area > 0 else { return nil }
        return ScreenLayout.clamp(rect.roundedToPoints, into: area)
    }

    /// A window to rescue.
    public struct Rescue: Equatable {
        /// Its index in the windows asked about.
        public var index: Int
        public var target: CGRect
        /// Whether the window server has the window somewhere else than its
        /// app says. The app ignores a move to the place it believes the
        /// window is at, so it has to be moved somewhere else first.
        public var isDisplaced: Bool

        public init(index: Int, target: CGRect, isDisplaced: Bool) {
            self.index = index
            self.target = target
            self.isDisplaced = isDisplaced
        }
    }

    /// The windows to rescue: those outside the visible frames by the frame
    /// their app reports, and those the window server has out of sight while
    /// the app reports a frame that is fine.
    public static func rescues(
        of windows: [WindowStacking.Window],
        in entries: [WindowListEntry],
        visibleFrames: [CGRect],
        separateSpaces: Bool
    ) -> [Rescue] {
        let strays = strayEntries(of: windows, in: entries)
        let displaced = Set(windows.indices.filter { index in
            (strays[index] ?? []).contains { bounds in
                if isOffscreen(bounds, visibleFrames: visibleFrames, separateSpaces: separateSpaces) { return true }
                // Wholly on one display, but not the one the app has it on,
                // and so perhaps not the one its Space is on.
                return separateSpaces && ScreenLayout.bestIndex(for: bounds, among: visibleFrames)
                    != ScreenLayout.bestIndex(for: windows[index].frame, among: visibleFrames)
            }
        })
        return windows.indices.compactMap { index in
            let frame = windows[index].frame
            let isDisplaced = displaced.contains(index)
            guard isOffscreen(frame, visibleFrames: visibleFrames, separateSpaces: separateSpaces) else {
                return isDisplaced ? Rescue(index: index, target: frame, isDisplaced: true) : nil
            }
            guard let target = rescuedFrame(for: frame, visibleFrames: visibleFrames) else { return nil }
            return Rescue(index: index, target: target, isDisplaced: isDisplaced)
        }
    }

    /// Where the window server may have each window that is not where its app
    /// says: the bounds of the app's entries of the same size that are not
    /// where any of its windows is. A window without such an entry is left
    /// out: it may be on a Space that is not showing.
    ///
    /// The list does not tell which of several windows of one size an entry
    /// belongs to, so each of them gets all the entries in question. The same
    /// goes for windows reported at one spot when only some are there. Moving
    /// one too many to the place its app already has it at does no harm;
    /// picking one would leave the missing window missing.
    private static func strayEntries(
        of windows: [WindowStacking.Window],
        in entries: [WindowListEntry],
        tolerance: CGFloat = WindowHitTest.defaultTolerance
    ) -> [Int: [CGRect]] {
        var unmatched = Array(windows.indices)
        var strays: [WindowListEntry] = []
        for entry in entries where entry.layer == 0 && entry.alpha > 0 {
            let nearest = unmatched
                .filter { windows[$0].pid == entry.pid }
                .map { (index: $0, deviation: windows[$0].frame.edgeDeviation(from: entry.bounds)) }
                .min { $0.deviation < $1.deviation }
            if let nearest, nearest.deviation <= tolerance {
                unmatched.removeAll { $0 == nearest.index }
            } else {
                strays.append(entry)
            }
        }
        var result: [Int: [CGRect]] = [:]
        for index in windows.indices {
            let window = windows[index]
            let isInQuestion = unmatched.contains { other in
                windows[other].pid == window.pid
                    && windows[other].frame.edgeDeviation(from: window.frame) <= tolerance
            }
            guard isInQuestion else { continue }
            let bounds = strays.filter { entry in
                entry.pid == window.pid
                    && abs(entry.bounds.width - window.frame.width) <= tolerance
                    && abs(entry.bounds.height - window.frame.height) <= tolerance
            }.map(\.bounds)
            if !bounds.isEmpty { result[index] = bounds }
        }
        return result
    }
}
