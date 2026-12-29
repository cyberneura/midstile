import CoreGraphics
import Foundation

/// Which displays are tiled automatically, and which apps' windows are left
/// alone there. Displays are named by a key that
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

    public struct App: Codable, Hashable, Sendable {
        /// The bundle identifier.
        public var id: String
        /// For showing an app that is not running.
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    private var displays: [String: Display] = [:]
    /// The apps whose windows Auto Tile neither moves nor counts, on any
    /// display, by name.
    public private(set) var appsLeftAlone: [App] = []

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case displays
        case appsLeftAlone
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displays = try container.decode([String: Display].self, forKey: .displays)
        // Not in what versions up to 0.14 stored. The displays are kept
        // whatever is wrong with it.
        appsLeftAlone = (try? container.decode([App].self, forKey: .appsLeftAlone)) ?? []
    }

    public subscript(key: String) -> Display {
        get { displays[key] ?? Display() }
        set { displays[key] = newValue }
    }

    public mutating func setAll(_ isOn: Bool, keys: [String]) {
        for key in keys { self[key].isOn = isOn }
    }

    /// - Parameter id: a bundle identifier. An app without one cannot be left
    ///   alone.
    public func leavesAlone(_ id: String?) -> Bool {
        appsLeftAlone.contains { $0.id == id }
    }

    public mutating func setLeftAlone(_ isLeftAlone: Bool, _ app: App) {
        appsLeftAlone.removeAll { $0.id == app.id }
        guard isLeftAlone else { return }
        appsLeftAlone.append(app)
        appsLeftAlone.sort { a, b in
            let order = a.name.localizedCaseInsensitiveCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }

    /// The part of a display's visible frame the tiles fill, nil when the
    /// display is not tiled.
    public func area(for key: String, visibleFrame: CGRect) -> CGRect? {
        let display = self[key]
        guard display.isOn else { return nil }
        return display.avoidsNotifications ? NotificationStrip.areaBeside(in: visibleFrame) : visibleFrame
    }
}
