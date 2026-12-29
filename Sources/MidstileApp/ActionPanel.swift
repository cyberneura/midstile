import AppKit
import Carbon.HIToolbox
import MidstileCore

/// The panel the left + right Command chord opens: every action as a button
/// with a picture, in sections, and a map of the displays.
///
/// It is a non-activating panel that still becomes the key window. The app
/// the user was working in stays the active one, so nothing has to be given
/// back afterwards, and the panel gets Escape, the arrow keys and Return.
@MainActor
final class ActionPanel {
    enum Choice {
        case item(PanelItem)
        case avoidingNotifications(NotificationAvoidingAction)
        case display(CGDirectDisplayID)
        /// For the display under the pointer.
        case autoTile(AutoTileSettings.Mode)
        /// Leaves the app's windows alone in Auto Tile, or no longer does.
        case toggleLeftAlone(AutoTileSettings.App)
    }

    struct Display {
        let number: Int
        let name: String
        let id: CGDirectDisplayID
        /// In AX coordinates.
        let frame: CGRect
    }

    struct Content {
        /// The app whose window the actions apply to.
        var appName: String?
        var appIcon: NSImage?
        /// False when a window was meant but could not be identified: the
        /// buttons that need one are switched off.
        var windowFound: Bool
        var rows: [[PanelSection]]
        /// The global shortcuts that work, for the tool tips.
        var shortcuts: [WindowAction: HotKey]
        var isMirroring: Bool
        /// Auto Tile on the display under the pointer.
        var autoTile: (displayNumber: Int, mode: AutoTileSettings.Mode)?
        /// The app named in the header, if Auto Tile can leave it alone.
        var autoTileApp: (app: AutoTileSettings.App, isLeftAlone: Bool)?
        var displays: [Display]
        /// The target window in AX coordinates, drawn on the display map.
        var windowFrame: CGRect?
    }

    private var panel: KeyPanel?
    private var contentView: PanelContentView?
    private var resignObserver: NSObjectProtocol?
    private var clickMonitor: Any?
    private var onChoose: ((Choice) -> Void)?
    private var onDismiss: (() -> Void)?

    /// Opens the panel around a pointer location in AX coordinates (the
    /// current mouse location when nil).
    ///
    /// - Parameters:
    ///   - onChoose: a button was pressed. The panel stays open until `close`.
    ///   - onDismiss: the user turned away: Escape, or a click elsewhere.
    func show(
        _ content: Content,
        centeredOn pointer: CGPoint?,
        onChoose: @escaping (Choice) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        close()
        let view = PanelContentView(content: content)
        view.onChoose = { [weak self] choice in self?.onChoose?(choice) }
        view.onClickOutside = { [weak self] in self?.onDismiss?() }
        let panel = KeyPanel(
            contentRect: CGRect(origin: .zero, size: view.frame.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        // A panel hides while its app is not active, and Midstile is not
        // when this one opens.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.setAccessibilityLabel("Midstile")

        let background = NSVisualEffectView(frame: view.frame)
        background.material = .popover
        background.blendingMode = .behindWindow
        // The default follows the app's state; Midstile is not the frontmost
        // app while the panel is open.
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.masksToBounds = true
        background.addSubview(view)
        panel.contentView = background
        panel.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        place(panel, centeredOn: pointer)

        self.panel = panel
        self.contentView = view
        self.onChoose = onChoose
        self.onDismiss = onDismiss
        // Both before the panel is ordered in, so that no way out is missed.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onDismiss?() }
        }
        // While the panel is open the keyboard monitor takes letter keys from
        // every app, so it must not outlive the user's attention: a click in
        // another app closes it also when the panel does not resign key over
        // it, or never became key.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.onDismiss?() }
        }
        panel.makeKeyAndOrderFront(nil)
        // The observer can have closed it already.
        guard self.panel === panel else { return }
        view.disarmUnderPointer()
    }

    func close() {
        guard let panel else { return }
        // Forgotten first: taking the panel off screen makes it resign key.
        self.panel = nil
        contentView?.closeMenu()
        contentView = nil
        onChoose = nil
        onDismiss = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        panel.orderOut(nil)
    }

    private func place(_ panel: NSPanel, centeredOn pointer: CGPoint?) {
        guard let primary = NSScreen.screens.first else { return }
        let primaryHeight = primary.frame.maxY
        let point = pointer ?? CoordinateConverter.axRect(
            fromCocoa: CGRect(origin: NSEvent.mouseLocation, size: .zero),
            primaryScreenHeight: primaryHeight
        ).origin
        guard let frame = ScreenLayout.panelFrame(ofSize: panel.frame.size, centeredOn: point, in: Displays.current())
        else { return }
        panel.setFrameOrigin(CoordinateConverter.cocoaRect(fromAX: frame, primaryScreenHeight: primaryHeight).origin)
    }

    /// The letter and digit keys never get here: the keyboard monitor takes
    /// them, also before the panel is on screen (`ChordKeyboard`).
    private func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Escape:
            onDismiss?()
        case kVK_LeftArrow:
            contentView?.moveHighlight(.left)
        case kVK_RightArrow:
            contentView?.moveHighlight(.right)
        case kVK_UpArrow:
            contentView?.moveHighlight(.up)
        case kVK_DownArrow:
            contentView?.moveHighlight(.down)
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            contentView?.pressHighlighted()
        default:
            return false
        }
        return true
    }

    private final class KeyPanel: NSPanel {
        var onKey: ((NSEvent) -> Bool)?

        // A borderless window refuses the keyboard unless it says otherwise.
        override var canBecomeKey: Bool { true }

        // Not passed on: an unhandled key would beep.
        override func keyDown(with event: NSEvent) {
            _ = onKey?(event)
        }

        // A key pressed with Command still down from the chord comes here and
        // not to keyDown.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            onKey?(event) ?? false
        }
    }
}
