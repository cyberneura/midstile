import CoreGraphics

/// The fixed placements: halves and the whole visible frame. Quarters are left
/// out on purpose; Midstile is about the bar between two panes.
public enum Placement: Sendable, CaseIterable {
    case leftHalf
    case rightHalf
    case maximize

    /// The frame for this placement on a display, in the same space as
    /// `visibleFrame` (AX coordinates when given a `Screen.visibleFrame`).
    ///
    /// An odd width cannot split evenly; the left half takes the smaller part
    /// and the right half the rest, so the two always meet without a gap or an
    /// overlap.
    public func frame(in visibleFrame: CGRect) -> CGRect {
        let leftWidth = (visibleFrame.width / 2).rounded(.down)
        switch self {
        case .leftHalf:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY, width: leftWidth, height: visibleFrame.height)
        case .rightHalf:
            return CGRect(
                x: visibleFrame.minX + leftWidth,
                y: visibleFrame.minY,
                width: visibleFrame.width - leftWidth,
                height: visibleFrame.height
            )
        case .maximize:
            return visibleFrame
        }
    }
}
