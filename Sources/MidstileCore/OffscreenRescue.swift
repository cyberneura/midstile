import CoreGraphics

/// Decides which windows are lost off the edges of the displays and where to
/// bring them back.
public enum OffscreenRescue {
    /// A window with less than this share of its area on any display counts as
    /// off-screen.
    public static let defaultMinimumVisibleFraction: CGFloat = 0.5

    /// How much of the window is on some display, from 0 to 1. Displays do not
    /// overlap, so the parts on each display add up. A window with no area at
    /// all reports 1: there is nothing to rescue.
    public static func visibleFraction(of rect: CGRect, visibleFrames: [CGRect]) -> CGFloat {
        let total = rect.area
        guard total > 0 else { return 1 }
        let shown = visibleFrames.reduce(CGFloat(0)) { $0 + rect.overlapArea(with: $1) }
        return min(1, shown / total)
    }

    public static func isOffscreen(
        _ rect: CGRect,
        visibleFrames: [CGRect],
        minimumVisibleFraction: CGFloat = defaultMinimumVisibleFraction
    ) -> Bool {
        visibleFraction(of: rect, visibleFrames: visibleFrames) < minimumVisibleFraction
    }

    /// Where a rescued window goes: the centre of `visibleFrame`, keeping its
    /// size unless it is larger than the display, in which case it is shrunk
    /// to fit.
    public static func rescuedFrame(for rect: CGRect, into visibleFrame: CGRect) -> CGRect {
        let width = min(rect.width, visibleFrame.width)
        let height = min(rect.height, visibleFrame.height)
        return CGRect(
            x: visibleFrame.midX - width / 2,
            y: visibleFrame.midY - height / 2,
            width: width,
            height: height
        ).roundedToPoints
    }
}
