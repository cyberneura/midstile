import CoreGraphics

/// Spreads the windows of a display over its corners and edges so that as much
/// of every one as possible can be seen. Windows are moved, never resized.
///
/// - Two to four windows go to the corners, each to one near where it is. Two
///   windows take opposite corners. One window is only moved into the area.
/// - From five windows on, the corners are full and the rest are spread along
///   the edges between them.
/// - The lower a window sits, the further in front it is: a window that lies
///   over a lower one would hide that one's title bar.
///
/// Where the windows go is a choice among a few layouts (which corners, how
/// many windows on which edge). Each layout gives every window the place
/// nearest to where it is. With up to four windows the layout that moves the
/// windows least wins, so each window goes to a corner near it. From five on
/// the layout that hides the least of the title bars wins, then the one with
/// the least overlap, then the one that moves the windows least; windows of
/// that layout then change places as long as that shows more of the title
/// bars.
public enum GentleArrange {
    /// The strip at the top of a window that has to stay in sight. Apps with
    /// a toolbar have a taller title bar; this is the plain one.
    static let titleBarHeight: CGFloat = 28

    /// Overlaps smaller than this (in square points) are rounding noise.
    static let overlapTolerance: CGFloat = 1

    /// The share of one title bar that has to come into sight before two
    /// windows change places: a point or two is no reason to move them.
    static let exchangeGain: CGFloat = 0.05

    /// Two opposite edges that share more windows than this only get them
    /// split evenly: the number of layouts grows with the cube of the count.
    static let exhaustiveSplitLimit = 12

    /// The new frame of each window, in the order the windows were given.
    public static func arrange(_ windows: [CGRect], in area: CGRect) -> [CGRect] {
        // Whole points, so a window of a whole size at an edge is never a
        // fraction outside.
        let area = area.shrunkToWholePoints
        let isFinite = (windows + [area]).allSatisfy { rect in
            [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite)
        }
        guard isFinite, area.width > 0, area.height > 0, !windows.isEmpty else { return windows }
        guard windows.count > 1 else { return [moved(windows[0], into: area)] }

        var best: (placement: Placement, score: Score)?
        for layout in layouts(count: windows.count) {
            var placement = place(windows, at: layout, in: area)
            if windows.count <= 4 {
                placement.frames = pulledToCenter(placement, in: area)
            }
            let score = Score(of: placement.frames, movedFrom: windows)
            if best.map({ score.isBetter(than: $0.score, nearestFirst: windows.count <= 4) }) ?? true {
                best = (placement, score)
            }
        }
        guard let best else { return windows }
        guard windows.count > 4 else { return best.placement.frames }
        return exchanged(best.placement, score: best.score, movedFrom: windows, in: area).frames
    }

    /// The sum of the pairwise overlaps between the frames: 0 means no two
    /// windows overlap.
    public static func totalOverlap(_ frames: [CGRect]) -> CGFloat {
        var total: CGFloat = 0
        for i in frames.indices {
            for j in frames.indices where j > i {
                total += frames[i].overlapArea(with: frames[j])
            }
        }
        return total
    }

    // MARK: - Layouts

    /// A place given as the share of the free space to the left of and above
    /// the window: (0, 0) is the top-left corner, (1, 1) the bottom-right one,
    /// (0, 0.5) the middle of the left edge. The window's size decides how
    /// many points that is, so windows of any size touch the same edge.
    struct Slot: Equatable {
        var x: CGFloat
        var y: CGFloat

        static let topLeft = Slot(x: 0, y: 0)
        static let topRight = Slot(x: 1, y: 0)
        static let bottomLeft = Slot(x: 0, y: 1)
        static let bottomRight = Slot(x: 1, y: 1)
    }

