import CoreGraphics

/// Hiding macOS's notifications by moving their window off the displays.
/// Nothing is dismissed: moved back, the notifications are as they were.
public enum NotificationHiding {
    /// Farther than any arrangement of displays reaches.
    private static let distance: CGFloat = 30000

    /// A window of Notification Center that holds notifications.
    public struct Window: Equatable, Sendable {
        /// In AX coordinates.
        public var origin: CGPoint
        /// Identifiers of the notifications in it.
        public var notifications: Set<String>

        public init(origin: CGPoint, notifications: Set<String>) {
            self.origin = origin
            self.notifications = notifications
        }
    }

    public enum Step: Equatable, Sendable {
        case keepHidden
        /// A notification has arrived since: bring the window back.
        case showAgain
        /// Nothing is hidden any more.
        case finished
    }

    /// The place itself tells that a window is hidden, so one left behind by
    /// a crash can be recognised.
    public static func isHidden(_ origin: CGPoint) -> Bool {
        origin.x < -distance / 2
    }

    public static func hiddenOrigin(for origin: CGPoint) -> CGPoint {
        isHidden(origin) ? origin : CGPoint(x: origin.x - distance, y: origin.y - distance)
    }

    public static func shownOrigin(for origin: CGPoint) -> CGPoint {
        isHidden(origin) ? CGPoint(x: origin.x + distance, y: origin.y + distance) : origin
    }

    /// What to do after Notification Center has reported a change.
    ///
    /// - Parameter known: the notifications there were when they were hidden.
    public static func step(known: Set<String>, windows: [Window]) -> Step {
        let hidden = windows.filter { isHidden($0.origin) }
        if hidden.isEmpty { return .finished }
        return hidden.allSatisfy { $0.notifications.isSubset(of: known) } ? .keepHidden : .showAgain
    }
}
