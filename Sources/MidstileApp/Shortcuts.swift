import Foundation
import MidstileCore

/// The global shortcuts: keeps the user's settings and registers what they
/// ask for.
@MainActor
final class Shortcuts {
    private static let defaultsKey = "shortcuts"

    private(set) var settings: ShortcutSettings
    /// The actions whose keys could not be registered.
    private(set) var failed: Set<WindowAction> = []
    private let hotKeys = HotKeyCenter()

    init(onPress: @escaping @MainActor (WindowAction) -> Void) {
        settings = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(ShortcutSettings.self, from: $0) } ?? ShortcutSettings()
        hotKeys.onPress = { action in
            MainActor.assumeIsolated { onPress(action) }
        }
    }

    /// The shortcut that works at the moment, nil for one that is off or could
    /// not be registered.
    func workingHotKey(for action: WindowAction) -> HotKey? {
        failed.contains(action) ? nil : settings.activeHotKey(for: action)
    }

    /// - Parameter change: returns the action that stands in the way, as this
    ///   does.
    func update(_ change: (inout ShortcutSettings) -> WindowAction?) -> WindowAction? {
        let old = settings
        let conflict = change(&settings)
        if settings != old {
            if settings.isDefault {
                UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
            } else if let data = try? JSONEncoder().encode(settings) {
                UserDefaults.standard.set(data, forKey: Self.defaultsKey)
            }
            register()
        }
        return conflict
    }

    /// Registers the shortcuts anew: after a change, and to try again those
    /// another app held.
    func register() {
        failed = hotKeys.register(WindowAction.allCases.compactMap { action in
            settings.activeHotKey(for: action).map { (action, $0) }
        })
        if !failed.isEmpty {
            logger.error("shortcuts not registered: \(self.failed.map(\.rawValue).sorted().joined(separator: ", "), privacy: .public)")
        }
    }

    /// Lets go of the keys until `register`, so that a window can be given
    /// them: a registered shortcut never reaches it.
    func suspend() {
        hotKeys.unregisterAll()
    }
}
