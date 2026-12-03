import CoreGraphics

/// One-shot tiling of windows into a grid that fills a display.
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
    public static func frames(count: Int, in area: CGRect, gap: CGFloat = 0) -> [CGRect] {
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
                // Edges are floored and the far edge recomputed from the next
                // cell, so rounding never opens a gap or makes cells overlap.
                let left = x.rounded(.down)
                let right = (x + cellWidth).rounded(.down)
                let top = y.rounded(.down)
                let bottom = (y + rowHeight).rounded(.down)
                result.append(CGRect(x: left, y: top, width: right - left, height: bottom - top))
            }
        }
        return result
    }

    /// The cell for each window, in the order the windows were given. Windows
    /// are matched to cells in reading order of where they are now (top to
    /// bottom, then left to right), so tiling moves each window as little as a
    /// grid allows and running it twice changes nothing.
    public static func tile(_ windows: [CGRect], in area: CGRect, gap: CGFloat = 0) -> [CGRect] {
        let cells = frames(count: windows.count, in: area, gap: gap)
        let order = windows.indices.sorted { a, b in
            let ya = windows[a].minY.rounded()
            let yb = windows[b].minY.rounded()
            if ya != yb { return ya < yb }
            let xa = windows[a].minX.rounded()
            let xb = windows[b].minX.rounded()
            if xa != xb { return xa < xb }
            return a < b
        }
        var result = Array(repeating: CGRect.zero, count: windows.count)
        for (cellIndex, windowIndex) in order.enumerated() {
            result[windowIndex] = cells[cellIndex]
        }
        return result
    }
}