    /// The layouts to choose from, each with one slot per window.
    static func layouts(count: Int) -> [[Slot]] {
        let corners: [Slot] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        switch count {
        case ...1:
            return []
        case 2:
            return [[.topLeft, .bottomRight], [.topRight, .bottomLeft]]
        case 3:
            return corners.indices.reversed().map { missing in
                corners.enumerated().filter { $0.offset != missing }.map(\.element)
            }
        case 4:
            return [corners]
        default:
            return edgeSplits(extra: count - 4).map { split in
                corners
                    + between(split.left).map { Slot(x: 0, y: $0) }
                    + between(split.right).map { Slot(x: 1, y: $0) }
                    + between(split.top).map { Slot(x: $0, y: 0) }
                    + between(split.bottom).map { Slot(x: $0, y: 1) }
            }
        }
    }

    /// The ways to hand `extra` windows to the four edges.
    static func edgeSplits(extra: Int) -> [(left: Int, right: Int, top: Int, bottom: Int)] {
        var splits: [(left: Int, right: Int, top: Int, bottom: Int)] = []
        for sides in stride(from: extra, through: 0, by: -1) {
            for (left, right) in pairs(summingTo: sides) {
                for (top, bottom) in pairs(summingTo: extra - sides) {
                    splits.append((left, right, top, bottom))
                }
            }
        }
        return splits
    }

    private static func pairs(summingTo total: Int) -> [(Int, Int)] {
        guard total > exhaustiveSplitLimit else {
            return (0...total).map { (total - $0, $0) }
        }
        let half = total / 2
        return total % 2 == 0 ? [(half, half)] : [(half + 1, half), (half, half + 1)]
    }

    /// `count` shares spread evenly between the two ends of an edge.
    private static func between(_ count: Int) -> [CGFloat] {
        (0..<count).map { CGFloat($0 + 1) / CGFloat(count + 1) }
    }

    // MARK: - Placing

    static func frame(of window: CGRect, at slot: Slot, in area: CGRect) -> CGRect {
        CGRect(
            x: position(area.minX, area.width, window.width, share: slot.x),
            y: position(area.minY, area.height, window.height, share: slot.y),
            width: window.width,
            height: window.height
        )
    }

    /// Where a window of `length` starts along one direction of the area. A
    /// window longer than the area starts at the area's edge, where its
    /// title bar and its close button are.
    private static func position(_ start: CGFloat, _ room: CGFloat, _ length: CGFloat, share: CGFloat) -> CGFloat {
        let free = room - length
        guard free > 0 else { return start }
        // Rounded down at the far end: a window with a fraction in its size
        // would reach past the edge otherwise.
        return min((start + share * free).rounded(), (start + free).rounded(.down))
    }

    private static func moved(_ window: CGRect, into area: CGRect) -> CGRect {
        let x = min(max(window.minX, area.minX), max(area.minX, (area.maxX - window.width).rounded(.down)))
        let y = min(max(window.minY, area.minY), max(area.minY, (area.maxY - window.height).rounded(.down)))
        return CGRect(x: x.rounded(), y: y.rounded(), width: window.width, height: window.height)
    }

    /// Where every window is, and the slot that put it there.
    struct Placement {
        var frames: [CGRect]
        var slots: [Slot]
    }

    /// Every window at one slot, so that the windows move as little as
    /// possible in total.
    private static func place(_ windows: [CGRect], at slots: [Slot], in area: CGRect) -> Placement {
        let candidates = windows.map { window in
            slots.map { frame(of: window, at: $0, in: area) }
        }
        let costs = zip(windows, candidates).map { window, frames in
            frames.map { distance(window.center, $0.center) }
        }
        let chosen = assignment(costs)
        return Placement(
            frames: candidates.indices.map { candidates[$0][chosen[$0]] },
            slots: chosen.map { slots[$0] }
        )
    }

