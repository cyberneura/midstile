import CoreGraphics

// Small helpers over CGRect. Internal on purpose: public extensions on
// CoreGraphics types would leak into every module that imports MidstileCore.
extension CGRect {
    /// Width times height, or 0 for a null or degenerate rectangle.
    var area: CGFloat {
        if isNull || width <= 0 || height <= 0 { return 0 }
        return width * height
    }

    /// The area two rectangles share, 0 when they only touch or do not meet.
    func overlapArea(with other: CGRect) -> CGFloat {
        intersection(other).area
    }

    var center: CGPoint { CGPoint(x: midX, y: midY) }

    /// How far apart the two rectangles are at the edge where they differ
    /// most: 0 for the same rectangle.
    func edgeDeviation(from other: CGRect) -> CGFloat {
        Swift.max(abs(minX - other.minX), abs(minY - other.minY), abs(maxX - other.maxX), abs(maxY - other.maxY))
    }

    /// The largest rectangle with whole-point edges inside this one.
    var shrunkToWholePoints: CGRect {
        let left = minX.rounded(.up)
        let top = minY.rounded(.up)
        let right = maxX.rounded(.down)
        let bottom = maxY.rounded(.down)
        return CGRect(x: left, y: top, width: Swift.max(0, right - left), height: Swift.max(0, bottom - top))
    }

    /// The rectangle with every edge rounded to whole points. Window servers
    /// work in whole points and AX echoes back rounded values, so comparing
    /// fractional results with what a window reports would never be equal.
    var roundedToPoints: CGRect {
        CGRect(
            x: origin.x.rounded(),
            y: origin.y.rounded(),
            width: size.width.rounded(),
            height: size.height.rounded()
        )
    }
}

func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = a.x - b.x
    let dy = a.y - b.y
    return (dx * dx + dy * dy).squareRoot()
}
