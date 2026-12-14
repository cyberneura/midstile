/// What the "Start at Login" menu item shows and does for each state macOS
/// reports for the login item.
public enum LoginItem {
    public enum Status: Equatable, Sendable {
        case enabled
        case notRegistered
        /// Registered, but turned off in System Settings > General > Login
        /// Items. Only the user can turn it back on there.
        case requiresApproval
        case notFound
    }

    public enum Step: Equatable, Sendable {
        case register
        case unregister
        case openSettings
    }

    public static func step(for status: Status) -> Step {
        switch status {
        case .enabled: return .unregister
        case .notRegistered, .notFound: return .register
        // Registering again is refused in this state.
        case .requiresApproval: return .openSettings
        }
    }

    public static func isOn(_ status: Status) -> Bool {
        status == .enabled
    }

    public static func menuTitle(for status: Status) -> String {
        status == .requiresApproval ? "Start at Login (Allow in Login Items Settings…)" : "Start at Login"
    }
}