    /// Two windows of the layout change places whenever that shows clearly
    /// more of the title bars, until no change does. The nearest place is not always
    /// the best one: a wide window next to another wide one covers its title
    /// bar, and a narrow one there does not. Less overlap alone is no reason:
    /// windows would cross the display for a small gain.
    private static func exchanged(
        _ start: Placement,
        score startScore: Score,
        movedFrom windows: [CGRect],
        in area: CGRect
    ) -> Placement {
        var placement = start
        var score = startScore
        for _ in 0..<windows.count {
            var improved = false
            for first in windows.indices {
                for second in windows.indices where second > first {
                    var candidate = placement
                    candidate.slots.swapAt(first, second)
                    candidate.frames[first] = frame(of: windows[first], at: candidate.slots[first], in: area)
                    candidate.frames[second] = frame(of: windows[second], at: candidate.slots[second], in: area)
                    let candidateScore = Score(of: candidate.frames, movedFrom: windows)
                    if candidateScore.hiddenTitles < score.hiddenTitles - exchangeGain {
                        placement = candidate
                        score = candidateScore
                        improved = true
                    }
                }
            }
            if !improved { break }
        }
        return placement
    }

    /// The column each row takes so that the sum of the costs is the smallest
    /// (the Hungarian algorithm, for a square matrix).
    static func assignment(_ costs: [[CGFloat]]) -> [Int] {
        let count = costs.count
        guard count > 0 else { return [] }
        var rowPotential = [CGFloat](repeating: 0, count: count + 1)
        var columnPotential = [CGFloat](repeating: 0, count: count + 1)
        // Index 0 is a spare column that holds the row being added.
        var rowOfColumn = [Int](repeating: 0, count: count + 1)
        var previousColumn = [Int](repeating: 0, count: count + 1)
        for row in 1...count {
            rowOfColumn[0] = row
            var column = 0
            var slack = [CGFloat](repeating: .infinity, count: count + 1)
            var visited = [Bool](repeating: false, count: count + 1)
            repeat {
                visited[column] = true
                let current = rowOfColumn[column]
                var delta = CGFloat.infinity
                var next = 0
                for candidate in 1...count where !visited[candidate] {
                    let reduced = costs[current - 1][candidate - 1] - rowPotential[current] - columnPotential[candidate]
                    if reduced < slack[candidate] {
                        slack[candidate] = reduced
                        previousColumn[candidate] = column
                    }
                    if slack[candidate] < delta {
                        delta = slack[candidate]
                        next = candidate
                    }
                }
                // No way on: a cost that is not a number. Never from frames
                // that are finite, but this loop must not run for ever.
                guard delta.isFinite else { return Array(costs.indices) }
                for candidate in 0...count {
                    if visited[candidate] {
                        rowPotential[rowOfColumn[candidate]] += delta
                        columnPotential[candidate] -= delta
                    } else {
                        slack[candidate] -= delta
                    }
                }
                column = next
            } while rowOfColumn[column] != 0
            repeat {
                let previous = previousColumn[column]
                rowOfColumn[column] = rowOfColumn[previous]
                column = previous
            } while column != 0
        }
        var result = [Int](repeating: 0, count: count)
        for column in 1...count {
            result[rowOfColumn[column] - 1] = column - 1
        }
        return result
    }

    /// Windows in the corners that leave the middle of the area empty are
    /// moved together until they meet, and the group is centred: the free
    /// space ends up around the windows, not between them. Each direction is
    /// done on its own, and only when the widest (tallest) windows of both
    /// sides fit next to each other; otherwise the windows keep their edge.
    /// A direction is also left alone when it would hide more of the title
    /// bars: two windows that overlap sideways get the same top edge when
    /// the rows are moved together.
    private static func pulledToCenter(_ placement: Placement, in area: CGRect) -> [CGRect] {
        var frames = placement.frames
        for horizontal in [true, false] {
            let pulled = pulled(frames, slots: placement.slots, horizontal: horizontal, in: area)
            let before = hiddenTitles(of: frames, backToFront: stackingOrder(of: frames))
            let after = hiddenTitles(of: pulled, backToFront: stackingOrder(of: pulled))
            if after <= before + Score.titleTolerance {
                frames = pulled
            }
        }
        return frames
    }

