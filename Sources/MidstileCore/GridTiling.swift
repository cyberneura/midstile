import CoreGraphics

/// Tiling of windows into a grid that fills an area, used by Tile Windows and
/// by Auto Tile.
public enum GridTiling {
    /// Columns and rows for `count` windows: as square as possible, with at
    /// least as many columns as rows since displays are wider than tall.
    public static func grid(count: Int) -> (columns: Int, rows: Int) {
        guard count > 0 else { return (0, 0) }
        var columns = 1
        while columns * columns < count { columns += 1 }
        let rows = (count + columns - 1) / columns
        return (columns, rows)
    }

    /// The cells, row by row from the top. When the windows do not fill the
    /// last row, the cells in it are widened so the row still spans the area.
    /// Three windows are one on the left and two on the right instead: a row
    /// of two over a full-width one makes all three low and wide.
    public static func frames(count: Int, in area: CGRect, gap: CGFloat = 0) -> [CGRect] {
        if count == 3 { return oneBesideTwo(in: area, gap: gap) }
        let (columns, rows) = grid(count: count)
        guard columns > 0, rows > 0 else { return [] }
        var result: [CGRect] = []
        let rowHeight = (area.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        for row in 0..<rows {
            let itemsInRow = row == rows - 1 ? count - columns * (rows - 1) : columns
            let cellWidth = (area.width - gap * CGFloat(itemsInRow - 1)) / CGFloat(itemsInRow)
            let y = area.minY + CGFloat(row) * (rowHeight + gap)
            for column in 0..<itemsInRow {
                let x = area.minX + CGFloat(column) * (cellWidth + gap)
                result.append(cell(x: x, y: y, width: cellWidth, height: rowHeight))
            }
        }
        return result
    }

    private static func oneBesideTwo(in area: CGRect, gap: CGFloat) -> [CGRect] {
        let width = (area.width - gap) / 2
        let height = (area.height - gap) / 2
        let right = area.minX + width + gap
        return [
            cell(x: area.minX, y: area.minY, width: width, height: area.height),
            cell(x: right, y: area.minY, width: width, height: height),
            cell(x: right, y: area.minY + height + gap, width: width, height: height)
        ]
    }

    /// Edges are floored and the far edge recomputed from the next cell, so
    /// rounding never opens a gap or makes cells overlap.
    private static func cell(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> CGRect {
        let left = x.rounded(.down)
        let right = (x + width).rounded(.down)
        let top = y.rounded(.down)
        let bottom = (y + height).rounded(.down)
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// The cell for each window, in the order the windows were given. Windows
    /// are matched to cells in reading order of where they are now (top to
    /// bottom, then left to right), so tiling moves each window as little as a
    /// grid allows and running it twice changes nothing.
    public static func tile(_ windows: [CGRect], in area: CGRect, gap: CGFloat = 0) -> [CGRect] {
        let cells = frames(count: windows.count, in: area, gap: gap)
        let order = readingOrder(of: windows)
        var result = Array(repeating: CGRect.zero, count: windows.count)
        for (cellIndex, windowIndex) in order.enumerated() {
            result[windowIndex] = cells[cellIndex]
        }
        return result
    }

    /// Indices from top to bottom, then left to right.
    static func readingOrder(of windows: [CGRect]) -> [Int] {
        windows.indices.sorted { a, b in
            let ya = windows[a].minY.rounded()
            let yb = windows[b].minY.rounded()
            if ya != yb { return ya < yb }
            let xa = windows[a].minX.rounded()
            let xb = windows[b].minX.rounded()
            if xa != xb { return xa < xb }
            return a < b
        }
    }
}
