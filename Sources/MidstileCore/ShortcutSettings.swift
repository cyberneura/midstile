/// The global shortcuts as the user has them. Only what differs from the
/// defaults is kept, so that an action the user left alone follows a default
/// that changes in a later version.
public struct ShortcutSettings: Codable, Equatable, Sendable {
    private struct Change: Codable, Equatable, Sendable {
        var isOn = true
        /// nil for the default. Kept while the shortcut is off.
        var hotKey: HotKey?
    }

    /// By `WindowAction.rawValue`, so an action this version does not know
    /// does not make the settings unreadable.
    private var changes: [String: Change] = [:]

    public init() {}

    /// Whether every action has its default.
    public var isDefault: Bool { changes.isEmpty }

    /// The shortcut chosen for an action, also when it is off.
    public func hotKey(for action: WindowAction) -> HotKey {
        changes[action.rawValue]?.hotKey ?? action.defaultHotKey
    }

    /// False when the user switched it off, and for a default whose keys the
    /// user has given to another action. That is refused when it is made, but
    /// comes about when a later version has a new default.
    public func isOn(_ action: WindowAction) -> Bool {
        let change = changes[action.rawValue]
        guard change?.isOn ?? true else { return false }
        guard change?.hotKey == nil else { return true }
        return !WindowAction.allCases.contains { other in
            guard other != action, let change = changes[other.rawValue], change.isOn, let hotKey = change.hotKey else { return false }
            return hotKey.isSameKeys(as: action.defaultHotKey)
        }
    }

    /// The shortcut to register, nil when it is off.
    public func activeHotKey(for action: WindowAction) -> HotKey? {
        isOn(action) ? hotKey(for: action) : nil
    }

    /// Gives an action a shortcut and switches it on.
    ///
    /// - Returns: the other action that has these keys already. Nothing is
    ///   changed then; nil when it was done.
    public mutating func assign(_ hotKey: HotKey, to action: WindowAction) -> WindowAction? {
        if let other = holder(of: hotKey, besides: action) { return other }
        set(Change(isOn: true, hotKey: hotKey.isSameKeys(as: action.defaultHotKey) ? nil : hotKey), for: action)
        return nil
    }

    /// Switches a shortcut on or off. Returns the same as `assign`.
    public mutating func setOn(_ isOn: Bool, for action: WindowAction) -> WindowAction? {
        if isOn, let other = holder(of: hotKey(for: action), besides: action) { return other }
        set(Change(isOn: isOn, hotKey: changes[action.rawValue]?.hotKey), for: action)
        return nil
    }

    public mutating func restoreDefaults() {
        changes = [:]
    }

    private func holder(of hotKey: HotKey, besides action: WindowAction) -> WindowAction? {
        WindowAction.allCases.first { other in
            other != action && activeHotKey(for: other)?.isSameKeys(as: hotKey) == true
        }
    }

    private mutating func set(_ change: Change, for action: WindowAction) {
        changes[action.rawValue] = change == Change() ? nil : change
    }
}
