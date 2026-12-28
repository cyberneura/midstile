import CoreGraphics

/// The strip along a display's right edge where macOS shows its
/// notifications. They stack downwards from the top right corner, so it is
/// kept free over the whole height.
public enum NotificationStrip {
    /// The width of a notification banner (344 pt) with its margin to the
    /// display's edge and a little space before the windows.
    public static let width: CGFloat = 370

    /// The part of a display's visible frame beside the strip. At least half
    /// of a narrow display is left for the windows.
    public static func areaBeside(in visibleFrame: CGRect) -> CGRect {
        var area = visibleFrame
        area.size.width = max(area.width - width, area.width / 2)
        return area
    }
}

/// The actions that can also leave the notification strip free. The menu of
/// the action's button on the panel offers it.
public enum NotificationAvoidingAction: CaseIterable, Sendable {
    case maximize
    case tileWindows

    /// Nil for a button without this option.
    public init?(_ item: PanelItem) {
        switch item {
        case .action(.maximize): self = .maximize
        case .action(.tileWindows): self = .tileWindows
        default: return nil
        }
    }

    public var title: String {
        switch self {
        case .maximize: return "Maximize, Keeping Notification Area Free"
        case .tileWindows: return "Tile, Keeping Notification Area Free"
        }
    }
}
