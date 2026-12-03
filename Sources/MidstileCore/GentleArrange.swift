import CoreGraphics

/// "Weak tiling": spreads windows over a display so they overlap as little as
/// possible while keeping their sizes and staying near where they were.
///
/// The placement is greedy and deterministic:
///
/// 1. Each window is first made to fit the area (shrunk only if it is larger).
/// 2. Windows are placed largest first (ties by input order), since the big
///    ones are the hardest to fit and the small ones can fill the gaps.
/// 3. For each window the candidate positions are every combination of an x
///    and a y taken from: the area's edges, the window's own (clamped) position,
///    and the edges of the windows already placed (just right of / left of,
///    just below / above). Candidates that would leave the area are dropped.
/// 4. The candidate with the least overlap with the windows already placed
///    wins; ties go to the one closest to the window's original position, then
///    to the top-most, then the left-most.
/// 5. Only when every candidate overlaps is the window shrunk, in steps of 10%
///    down to half its size, and the first size that fits without overlap is
///    used. If none does, the window keeps its size at the least-overlapping
///    position.
public enum GentleArrange {
    /// Overlaps smaller than this (in square points) are rounding noise.
    static let overlapTolerance: CGFloat = 1

    /// The shrink steps tried, in percent of the window's size.
    static let shrinkSteps: [CGFloat] = [90, 80, 70, 60, 50]

    /// The new frame of each window, in the order the windows were given.
    public static func arrange(_ windows: [CGRect], in area: CGRect) -> [CGRect] {
        guard area.width > 0, area.height > 0 else { return windows }
        let fitted = windows.map { ScreenLayout.clamp($0.roundedToPoints, into: area) }
        let order = fitted.indices.sorted { a, b in
            let areaA = fitted[a].area
            let areaB = fitted[b].area
            if areaA != areaB { return areaA > areaB }
            return a < b
        }

        var placed: [CGRect] = []
        var result = fitted
        for index in order {
            let window = fitted[index]
            var choice = bestPosition(size: window.size, original: window.origin, placed: placed, area: area)
            if choice.overlap > overlapTolerance {
                for percent in shrinkSteps {
                    let size = CGSize(
                        width: (window.width * percent / 100).rounded(),
                        height: (window.height * percent / 100).rounded()
                    )
                    let shrunk = bestPosition(size: size, original: window.origin, placed: placed, area: area)
                    if shrunk.overlap <= overlapTolerance {
                        choice = shrunk
                        break
                    }
                }
            }
            result[index] = choice.frame
            placed.append(choice.frame)
        }
        return result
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

    private struct Choice {
        var frame: CGRect
        var overlap: CGFloat
        var distance: CGFloat
    }

    private static func bestPosition(size: CGSize, original: CGPoint, placed: [CGRect], area: CGRect) -> Choice {
        var xs: [CGFloat] = [area.minX, area.maxX - size.width, original.x]
        var ys: [CGFloat] = [area.minY, area.maxY - size.height, original.y]
        for other in placed {
            xs.append(other.maxX)
            xs.append(other.minX - size.width)
            ys.append(other.maxY)
            ys.append(other.minY - size.height)
        }
        let validXs = unique(xs.filter { $0 >= area.minX - 0.5 && $0 + size.width <= area.maxX + 0.5 })
        let validYs = unique(ys.filter { $0 >= area.minY - 0.5 && $0 + size.height <= area.maxY + 0.5 })

        // The original position is always valid (it was clamped into the
        // area), so there is always at least one candidate.
        var best = Choice(
            frame: CGRect(origin: original, size: size),
            overlap: overlap(of: CGRect(origin: original, size: size), with: placed),
            distance: 0
        )
        for y in validYs {
            for x in validXs {
                let frame = CGRect(x: x, y: y, width: size.width, height: size.height)
                let candidate = Choice(
                    frame: frame,
                    overlap: overlap(of: frame, with: placed),
                    distance: distance(frame.origin, original)
                )
                if isBetter(candidate, than: best) {
                    best = candidate
                }
            }
        }
        return best
    }

    private static func isBetter(_ a: Choice, than b: Choice) -> Bool {
        let overlapA = a.overlap <= overlapTolerance ? 0 : a.overlap
        let overlapB = b.overlap <= overlapTolerance ? 0 : b.overlap
        if overlapA != overlapB { return overlapA < overlapB }
        if a.distance != b.distance { return a.distance < b.distance }
        if a.frame.minY != b.frame.minY { return a.frame.minY < b.frame.minY }
        return a.frame.minX < b.frame.minX
    }

    private static func overlap(of frame: CGRect, with placed: [CGRect]) -> CGFloat {
        placed.reduce(CGFloat(0)) { $0 + frame.overlapArea(with: $1) }
    }

    private static func unique(_ values: [CGFloat]) -> [CGFloat] {
        var seen: [CGFloat] = []
        for value in values.map({ $0.rounded() }) where !seen.contains(value) {
            seen.append(value)
        }
        return seen.sorted()
    }
}
