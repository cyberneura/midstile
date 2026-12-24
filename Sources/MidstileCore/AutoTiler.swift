import CoreGraphics
import Foundation

/// Decides where the windows of the automatically tiled displays go. It
/// remembers the order of the windows on each display, so that a new window
/// goes last and a dragged one can change places, and what became of each
/// window it placed, so that a window that cannot take its tile's size is not
/// placed again and again.
public struct AutoTiler {
    public struct Window: Equatable {
        public var id: Int
        public var pid: Int32
        public var frame: CGRect
        /// False when the app did not answer and `frame` is an older one: the
        /// window keeps its tile but is not moved.
        public var isCurrent: Bool

        public init(id: Int, pid: Int32, frame: CGRect, isCurrent: Bool = true) {
            self.id = id
            self.pid = pid
            self.frame = frame
            self.isCurrent = isCurrent
        }
    }

    public struct Display: Equatable {
        public var key: String
        public var frame: CGRect
        /// What the tiles fill; nil when the display is not tiled.
        public var area: CGRect?

        public init(key: String, frame: CGRect, area: CGRect?) {
            self.key = key
            self.frame = frame
            self.area = area
        }
    }

    public struct Placement: Equatable {
        public var id: Int
        public var frame: CGRect
        public var area: CGRect
    }

    private struct Tile {
        var pid: Int32
        var target: CGRect
        /// Where the window ended up when it was placed.
        var reached: CGRect
        var attempts = 0
        /// When the window was last found away from its tile.
        var lastMove: TimeInterval = 0
    }

    static let tolerance: CGFloat = 2
    /// An app that keeps moving its window away wins after this many
    /// placements on one tile. However slowly it does so, they are only
    /// forgotten when the window has stayed in place for `quietPeriod`.
    static let maximumAttempts = 5
    static let quietPeriod: TimeInterval = 60

    private var orders: [String: [Int]] = [:]
    private var tiles: [Int: Tile] = [:]
    /// Windows a drop has put on a display that most of them is not on yet.
    private var dropped: Set<Int> = []
    private var spaceChanged = false
    private var displayFrames: [String: CGRect] = [:]

    public init() {}

    /// Another Space came up on some display. Its windows were tiled when it
    /// was last shown, so their places tell the order they had.
    public mutating func spaceDidChange() {
        spaceChanged = true
    }

    /// The windows to move, given all windows that can be tiled, on every
    /// display. Each one is expected to be placed and then reported to
    /// `didPlace`.
    public mutating func plan(windows: [Window], displays: [Display], now: TimeInterval) -> [Placement] {
        let byID = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let tiled = displays.filter { $0.area != nil }
        // When the displays were rearranged, a window that did not move can be
        // on another one all the same.
        let frames = Dictionary(displays.map { ($0.key, $0.frame) }, uniquingKeysWith: { first, _ in first })
        let homes = homes(of: windows, displays: displays, keepingPlaced: frames == displayFrames)
        displayFrames = frames
        var newOrders: [String: [Int]] = [:]
        var placements: [Placement] = []
        for display in tiled {
            guard let area = display.area else { continue }
            let here = windows.filter { homes[$0.id] == display.key }
            let order = order(of: here, on: display.key, area: area, allWindows: byID)
            newOrders[display.key] = order
            for (id, target) in zip(order, GridTiling.frames(count: order.count, in: area)) {
                guard let window = byID[id], window.isCurrent, place(window, at: target, now: now) else { continue }
                placements.append(Placement(id: id, frame: target, area: area))
            }
        }
        orders = newOrders
        let ordered = Set(newOrders.values.joined())
        tiles = tiles.filter { ordered.contains($0.key) }
        dropped = []
        spaceChanged = false
        return placements
    }

    /// Reports where a placed window ended up; nil when the app refused or did
    /// not answer, so that the next `plan` tries again.
    public mutating func didPlace(_ id: Int, reached: CGRect?) {
        tiles[id]?.reached = reached ?? .null
    }

    /// Where to move a window that came out larger than its tile, so that it
    /// covers a neighbour instead of reaching out of the area. nil when it is
    /// fine where it is, or is still where it was `before`, away from its tile
    /// (some apps answer before they have moved the window).
    public static func origin(for placement: Placement, before: CGRect, reached: CGRect) -> CGPoint? {
        let target = placement.frame
        let isAtTile = abs(reached.minX - target.minX) <= tolerance && abs(reached.minY - target.minY) <= tolerance
        guard isAtTile || !same(reached, before) else { return nil }
        let area = placement.area
        let origin = CGPoint(
            x: max(area.minX, min(reached.minX, area.maxX - reached.width)),
            y: max(area.minY, min(reached.minY, area.maxY - reached.height))
        )
        let isInside = abs(origin.x - reached.minX) <= tolerance && abs(origin.y - reached.minY) <= tolerance
        return isInside ? nil : origin
    }

