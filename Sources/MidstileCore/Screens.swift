import CoreGraphics

/// A display as Midstile reasons about it, in the Accessibility coordinate
/// space: the origin is the top-left corner of the primary display (the one
/// with the menu bar) and y grows downwards. That is the space AXPosition and
/// AXSize use, so every rectangle computed here can be handed to AX as is.
public struct Screen: Equatable, Sendable {
    /// The whole display.
    public var frame: CGRect
    /// The display minus the menu bar and the Dock.
    public var visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// Converts between AppKit's screen coordinates and the Accessibility ones.
///
/// AppKit (NSScreen.frame, NSScreen.visibleFrame) puts the origin at the
/// bottom-left corner of the primary display with y growing upwards. AX puts it
/// at the top-left corner of the same display with y growing downwards. Both
/// span every display, so a display above the primary has a positive AppKit y
/// and a negative AX y, and a display to the left has a negative x in both.
public enum CoordinateConverter {
    /// - Parameter primaryScreenHeight: the height of the primary display
    ///   (NSScreen.screens[0].frame.maxY). The flip is about that display only,
    ///   whatever the other displays look like.
    public static func axRect(fromCocoa rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The inverse of `axRect(fromCocoa:primaryScreenHeight:)`. The flip is its
    /// own inverse; this exists so call sites say which way they mean.
    public static func cocoaRect(fromAX rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func screen(
        cocoaFrame: CGRect,
        cocoaVisibleFrame: CGRect,
        primaryScreenHeight: CGFloat
    ) -> Screen {
        Screen(
            frame: axRect(fromCocoa: cocoaFrame, primaryScreenHeight: primaryScreenHeight),
            visibleFrame: axRect(fromCocoa: cocoaVisibleFrame, primaryScreenHeight: primaryScreenHeight)
        )
    }
}

public enum DisplayDirection: Sendable {
    case next
    case previous
}

public enum ScreenLayout {
    /// The display a window belongs to: the one holding the largest part of it,
    /// or, for a window entirely off every display, the one whose centre is
    /// nearest to the window's centre. nil only when there are no displays.
    public static func screenIndex(for rect: CGRect, in screens: [Screen]) -> Int? {
        bestIndex(for: rect, among: screens.map(\.frame))
    }

    /// The area holding the largest part of `rect`, or, when it overlaps none,
    /// the one whose centre is nearest to its centre. nil only when `areas`
    /// is empty.
    static func bestIndex(for rect: CGRect, among areas: [CGRect]) -> Int? {
        guard !areas.isEmpty else { return nil }
        var best: Int?
        var bestArea: CGFloat = 0
        for (index, area) in areas.enumerated() {
            let shared = rect.overlapArea(with: area)
            if shared > bestArea {
                bestArea = shared
                best = index
            }
        }
        if let best { return best }
        let center = rect.center
        return areas.indices.min { a, b in
            distance(areas[a].center, center) < distance(areas[b].center, center)
        }
    }

    /// The displays in the order "next display" walks them: left to right, and
    /// top to bottom among displays that start at the same x.
    public static func ordered(_ screens: [Screen]) -> [Int] {
        screens.indices.sorted { a, b in
            let fa = screens[a].frame
            let fb = screens[b].frame
            if fa.minX != fb.minX { return fa.minX < fb.minX }
            if fa.minY != fb.minY { return fa.minY < fb.minY }
            return a < b
        }
    }

    /// The display after (or before) `index` in `ordered(_:)`, wrapping round
    /// at either end. nil when there is no other display to go to.
    public static func neighbor(of index: Int, in screens: [Screen], direction: DisplayDirection) -> Int? {
        guard screens.count > 1, screens.indices.contains(index) else { return nil }
        let order = ordered(screens)
        guard let position = order.firstIndex(of: index) else { return nil }
        let step = direction == .next ? 1 : -1
        let next = (position + step + order.count) % order.count
        return order[next]
    }

    /// Where a window lands when it moves from one display to another: at the
    /// same relative position and the same relative size, measured against
    /// each display's visible frame. A window that filled the left half of a
    /// small display fills the left half of a large one. The result is then
    /// clamped so it is entirely on the target.
    public static func moveRect(_ rect: CGRect, from source: CGRect, to target: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0 else {
            let centered = CGRect(
                x: target.midX - rect.width / 2,
                y: target.midY - rect.height / 2,
                width: rect.width,
                height: rect.height
            )
            return clamp(centered, into: target)
        }
        let scaleX = target.width / source.width
        let scaleY = target.height / source.height
        let moved = CGRect(
            x: target.minX + (rect.minX - source.minX) * scaleX,
            y: target.minY + (rect.minY - source.minY) * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        )
        return clamp(moved.roundedToPoints, into: target)
    }

    /// Where a panel of this size opens for a pointer at `point`: centred on
    /// the pointer, so every button is a short way from it, then moved by the
    /// least amount that puts it inside the visible frame of the display the
    /// pointer is on. A panel larger than that frame keeps its size and
    /// starts at the frame's top-left corner. nil only when there are no
    /// displays.
    public static func panelFrame(ofSize size: CGSize, centeredOn point: CGPoint, in screens: [Screen]) -> CGRect? {
        let pointer = CGRect(x: point.x, y: point.y, width: 1, height: 1)
        guard let index = screenIndex(for: pointer, in: screens) else { return nil }
        let centered = CGRect(
            x: point.x - size.width / 2,
            y: point.y - size.height / 2,
            width: size.width,
            height: size.height
        )
        // clamp shrinks what does not fit; a panel cannot shrink.
        let origin = clamp(centered.roundedToPoints, into: screens[index].visibleFrame).origin
        return CGRect(origin: origin, size: size)
    }

    /// The rectangle made to fit inside `area`: shrunk if it is larger, then
    /// moved by the least amount that puts it entirely inside.
    public static func clamp(_ rect: CGRect, into area: CGRect) -> CGRect {
        let width = min(rect.width, area.width)
        let height = min(rect.height, area.height)
        let x = min(max(rect.minX, area.minX), area.maxX - width)
        let y = min(max(rect.minY, area.minY), area.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
