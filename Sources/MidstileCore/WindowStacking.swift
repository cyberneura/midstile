import CoreGraphics

/// Compares the order windows are stacked in with the order they should be
/// in. Raising windows of several apps does not always end in the order the
/// raises were made in, so the result is read back and compared.
public enum WindowStacking {
    public struct Window: Equatable {
        public var pid: Int32
        public var frame: CGRect

        public init(pid: Int32, frame: CGRect) {
            self.pid = pid
            self.frame = frame
        }
    }

    /// The windows found in the window server's list, rearmost first, as
    /// indices into `windows`. `entries` is in the list's order, frontmost
    /// first. A window is found by its app and its frame: an entry belongs
    /// to the window of its app whose frame is nearest to its bounds, within
    /// `tolerance`. A window that is not in the list is left out.
    public static func backToFront(
        of windows: [Window],
        in entries: [WindowListEntry],
        tolerance: CGFloat = WindowHitTest.defaultTolerance
    ) -> [Int] {
        var frontToBack: [Int] = []
        for entry in entries where entry.layer == 0 && entry.alpha > 0 {
            let candidates = windows.indices.filter { index in
                !frontToBack.contains(index) && windows[index].pid == entry.pid
                    && windows[index].frame.edgeDeviation(from: entry.bounds) <= tolerance
            }
            let match = candidates.min { a, b in
                windows[a].frame.edgeDeviation(from: entry.bounds) < windows[b].frame.edgeDeviation(from: entry.bounds)
            }
            if let match { frontToBack.append(match) }
        }
        return frontToBack.reversed()
    }

    /// Whether every two windows that overlap are stacked the way `wanted`
    /// has them. Not compared: windows that do not overlap, a window that is
    /// missing from `actual`, and two windows of one app on the same spot,
    /// which the window list cannot tell apart.
    public static func isRespected(
        _ wanted: [Int],
        by actual: [Int],
        windows: [Window],
        tolerance: CGFloat = WindowHitTest.defaultTolerance
    ) -> Bool {
        var depth: [Int: Int] = [:]
        for (position, index) in actual.enumerated() {
            depth[index] = position
        }
        for (position, behind) in wanted.enumerated() {
            for front in wanted[(position + 1)...] {
                guard let behindDepth = depth[behind], let frontDepth = depth[front],
                      windows.indices.contains(behind), windows.indices.contains(front)
                else { continue }
                let (back, top) = (windows[behind], windows[front])
                if back.pid == top.pid, back.frame.edgeDeviation(from: top.frame) <= tolerance { continue }
                guard back.frame.overlapArea(with: top.frame) > GentleArrange.overlapTolerance else { continue }
                if behindDepth > frontDepth { return false }
            }
        }
        return true
    }

    /// The entries lying over one of the windows, without the windows
    /// themselves. A window that is not in the list is not looked at.
    public static func entries(
        covering windows: [Window],
        in entries: [WindowListEntry],
        tolerance: CGFloat = WindowHitTest.defaultTolerance
    ) -> [WindowListEntry] {
        let ordinary = entries.filter { $0.layer == 0 && $0.alpha > 0 }
        func isOneOfThem(_ entry: WindowListEntry) -> Bool {
            windows.contains { $0.pid == entry.pid && $0.frame.edgeDeviation(from: entry.bounds) <= tolerance }
        }
        return ordinary.indices.filter { front in
            !isOneOfThem(ordinary[front]) && ordinary[(front + 1)...].contains { behind in
                isOneOfThem(behind)
                    && ordinary[front].bounds.overlapArea(with: behind.bounds) > GentleArrange.overlapTolerance
            }
        }.map { ordinary[$0] }
    }
}
