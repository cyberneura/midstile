import AppKit
import Sparkle

/// Check for Updates… in the status item's menu, through Sparkle. Nothing
/// checks on its own: packaging/Info.plist turns the scheduled checks off and
/// hides the choice to turn them on. See AGENTS.md "Updates".
@MainActor
final class Updates {
    private let controller: SPUStandardUpdaterController

    /// Nil for the bare executable of `swift run`, which has no bundle and so
    /// no feed or public key: Sparkle would refuse to start and say so in an
    /// alert at every launch.
    init?(isPackagedApp: Bool) {
        guard isPackagedApp else { return nil }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    /// The controller disables the item while a check or an update is under
    /// way (menu item validation).
    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: "Check for Updates…",
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
            keyEquivalent: ""
        )
        item.target = controller
        return item
    }
}
