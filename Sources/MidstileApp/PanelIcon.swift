import AppKit
import MidstileCore

/// The pictures on the panel's buttons. They are drawn here and not taken
/// from SF Symbols: most of them show a display with the windows as the
/// action leaves them, which no symbol does, and a drawing looks the same on
/// every macOS release.
enum PanelIcon {
    static let size = CGSize(width: 40, height: 28)

    /// Draws into a flipped context (y growing downwards), with the icon's
    /// top-left corner at `origin`.
    static func draw(_ item: PanelItem, at origin: CGPoint, color: NSColor) {
        let pen = Pen(origin: origin, color: color)
        switch item {
        case .action(.leftHalf):
            pen.screen()
            pen.window(4, 4, 15, 20)
        case .action(.rightHalf):
            pen.screen()
            pen.window(21, 4, 15, 20)
        case .action(.maximize):
            pen.screen()
            pen.window(4, 4, 32, 20)
        case .action(.toggleFullScreen):
            pen.screen()
            pen.line([(8, 11), (8, 6), (14, 6)])
            pen.line([(8, 6), (17, 12)])
            pen.line([(32, 17), (32, 22), (26, 22)])
            pen.line([(32, 22), (23, 16)])
        case .action(.splitViewLeft):
            pen.screen()
            pen.window(4, 4, 15, 20)
            pen.window(21, 4, 15, 20, alpha: Pen.faint)
        case .action(.splitViewRight):
            pen.screen()
            pen.window(4, 4, 15, 20, alpha: Pen.faint)
            pen.window(21, 4, 15, 20)
        case .action(.previousDisplay), .action(.nextDisplay):
            // Not on the panel: the display map does their job.
            break
        case .action(.tileWindows):
            pen.screen()
            pen.window(4, 4, 15, 9)
            pen.window(21, 4, 15, 9)
            pen.window(4, 15, 15, 9)
            pen.window(21, 15, 15, 9)
        case .toggleAutoTile:
            pen.screen()
            pen.window(4, 4, 15, 20)
            pen.window(21, 4, 15, 9)
            pen.window(21, 15, 15, 9)
        case .action(.gentleArrange):
            pen.screen()
            pen.window(5, 5, 14, 8)
            pen.window(22, 8, 13, 11)
            pen.window(8, 16, 10, 7)
        case .action(.restorePreviousPosition):
            // The window back where it was, away from where it is now.
            pen.screen()
            pen.window(5, 11, 13, 11)
            pen.window(22, 11, 13, 11, alpha: Pen.faint)
            pen.line([(28, 7), (12, 7)])
            pen.line([(15, 4), (12, 7), (15, 10)])
        case .action(.rescueOffscreenWindows):
            // A window hanging off the display's edge, and the way back in.
            pen.screen(0, 0, 30, 28)
            pen.window(25, 8, 15, 12, alpha: Pen.faint)
            pen.line([(21, 14), (8, 14)])
            pen.line([(13, 9), (8, 14), (13, 19)])
        case .showDisplayNumbers:
            pen.screen()
            pen.text("1", size: 16)
        case .toggleDisplayMirroring:
            // The same picture on two displays.
            pen.screen(0, 6, 18, 16)
            pen.window(4, 10, 10, 8)
            pen.screen(22, 6, 18, 16)
            pen.window(26, 10, 10, 8)
        case .preventScreenSaver:
            pen.polygon(Pen.bolt)
        case .preventScreenSaverForLimitedTime:
            pen.polygon(Pen.bolt.map { ($0.0 - 8, $0.1) })
            pen.circle(centerX: 30, centerY: 18, radius: 7)
            pen.line([(30, 14), (30, 18), (33, 18)])
        case .allowScreenSaver:
            pen.polygon(Pen.bolt, leavingOut: [(7, 6.5), (10.5, 2.5), (33, 21.5), (29.5, 25.5)])
            pen.line([(9, 5), (31, 23)])
        case .hideNotifications:
            // A notification leaving over the display's right edge.
            pen.screen(0, 0, 30, 28)
            pen.window(23, 5, 17, 8, alpha: Pen.faint)
            pen.line([(8, 19), (21, 19)])
            pen.line([(17, 15), (21, 19), (17, 23)])
        case .showNotifications:
            pen.screen(0, 0, 30, 28)
            pen.window(10, 5, 16, 8)
            pen.line([(8, 19), (21, 19)])
            pen.line([(12, 15), (8, 19), (12, 23)])
        }
    }

    private struct Pen {
        /// For the part of a picture that is not the action's own window.
        static let faint: CGFloat = 0.4
        static let lineWidth: CGFloat = 1.5
        static let bolt: [(CGFloat, CGFloat)] = [(23, 2), (12, 15.5), (19, 15.5), (16.5, 26), (28, 12), (21, 12)]

        let origin: CGPoint
        let color: NSColor

        private func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: origin.x + x, y: origin.y + y, width: width, height: height)
        }

        private func path(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
            let path = NSBezierPath()
            for (index, point) in points.enumerated() {
                let point = CGPoint(x: origin.x + point.0, y: origin.y + point.1)
                if index == 0 { path.move(to: point) } else { path.line(to: point) }
            }
            path.lineWidth = Self.lineWidth
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            return path
        }

        /// The outline of a display.
        func screen(_ x: CGFloat = 0, _ y: CGFloat = 0, _ width: CGFloat = 40, _ height: CGFloat = 28) {
            let half = Self.lineWidth / 2
            let path = NSBezierPath(roundedRect: rect(x, y, width, height).insetBy(dx: half, dy: half), xRadius: 3.5, yRadius: 3.5)
            path.lineWidth = Self.lineWidth
            color.setStroke()
            path.stroke()
        }

        func window(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, alpha: CGFloat = 1) {
            color.withAlphaComponent(color.alphaComponent * alpha).setFill()
            NSBezierPath(roundedRect: rect(x, y, width, height), xRadius: 1.5, yRadius: 1.5).fill()
        }

        func line(_ points: [(CGFloat, CGFloat)]) {
            color.setStroke()
            path(points).stroke()
        }

        /// - Parameter leavingOut: an area kept clear, for a line drawn
        ///   across the shape to stand out from it.
        func polygon(_ points: [(CGFloat, CGFloat)], leavingOut gap: [(CGFloat, CGFloat)] = []) {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            if !gap.isEmpty {
                let clip = NSBezierPath(rect: rect(0, 0, PanelIcon.size.width, PanelIcon.size.height))
                let hole = path(gap)
                hole.close()
                clip.append(hole)
                clip.windingRule = .evenOdd
                clip.addClip()
            }
            let path = path(points)
            path.close()
            color.setFill()
            path.fill()
        }

        func circle(centerX: CGFloat, centerY: CGFloat, radius: CGFloat) {
            let path = NSBezierPath(ovalIn: rect(centerX - radius, centerY - radius, radius * 2, radius * 2))
            path.lineWidth = Self.lineWidth
            color.setStroke()
            path.stroke()
        }

        func text(_ string: String, size: CGFloat) {
            let text = NSAttributedString(string: string, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .bold),
                .foregroundColor: color
            ])
            let bounds = text.size()
            text.draw(at: CGPoint(
                x: origin.x + (PanelIcon.size.width - bounds.width) / 2,
                y: origin.y + (PanelIcon.size.height - bounds.height) / 2
            ))
        }
    }
}