    private static func pulled(_ frames: [CGRect], slots: [Slot], horizontal: Bool, in area: CGRect) -> [CGRect] {
        let share: (Slot) -> CGFloat = { horizontal ? $0.x : $0.y }
        let length: (CGRect) -> CGFloat = { horizontal ? $0.width : $0.height }
        let near = frames.indices.filter { share(slots[$0]) == 0 }
        let far = frames.indices.filter { share(slots[$0]) == 1 }
        let nearLength = near.map { length(frames[$0]) }.max() ?? 0
        let farLength = far.map { length(frames[$0]) }.max() ?? 0
        let start = horizontal ? area.minX : area.minY
        let room = horizontal ? area.width : area.height
        guard !near.isEmpty, !far.isEmpty, nearLength + farLength <= room else { return frames }
        let middle = (start + (room - nearLength - farLength) / 2 + nearLength).rounded()
        var result = frames
        for index in near {
            if horizontal { result[index].origin.x = middle - frames[index].width }
            else { result[index].origin.y = middle - frames[index].height }
        }
        for index in far {
            if horizontal { result[index].origin.x = middle } else { result[index].origin.y = middle }
        }
        return result
    }

    // MARK: - Stacking and scoring

    /// The windows from the rearmost to the frontmost, as indices. Higher
    /// windows are behind, so a lower one is in front of every window it lies
    /// over and its title bar shows. Of two windows at the same height the
    /// wider one is behind: more of its title bar is left to show.
    public static func stackingOrder(of frames: [CGRect]) -> [Int] {
        frames.indices.sorted { a, b in
            if frames[a].minY != frames[b].minY { return frames[a].minY < frames[b].minY }
            if frames[a].width != frames[b].width { return frames[a].width > frames[b].width }
            return a < b
        }
    }

    /// How much of the title bars is behind another window: the hidden share
    /// of each window's title bar, added up.
    static func hiddenTitles(of frames: [CGRect], backToFront: [Int]) -> CGFloat {
        var total: CGFloat = 0
        for (position, index) in backToFront.enumerated() {
            let window = frames[index]
            guard window.width > 0, window.height > 0 else { continue }
            let titleBar = CGRect(
                x: window.minX,
                y: window.minY,
                width: window.width,
                height: min(titleBarHeight, window.height)
            )
            let covered: [(CGFloat, CGFloat)] = backToFront[(position + 1)...].compactMap { front in
                let shared = frames[front].intersection(titleBar)
                guard shared.area > 0 else { return nil }
                return (shared.minX, shared.maxX)
            }
            total += unionLength(covered) / window.width
        }
        return total
    }

    private static func unionLength(_ spans: [(CGFloat, CGFloat)]) -> CGFloat {
        var total: CGFloat = 0
        var end = -CGFloat.infinity
        for span in spans.sorted(by: { $0.0 < $1.0 }) where span.1 > end {
            total += span.1 - max(span.0, end)
            end = span.1
        }
        return total
    }

    private struct Score {
        /// A thousandth of one title bar is below a point on any display.
        static let titleTolerance: CGFloat = 0.001

        var hiddenTitles: CGFloat
        var overlap: CGFloat
        var movement: CGFloat

        init(of frames: [CGRect], movedFrom windows: [CGRect]) {
            hiddenTitles = GentleArrange.hiddenTitles(of: frames, backToFront: GentleArrange.stackingOrder(of: frames))
            overlap = GentleArrange.totalOverlap(frames)
            movement = zip(windows, frames).reduce(CGFloat(0)) { $0 + distance($1.0.center, $1.1.center) }
        }

        func isBetter(than other: Score, nearestFirst: Bool) -> Bool {
            if nearestFirst, abs(movement - other.movement) > 0.5 { return movement < other.movement }
            if abs(hiddenTitles - other.hiddenTitles) > Score.titleTolerance { return hiddenTitles < other.hiddenTitles }
            if abs(overlap - other.overlap) > GentleArrange.overlapTolerance { return overlap < other.overlap }
            return movement < other.movement
        }
    }
}
