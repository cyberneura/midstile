import CoreGraphics

/// The displays drawn to scale in a small area, as the panel shows them for
/// choosing where a window goes. The map's own space has its origin at the
/// top-left corner with y growing downwards, like the AX space it is made
/// from, so a display above another one is drawn above it.
public struct DisplayMap: Equatable, Sendable {
    /// One rectangle per display, in the order the frames were given.
    public let displays: [CGRect]

    private let size: CGSize
    private let scale: CGFloat
    private let offset: CGPoint

    /// - Parameters:
    ///   - frames: the displays' frames in AX coordinates.
    ///   - size: the area the map may use. The arrangement is scaled to fit
    ///     and centred in it.
    ///   - gap: the space left between two displays that touch.
    public init(frames: [CGRect], size: CGSize, gap: CGFloat) {
        self.size = size
        let bounds = frames.reduce(CGRect.null) { $0.union($1) }
        guard !bounds.isNull, bounds.width > 0, bounds.height > 0, size.width > 0, size.height > 0 else {
            displays = []
            scale = 0
            offset = .zero
            return
        }
        let scale = min(size.width / bounds.width, size.height / bounds.height)
        let offset = CGPoint(
            x: (size.width - bounds.width * scale) / 2 - bounds.minX * scale,
            y: (size.height - bounds.height * scale) / 2 - bounds.minY * scale
        )
        self.scale = scale
        self.offset = offset
        displays = frames.map { frame in
            // Edges are rounded, not origins and sizes: two displays that
            // touch then share the rounded edge and end up exactly `gap` apart.
            let left = (frame.minX * scale + offset.x).rounded()
            let right = (frame.maxX * scale + offset.x).rounded()
            let top = (frame.minY * scale + offset.y).rounded()
            let bottom = (frame.maxY * scale + offset.y).rounded()
            let rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            // insetBy gives a null rectangle when the inset is more than half
            // the size, which a very small display would otherwise hit.
            return rect.insetBy(dx: min(gap / 2, rect.width / 4), dy: min(gap / 2, rect.height / 4))
        }
    }

    /// Where a window with this AX frame is on the map, cut off at the map's
    /// edges. nil when no part of it is on the map.
    public func rect(forWindow frame: CGRect) -> CGRect? {
        guard scale > 0 else { return nil }
        let mapped = CGRect(
            x: frame.minX * scale + offset.x,
            y: frame.minY * scale + offset.y,
            width: frame.width * scale,
            height: frame.height * scale
        )
        let visible = mapped.intersection(CGRect(origin: .zero, size: size))
        return visible.area > 0 ? visible : nil
    }
}
