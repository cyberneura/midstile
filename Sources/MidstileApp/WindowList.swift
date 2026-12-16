import AppKit
import MidstileCore

enum WindowList {
    /// The window server's on-screen windows, frontmost first. The keys read
    /// here need no Screen Recording permission. nil when the list cannot be
    /// read.
    static func onScreen() -> [WindowListEntry]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        return list.compactMap(entry(from:))
    }

    static func entry(from info: [String: Any]) -> WindowListEntry? {
        guard let number = (info[kCGWindowNumber as String] as? NSNumber)?.intValue,
              let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
              let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)
        else { return nil }
        let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
        return WindowListEntry(number: number, pid: pid, layer: layer, bounds: bounds, alpha: alpha)
    }
}
