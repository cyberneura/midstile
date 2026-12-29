import Foundation

/// One button of the panel the left + right Command chord opens.
public enum PanelItem: Hashable, Sendable {
    case action(WindowAction)
    case showDisplayNumbers
    case toggleDisplayMirroring
    /// For the display under the pointer.
    case toggleAutoTile
    case preventScreenSaver
    case preventScreenSaverForLimitedTime
    case allowScreenSaver
    case hideNotifications
    case showNotifications

    /// The text under the icon. It has one line of a button's width, so it
    /// is shorter than `title`.
    public var label: String {
        switch self {
        case .action(.leftHalf): return "Left Half"
        case .action(.rightHalf): return "Right Half"
        case .action(.maximize): return "Maximize"
        case .action(.toggleFullScreen): return "Full Screen"
        case .action(.splitViewLeft): return "Split Left"
        case .action(.splitViewRight): return "Split Right"
        case .action(.previousDisplay): return "Previous"
        case .action(.nextDisplay): return "Next"
        case .action(.rescueOffscreenWindows): return "Rescue"
        case .action(.tileWindows): return "Tile"
        case .action(.gentleArrange): return "Arrange"
        case .action(.restorePreviousPosition): return "Restore"
        case .showDisplayNumbers: return "Numbers"
        case .toggleDisplayMirroring: return "Mirror"
        case .toggleAutoTile: return "Auto Tile"
        case .preventScreenSaver: return "Prevent"
        case .preventScreenSaverForLimitedTime: return "For a Time…"
        case .allowScreenSaver: return "Allow"
        case .hideNotifications: return "Hide"
        case .showNotifications: return "Show"
        }
    }

    /// The full name, as the menu bar menu spells it.
    public var title: String {
        switch self {
        case .action(let action): return action.title
        case .showDisplayNumbers: return "Show Display Numbers"
        case .toggleDisplayMirroring: return "Mirror All Displays to Main"
        case .toggleAutoTile: return "Auto Tile This Display"
        case .preventScreenSaver: return "Prevent Screen Saver"
        case .preventScreenSaverForLimitedTime: return "Prevent Screen Saver for a Limited Time…"
        case .allowScreenSaver: return "Allow Screen Saver"
        case .hideNotifications: return "Hide Notifications"
        case .showNotifications: return "Show Notifications"
        }
    }

    /// The key that chooses the item while the panel is open.
    public var key: String? {
        switch self {
        case .action(let action): return action.chordMenuKey
        case .showDisplayNumbers: return ChordMenuShortcut.showDisplayNumbersKey
        case .toggleDisplayMirroring: return ChordMenuShortcut.toggleDisplayMirroringKey
        case .hideNotifications, .showNotifications: return ChordMenuShortcut.toggleNotificationsKey
        case .toggleAutoTile, .preventScreenSaver, .preventScreenSaverForLimitedTime, .allowScreenSaver: return nil
        }
    }

    /// Whether the item acts on the target window or its display, and so has
    /// nothing to do when that window could not be identified.
    public var needsWindow: Bool {
        switch self {
        case .action(.rescueOffscreenWindows), .action(.restorePreviousPosition): return false
        case .action: return true
        case .showDisplayNumbers, .toggleDisplayMirroring, .toggleAutoTile,
             .preventScreenSaver, .preventScreenSaverForLimitedTime, .allowScreenSaver,
             .hideNotifications, .showNotifications:
            return false
        }
    }
}

/// Buttons of one kind, under a common heading.
public struct PanelSection: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case buttons([PanelItem])
        /// The displays drawn to scale; choosing one moves the window there.
        case displayMap
    }

    public var title: String
    public var content: Content
    /// A line of state shown beside the buttons.
    public var note: String?

    public init(title: String, content: Content, note: String? = nil) {
        self.title = title
        self.content = content
        self.note = note
    }
}

public enum PanelLayout {
    /// How many buttons fit side by side in the left and in the right column.
    public static let leftColumnButtons = 4
    public static let rightColumnButtons = 2

    /// The panel's rows from top to bottom, each with its left and its right
    /// section. Previous and Next Display have no button: the display map does
    /// their job, and their keys still work.
    ///
    /// - Parameter canMirror: false with a single display.
    public static func rows(
        screenSaver session: ScreenSaverPrevention.Session?,
        canMirror: Bool,
        notificationsHidden: Bool,
        now: Date,
        timeZone: TimeZone = .current
    ) -> [[PanelSection]] {
        var displayItems: [PanelItem] = [.showDisplayNumbers]
        if canMirror { displayItems.append(.toggleDisplayMirroring) }
        return [
            [
                PanelSection(title: "Window", content: .buttons([
                    .action(.leftHalf), .action(.rightHalf), .action(.maximize), .action(.toggleFullScreen)
                ])),
                PanelSection(title: "Split View", content: .buttons([
                    .action(.splitViewLeft), .action(.splitViewRight)
                ]))
            ],
            [
                PanelSection(title: "All Windows", content: .buttons([
                    .action(.tileWindows), .toggleAutoTile, .action(.gentleArrange), .action(.rescueOffscreenWindows)
                ])),
                screenSaverSection(session, now: now, timeZone: timeZone)
            ],
            [
                PanelSection(title: "Move to Display", content: .displayMap),
                PanelSection(title: "Displays", content: .buttons(displayItems))
            ],
            [
                notificationSection(isHidden: notificationsHidden),
                PanelSection(title: "Undo", content: .buttons([.action(.restorePreviousPosition)]))
            ]
        ]
    }

    private static func notificationSection(isHidden: Bool) -> PanelSection {
        guard isHidden else {
            return PanelSection(title: "Notifications", content: .buttons([.hideNotifications]))
        }
        return PanelSection(
            title: "Notifications Hidden",
            content: .buttons([.showNotifications]),
            note: "Until you show them or a new one arrives"
        )
    }

    private static func screenSaverSection(
        _ session: ScreenSaverPrevention.Session?,
        now: Date,
        timeZone: TimeZone
    ) -> PanelSection {
        switch session {
        case nil:
            return PanelSection(title: "Screen Saver", content: .buttons([
                .preventScreenSaver, .preventScreenSaverForLimitedTime
            ]))
        case .indefinite:
            return PanelSection(title: "Screen Saver Prevented", content: .buttons([.allowScreenSaver]))
        case .until(let end):
            return PanelSection(
                title: "Screen Saver Prevented",
                content: .buttons([.allowScreenSaver]),
                note: ScreenSaverPrevention.untilText(end, now: now, timeZone: timeZone)
            )
        }
    }
}
