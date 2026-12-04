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
    /// of them.
    public static func isOffscreen(
        _ rect: CGRect,
        visibleFrames: [CGRect],
        tolerance: CGFloat = defaultTolerance
    ) -> Bool {
        let inner = rect.insetBy(dx: tolerance, dy: tolerance)
        guard inner.area > 0 else { return false }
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
}