    /// The user let go of a window at `point`. On its own display it changes
    /// places with the window whose tile is there; from another display it is
    /// put in at that tile. Everything else (a resize, a drop outside the
    /// tiles) changes nothing, and the next `plan` puts the window back.
    ///
    /// - Parameter previous: the window's frame before the mouse button went
    ///   down, if known.
    public mutating func drop(_ window: Window, previous: CGRect?, at point: CGPoint, displays: [Display]) {
        tiles[window.id]?.attempts = 0
        guard window.frame.insetBy(dx: -10, dy: -10).contains(point),
              let display = displays.first(where: { $0.frame.contains(point) }), let area = display.area
        else { return }
        let placed = tiles[window.id].flatMap { $0.reached.isNull ? nil : $0.reached }
        guard let start = placed ?? previous, !Self.same(window.frame, start),
              abs(window.frame.width - start.width) <= Self.tolerance,
              abs(window.frame.height - start.height) <= Self.tolerance
        else { return }
        var order = orders[display.key] ?? []
        let index = GridTiling.frames(count: order.count, in: area).firstIndex { $0.contains(point) }
        if let from = order.firstIndex(of: window.id) {
            dropped.insert(window.id)
            guard let index else { return }
            order.swapAt(from, index)
        } else {
            for key in orders.keys { orders[key]?.removeAll { $0 == window.id } }
            order.insert(window.id, at: index ?? order.count)
            dropped.insert(window.id)
        }
        orders[display.key] = order
    }

    // MARK: - Order

    /// The display each window is on. One that is where it was placed stays
    /// on its display even if most of it reaches over to another one, which
    /// happens when it cannot be made as small as its tile.
    private func homes(of windows: [Window], displays: [Display], keepingPlaced: Bool) -> [Int: String] {
        var current: [Int: String] = [:]
        for display in displays where display.area != nil {
            for id in orders[display.key] ?? [] { current[id] = display.key }
        }
        var homes: [Int: String] = [:]
        for window in windows {
            if let key = current[window.id], dropped.contains(window.id) || (keepingPlaced && isWherePlaced(window)) {
                homes[window.id] = key
            } else if let index = ScreenLayout.bestIndex(for: window.frame, among: displays.map(\.frame)) {
                homes[window.id] = displays[index].key
            }
        }
        return homes
    }

    private func isWherePlaced(_ window: Window) -> Bool {
        guard let tile = tiles[window.id] else { return false }
        return Self.same(window.frame, tile.reached)
            || (abs(window.frame.minX - tile.target.minX) <= Self.tolerance
                && abs(window.frame.minY - tile.target.minY) <= Self.tolerance)
    }

    private func order(of windows: [Window], on key: String, area: CGRect, allWindows: [Int: Window]) -> [Int] {
        let previous = orders[key] ?? []
        let ids = Set(windows.map(\.id))
        func inReadingOrder(_ windows: [Window]) -> [Int] {
            GridTiling.readingOrder(of: windows.map(\.frame)).map { windows[$0].id }
        }
        if spaceChanged, Set(previous) != ids {
            return orderInTiles(windows, area: area) ?? inReadingOrder(windows)
        }

        var new = windows.filter { !previous.contains($0.id) }
        var order: [Int] = []
        for id in previous {
            if ids.contains(id) {
                order.append(id)
            } else if allWindows[id] == nil, let tile = tiles[id],
                      let index = new.firstIndex(where: { $0.pid == tile.pid && Self.same($0.frame, tile.reached) }) {
                // Every tab of a tabbed window is a window of its own, and
                // only the selected one is listed: another tab takes over.
                order.append(new.remove(at: index).id)
            }
        }
        return order + inReadingOrder(new)
    }

    /// The order of windows that all are in tiles already; nil if one is not.
    /// One that is larger than its tile was moved back into the area (see
    /// `origin`), so where it starts alone does not tell its tile.
    private func orderInTiles(_ windows: [Window], area: CGRect) -> [Int]? {
        let cells = GridTiling.frames(count: windows.count, in: area)
        var candidates = windows.map { window in
            (id: window.id, cells: cells.indices.filter { index in
                let frame = window.frame
                let x = max(area.minX, min(cells[index].minX, area.maxX - frame.width))
                let y = max(area.minY, min(cells[index].minY, area.maxY - frame.height))
                return abs(frame.minX - x) <= Self.tolerance && abs(frame.minY - y) <= Self.tolerance
            })
        }
        // Those with one possible tile first.
        candidates.sort { ($0.cells.count, $0.id) < ($1.cells.count, $1.id) }
        var order: [Int?] = Array(repeating: nil, count: cells.count)
        let possible = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0.cells) })
        /// Takes a possible tile, if need be by moving the window that has it
        /// to another one of its own.
        func assign(_ id: Int, trying tried: inout Set<Int>) -> Bool {
            for cell in possible[id] ?? [] where tried.insert(cell).inserted {
                if let holder = order[cell], !assign(holder, trying: &tried) { continue }
                order[cell] = id
                return true
            }
            return false
        }
        for candidate in candidates {
            var tried: Set<Int> = []
            guard assign(candidate.id, trying: &tried) else { return nil }
        }
        return order.compactMap { $0 }
    }

    // MARK: - Tiles

    /// Remembers the window's tile and says whether it has to be moved there.
    private mutating func place(_ window: Window, at target: CGRect, now: TimeInterval) -> Bool {
        var tile = tiles[window.id] ?? Tile(pid: window.pid, target: target, reached: .null)
        if tile.target != target {
            tile = Tile(pid: window.pid, target: target, reached: .null)
        }
        defer { tiles[window.id] = tile }
        if Self.same(window.frame, target) {
            tile.reached = window.frame
            return false
        }
        if Self.same(window.frame, tile.reached) { return false }
        if now - tile.lastMove >= Self.quietPeriod { tile.attempts = 0 }
        tile.lastMove = now
        guard tile.attempts < Self.maximumAttempts else {
            tile.reached = window.frame
            return false
        }
        tile.attempts += 1
        return true
    }

    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        !a.isNull && !b.isNull && a.edgeDeviation(from: b) <= tolerance
    }
}
