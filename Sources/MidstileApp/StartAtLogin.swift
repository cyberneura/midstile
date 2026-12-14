import AppKit
import MidstileCore
import ServiceManagement

/// Midstile as a login item, through `SMAppService.mainApp`. macOS remembers
/// the app by where it is, so this is only offered for the assembled app.
@MainActor
enum StartAtLogin {
    static var status: LoginItem.Status {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .notRegistered: return .notRegistered
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default: return .notFound
        }
    }

    static func toggle() {
        let service = SMAppService.mainApp
        do {
            switch LoginItem.step(for: status) {
            case .register:
                try service.register()
                if status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            case .unregister:
                try service.unregister()
            case .openSettings:
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch {
            let code = error as NSError
            // The description can name paths, so only the code is public.
            logger.error("start at login could not be changed: \(code.domain, privacy: .public) \(code.code, privacy: .public) \(error.localizedDescription, privacy: .private)")
            let alert = NSAlert()
            alert.messageText = "Start at Login could not be changed."
            alert.informativeText = error.localizedDescription
            NSApp.activate()
            alert.runModal()
        }
    }
}
