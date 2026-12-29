import CoreGraphics

/// What one action moved, for putting the windows back: where each window was
/// before the action and where it ended up. The windows are named by their
/// index in a list the caller keeps.
public struct RestorePoint: Equatable, Sendable {
    public struct Move: Equatable, Sendable {
        public var index: Int
        public var before: CGRect
        public var after: CGRect

        public init(index: Int, before: CGRect, after: CGRect) {
            self.index = index
            self.before = before
            self.after = after
        }
    }

    /// A window as it is when it is to be put back.
    public struct Window: Equatable, Sendable {
        public var frame: CGRect
        /// In full screen, minimized, or of a hidden app.
        public var isAway: Bool
        /// Whether Auto Tile keeps it on a tile, and would move it back there.
        public var isAutoTiled: Bool

        public init(frame: CGRect, isAway: Bool = false, isAutoTiled: Bool = false) {
            self.frame = frame
            self.isAway = isAway
            self.isAutoTiled = isAutoTiled
        }
    }

    public struct Target: Equatable, Sendable {
        public var index: Int
        public var frame: CGRect

        public init(index: Int, frame: CGRect) {
            self.index = index
            self.frame = frame
        }
    }

    /// How far a window may be from where the action left it and still count
    /// as untouched since. Apps round the frames they are given.
    public static let defaultTolerance: CGFloat = 2

    public let moves: [Move]
    /// The displays when the action began.
    private let displays: [CGRect]

    /// - Parameters:
    ///   - after: where each window is once the action is done, nil for one
    ///     that cannot be read.
    ///   - screens: the displays when the old frames were read.
    /// - Returns: nil when the action moved nothing. There is nothing to put
    ///   back then, so an earlier restore point stays the one that counts.
    public init?(before: [CGRect], after: [CGRect?], screens: [Screen]) {
        moves = zip(before, after).enumerated().compactMap { index, frames in
            guard let after = frames.1, after.edgeDeviation(from: frames.0) >= 1 else { return nil }
            return Move(index: index, before: frames.0, after: after)
        }
        displays = screens.map(\.frame)
        if moves.isEmpty { return nil }
    }

    /// The windows to put back, and where. Left out are windows that are gone,
    /// away (as for the other actions on many windows) or kept on a tile, and those that are no longer where
    /// the action left them: the user has moved them since.
    ///
    /// - Parameter windows: the windows as they are now, by index; no entry
    ///   for one that is gone or cannot be read.
    public func targets(
        for windows: [Int: Window],
        in screens: [Screen],
        separateSpaces: Bool,
        tolerance: CGFloat = defaultTolerance
    ) -> [Target] {
        moves.compactMap { move in
            guard let window = windows[move.index], !window.isAway, !window.isAutoTiled,
                  window.frame.edgeDeviation(from: move.after) <= tolerance
            else { return nil }
            return destination(of: move.before, in: screens, separateSpaces: separateSpaces)
                .map { Target(index: move.index, frame: $0) }
        }
    }

    /// The old frame as it was, even one that is partly off the screen: that
    /// is where the window was. Only when the displays have changed in the
    /// meantime is it made visible, since its display may be gone. nil when
    /// that is not possible.
    private func destination(of frame: CGRect, in screens: [Screen], separateSpaces: Bool) -> CGRect? {
        let visibleFrames = screens.map(\.visibleFrame)
        guard screens.map(\.frame) != displays,
              OffscreenRescue.isOffscreen(frame, visibleFrames: visibleFrames, separateSpaces: separateSpaces)
        else { return frame }
        return OffscreenRescue.rescuedFrame(for: frame, visibleFrames: visibleFrames)
    }
}
