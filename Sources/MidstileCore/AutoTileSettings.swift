import CoreGraphics

/// Which displays are tiled automatically. Displays are named by a key that
/// stays the same across restarts and reconnections, so a display that is
/// unplugged keeps its setting.
public struct AutoTileSettings: Codable, Equatable, Sendable {
    public struct Display: Codable, Equatable, Sendable {
        public var isOn: Bool
        /// Leaves the strip free where macOS shows its notifications.
        public var avoidsNotifications: Bool

        public init(isOn: Bool = false, avoidsNotifications: Bool = false) {
            self.isOn = isOn
            self.avoidsNotifications = avoidsNotifications
        }

        public var mode: Mode {
            get {
                guard isOn else { return .off }
                return avoidsNotifications ? .onAvoidingNotifications : .on
            }
            set {
                isOn = newValue != .off
                // Off keeps the choice for the next time it is switched on.
                if isOn { avoidsNotifications = newValue == .onAvoidingNotifications }
            }
        }
    }

    /// Both settings of a display as one choice, in menu order.
    public enum Mode: CaseIterable, Sendable {
        case on
        case onAvoidingNotifications
        case off

        public var title: String {
            switch self {
            case .on: return "On"
            case .onAvoidingNotifications: return "On, Keeping Notification Area Free"
            case .off: return "Off"
            }
        }
    }

    private var displays: [String: Display] = [:]

    public init() {}

    public subscript(key: String) -> Display {
        get { displays[key] ?? Display() }
        set { displays[key] = newValue }
    }

    public mutating func setAll(_ isOn: Bool, keys: [String]) {
        for key in keys { self[key].isOn = isOn }
    }

    /// The part of a display's visible frame the tiles fill, nil when the
    /// display is not tiled.
    public func area(for key: String, visibleFrame: CGRect) -> CGRect? {
        let display = self[key]
        guard display.isOn else { return nil }
        return display.avoidsNotifications ? NotificationStrip.areaBeside(in: visibleFrame) : visibleFrame
    }
}
