import CoreGraphics

/// Moves the panel's highlight with the arrow keys. The panel is rows of
/// buttons, so the rows are what the keys follow; only the display map, whose
/// buttons lie wherever the displays are, needs their frames.
public enum PanelNavigation {
    public enum Direction: Sendable {
        case left
        case right
        case up
        case down
    }

    public struct Position: Equatable, Sendable {
        public var row: Int
        public var index: Int

        public init(row: Int, index: Int) {
            self.row = row
            self.index = index
        }
    }

    /// The button to highlight after an arrow key.
    ///
    /// - Left and Right walk the row in its order and stop at its ends, so
    ///   every button of a row can be reached, whatever the displays' layout.
    /// - Up and Down first go to a button of the same row that is straight
    ///   above or below (one display over another on the map), and otherwise
    ///   to the next row that has buttons, to the one whose centre is nearest
    ///   sideways.
    ///
    /// - Parameters:
    ///   - current: the highlighted button, if any.
    ///   - rows: the frames of each row's buttons in reading order, in one
    ///     space with y growing downwards.
    /// - Returns: the first button when none is highlighted, `current` when
    ///   nothing lies in that direction, nil only when there are no buttons.
    public static func target(from current: Position?, direction: Direction, in rows: [[CGRect]]) -> Position? {
        guard let firstRow = rows.firstIndex(where: { !$0.isEmpty }) else { return nil }
        guard let current, rows.indices.contains(current.row), rows[current.row].indices.contains(current.index) else {
            return Position(row: firstRow, index: 0)
        }
        let row = rows[current.row]
        let from = row[current.index]
        switch direction {
        case .left:
            return Position(row: current.row, index: max(current.index - 1, 0))
        case .right:
            return Position(row: current.row, index: min(current.index + 1, row.count - 1))
        case .up, .down:
            let step = direction == .down ? 1 : -1
            let stacked = row.indices
                .filter { $0 != current.index && sideways(from, row[$0]) == 0 && ahead(from, row[$0], step) > 0 }
                .min { ahead(from, row[$0], step) < ahead(from, row[$1], step) }
            if let stacked { return Position(row: current.row, index: stacked) }

            var next = current.row + step
            while rows.indices.contains(next), rows[next].isEmpty { next += step }
            guard rows.indices.contains(next) else { return current }
            let nearest = rows[next].indices.min { a, b in
                abs(rows[next][a].midX - from.midX) < abs(rows[next][b].midX - from.midX)
            }
            return nearest.map { Position(row: next, index: $0) } ?? current
        }
    }

    /// How far `frame` is below (`step` 1) or above (`step` -1) `from`,
    /// centre to centre.
    private static func ahead(_ from: CGRect, _ frame: CGRect, _ step: Int) -> CGFloat {
        (frame.midY - from.midY) * CGFloat(step)
    }

    /// The horizontal space between two frames, 0 when one is over the other.
    private static func sideways(_ a: CGRect, _ b: CGRect) -> CGFloat {
        max(0, max(a.minX, b.minX) - min(a.maxX, b.maxX))
    }
}
