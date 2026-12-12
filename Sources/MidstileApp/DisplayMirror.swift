import AppKit
import MidstileCore

/// Makes every display a copy of the main one and back, so that a screen
/// sharing client sees a single display. Displays are never disabled: a
/// disabled DisplayLink display cannot be enabled again without a restart.
enum DisplayMirror {
    /// NSScreen leaves out displays that mirror another one, so the online
    /// list is the only one that still has them.
    static func displays() -> [DisplayMirroring.Display] {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        let error = CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count)
        guard error == .success else {
            logger.error("online displays could not be read: \(error.rawValue)")
            return []
        }
        return ids.prefix(Int(count)).map { id in
            let source = CGDisplayMirrorsDisplay(id)
            return DisplayMirroring.Display(id: id, mirrorSource: source == kCGNullDirectDisplay ? nil : source)
        }
    }

    static func toggle() {
        let main = CGMainDisplayID()
        switch DisplayMirroring.toggle(displays(), main: main) {
        case .mirror(let ids):
            setMirrorSource(main, of: ids)
        case .unmirror(let ids):
            // macOS puts each display back to the position and resolution it
            // had before. CGRestorePermanentDisplayConfiguration does not:
            // it leaves session-only settings in place.
            setMirrorSource(kCGNullDirectDisplay, of: ids)
        case nil:
            NSSound.beep()
        }
    }

    private static func setMirrorSource(_ source: CGDirectDisplayID, of ids: [CGDirectDisplayID]) {
        var config: CGDisplayConfigRef?
        var error = CGBeginDisplayConfiguration(&config)
        if error == .success, let config {
            for id in ids where error == .success {
                error = CGConfigureDisplayMirrorOfDisplay(config, id, source)
            }
            if error == .success {
                // macOS undoes an app-only configuration when Midstile quits
                // or crashes, so the displays cannot get stuck.
                error = CGCompleteDisplayConfiguration(config, .forAppOnly)
            } else {
                CGCancelDisplayConfiguration(config)
            }
        }
        if error != .success {
            logger.error("display mirroring could not be changed: \(error.rawValue)")
            NSSound.beep()
        }
    }
}
