import AppKit
import MidstileCore

/// Something on the panel that can be highlighted and pressed. The highlight
/// is set from outside (`PanelContentView`), so the pointer and the arrow keys
/// move one and the same.
@MainActor
class PanelControl: NSView {
    var onPress: (() -> Void)?

    /// Opens the control's menu: called instead of `onPress` when the mouse
    /// button is held down, or clicked in the corner with the menu's mark.
    var onMenu: (() -> Void)?
    private static let holdTime: TimeInterval = 0.4
    /// The clickable corner is larger than the mark in it.
    private static let menuCornerSize: CGFloat = 26
    private var beganInMenuCorner = false
    /// From a press that counts until the button is let go or a hold opens
    /// the menu, also while the pointer is dragged off the control.
    private var isTracking = false
    private var holdTimer: Timer?

    var isEnabled = true {
        didSet { alphaValue = isEnabled ? 1 : 0.3 }
    }

    var isHighlighted = false {
        didSet { if oldValue != isHighlighted { needsDisplay = true } }
    }

    /// False for the control the panel opened under, until the pointer moves:
    /// near a display's edge the panel cannot be centred on the pointer, and
    /// a click that follows the chord by accident must press nothing.
    var isArmed = true

    private var isPressed = false {
        didSet { if oldValue != isPressed { needsDisplay = true } }
    }

    init(frame: CGRect, title: String) {
        super.init(frame: frame)
        setAccessibilityLabel(title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    /// What is drawn on top of the background.
    var foreground: NSColor {
        isHighlighted ? .alternateSelectedControlTextColor : .labelColor
    }

    func fillBackground(_ shape: NSBezierPath, resting: NSColor) {
        (isHighlighted ? NSColor.controlAccentColor : resting).setFill()
        shape.fill()
        guard isPressed else { return }
        NSColor.black.withAlphaComponent(0.2).setFill()
        shape.fill()
    }

    override func mouseDown(with event: NSEvent) {
        isTracking = isEnabled && isArmed
        isPressed = isTracking
        beganInMenuCorner = isInMenuCorner(event)
        guard isPressed, onMenu != nil else { return }
        // A timer and not the main queue: a menu opened from a block of the
        // queue would keep the queue's other blocks waiting.
        holdTimer = Timer.scheduledTimer(withTimeInterval: Self.holdTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                // The button can be up already, with its event still to come.
                guard let self, self.isPressed, NSEvent.pressedMouseButtons & 1 != 0 else { return }
                self.isTracking = false
                self.isPressed = false
                self.onMenu?()
            }
        }
    }

    private func isInMenuCorner(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        return onMenu != nil && bounds.contains(point)
            && point.x >= bounds.maxX - Self.menuCornerSize && point.y >= bounds.maxY - Self.menuCornerSize
    }

    private func stopHoldTimer() {
        holdTimer?.invalidate()
        holdTimer = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTracking else { return }
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
        if !isPressed { stopHoldTimer() }
    }

    override func mouseUp(with event: NSEvent) {
        stopHoldTimer()
        isTracking = false
        // A second click on the same spot is meant.
        isArmed = true
        guard isPressed else { return }
        isPressed = false
        if beganInMenuCorner, isInMenuCorner(event) {
            onMenu?()
        } else {
            onPress?()
        }
    }

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }

    override func isAccessibilityEnabled() -> Bool { isEnabled }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onPress?()
        return true
    }
}

/// An action: its picture, its short name under it, and its key in a corner.
@MainActor
final class PanelButton: PanelControl {
    static let size = CGSize(width: 88, height: 76)

    private let item: PanelItem
    /// Drawn as switched on, for an action that toggles a state.
    private let isOn: Bool

    init(origin: CGPoint, item: PanelItem, isOn: Bool, hotKey: HotKey?) {
        self.item = item
        self.isOn = isOn
        super.init(frame: CGRect(origin: origin, size: Self.size), title: item.title)
        toolTip = hotKey.map { "\(item.title) (\($0.displayString))" } ?? item.title
    }

    override func draw(_ dirtyRect: NSRect) {
        let resting = isOn
            ? NSColor.controlAccentColor.withAlphaComponent(0.35)
            : NSColor.labelColor.withAlphaComponent(0.07)
        fillBackground(NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10), resting: resting)

        PanelIcon.draw(item, at: CGPoint(x: (bounds.width - PanelIcon.size.width) / 2, y: 14), color: foreground)

        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: item.label, attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: foreground,
            .paragraphStyle: centered
        ]).draw(in: CGRect(x: 4, y: 50, width: bounds.width - 8, height: 16))

        if onMenu != nil {
            // The usual mark of a button with more behind it.
            let corner = NSBezierPath()
            corner.move(to: CGPoint(x: bounds.width - 8, y: bounds.height - 14))
            corner.line(to: CGPoint(x: bounds.width - 8, y: bounds.height - 8))
            corner.line(to: CGPoint(x: bounds.width - 14, y: bounds.height - 8))
            corner.close()
            foreground.setFill()
            corner.fill()
        }

        guard let key = item.key else { return }
        let right = NSMutableParagraphStyle()
        right.alignment = .right
        NSAttributedString(string: key.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .medium),
            .foregroundColor: foreground,
            .paragraphStyle: right
        ]).draw(in: CGRect(x: bounds.width - 30, y: 4, width: 23, height: 13))
    }
}

/// One display on the map.
@MainActor
final class DisplayButton: PanelControl {
    private let number: Int
    private let name: String

    init(frame: CGRect, display: ActionPanel.Display) {
        number = display.number
        name = display.name
        super.init(frame: frame, title: "Move to Display \(display.number) — \(display.name)")
        toolTip = "Move to Display \(display.number) — \(display.name)"
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        fillBackground(shape, resting: NSColor.labelColor.withAlphaComponent(0.1))
        if !isHighlighted {
            NSColor.labelColor.withAlphaComponent(0.4).setStroke()
            shape.stroke()
        }

        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.lineBreakMode = .byTruncatingTail
        let numberText = NSAttributedString(string: String(number), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: foreground,
            .paragraphStyle: centered
        ])
        let nameText = NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: 9),
            .foregroundColor: foreground,
            .paragraphStyle: centered
        ])
        let numberHeight = numberText.size().height
        let nameHeight = nameText.size().height
        // A small display has room for the number only.
        let showsName = bounds.height >= numberHeight + nameHeight + 4 && bounds.width >= 48
        let height = showsName ? numberHeight + nameHeight : numberHeight
        let top = ((bounds.height - height) / 2).rounded()
        numberText.draw(in: CGRect(x: 0, y: top, width: bounds.width, height: numberHeight))
        if showsName {
            nameText.draw(in: CGRect(x: 4, y: top + numberHeight, width: bounds.width - 8, height: nameHeight))
        }
    }
}

/// The displays drawn to scale, with the target window where it is now.
@MainActor
final class DisplayMapView: NSView {
    let buttons: [DisplayButton]

    init(frame: CGRect, displays: [ActionPanel.Display], windowFrame: CGRect?) {
        let map = DisplayMap(frames: displays.map(\.frame), size: frame.size, gap: 4)
        buttons = zip(displays, map.displays).map { DisplayButton(frame: $1, display: $0) }
        super.init(frame: frame)
        if let rect = windowFrame.flatMap(map.rect(forWindow:)) {
            // Widened when needed, so a small window is still a visible mark.
            let visible = rect.insetBy(dx: min(0, (rect.width - 8) / 2), dy: min(0, (rect.height - 6) / 2))
            // Under the displays, which are translucent: their numbers stay
            // readable on top of it.
            addSubview(WindowMark(frame: visible))
        }
        buttons.forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    private final class WindowMark: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 2, yRadius: 2)
            NSColor.controlAccentColor.withAlphaComponent(0.4).setFill()
            shape.fill()
            shape.lineWidth = 1.5
            NSColor.controlAccentColor.setStroke()
            shape.stroke()
        }
    }
}

/// Everything inside the panel: the header naming the target, and the rows of
/// sections from `PanelLayout`.
@MainActor
final class PanelContentView: NSView {
    private enum Metrics {
        static let margin: CGFloat = 16
        static let headerHeight: CGFloat = 24
        static let headerGap: CGFloat = 12
        static let buttonGap: CGFloat = 6
        static let columnGap: CGFloat = 20
        static let rowGap: CGFloat = 14
        static let captionHeight: CGFloat = 18
        static let mapHeight: CGFloat = 112
    }

    var onChoose: ((ActionPanel.Choice) -> Void)?
    /// A click outside the panel closed a button's menu.
    var onClickOutside: (() -> Void)?

    /// The buttons of each of the panel's rows in reading order, which is
    /// the order the arrow keys walk them in.
    private var rows: [[PanelControl]] = []
    private weak var highlighted: PanelControl?
    private weak var unarmed: PanelControl?
    private var openMenu: NSMenu?
    private var menuChoice: ActionPanel.Choice?

    init(content: ActionPanel.Content) {
        super.init(frame: .zero)
        let columns = [PanelLayout.leftColumnButtons, PanelLayout.rightColumnButtons].map { count in
            CGFloat(count) * PanelButton.size.width + CGFloat(count - 1) * Metrics.buttonGap
        }
        let width = Metrics.margin * 2 + columns.reduce(0, +) + Metrics.columnGap * CGFloat(columns.count - 1)

        addHeader(content, width: width)
        var y = Metrics.margin + Metrics.headerHeight + Metrics.headerGap
        for row in content.rows {
            var x = Metrics.margin
            var rowHeight: CGFloat = 0
            rows.append([])
            for (section, columnWidth) in zip(row, columns) {
                let height = add(section, content: content, in: CGRect(x: x, y: y, width: columnWidth, height: 0))
                rowHeight = max(rowHeight, height)
                x += columnWidth + Metrics.columnGap
            }
            y += rowHeight + Metrics.rowGap
        }
        setFrameSize(CGSize(width: width, height: y - Metrics.rowGap + Metrics.margin))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    // MARK: - Building

    private func addHeader(_ content: ActionPanel.Content, width: CGFloat) {
        let icon = NSImageView(frame: CGRect(x: Metrics.margin, y: Metrics.margin, width: Metrics.headerHeight, height: Metrics.headerHeight))
        icon.image = content.appIcon ?? NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        addSubview(icon)

        let text = NSMutableAttributedString(string: content.appName ?? "Midstile", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ])
        if !content.windowFound {
            text.append(NSAttributedString(string: "  window not found", attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: NSColor.secondaryLabelColor
            ]))
        }
        let title = NSTextField(labelWithAttributedString: text)
        title.lineBreakMode = .byTruncatingTail
        let x = icon.frame.maxX + 8
        let height = title.fittingSize.height
        title.frame = CGRect(
            x: x,
            y: Metrics.margin + ((Metrics.headerHeight - height) / 2).rounded(),
            width: width - Metrics.margin - x,
            height: height
        )
        addSubview(title)
    }

    /// Adds a section to the last row, with its top-left corner at
    /// `area.origin`, and returns its height.
    private func add(_ section: PanelSection, content: ActionPanel.Content, in area: CGRect) -> CGFloat {
        let caption = NSTextField(labelWithString: section.title.uppercased())
        caption.font = .systemFont(ofSize: 10, weight: .semibold)
        caption.textColor = .secondaryLabelColor
        caption.frame = CGRect(x: area.minX + 2, y: area.minY, width: area.width - 2, height: 13)
        addSubview(caption)

        let top = area.minY + Metrics.captionHeight
        switch section.content {
        case .buttons(let items):
            var x = area.minX
            for item in items {
                var hotKey: HotKey?
                if case .action(let action) = item { hotKey = content.shortcuts[action] }
                let button = PanelButton(
                    origin: CGPoint(x: x, y: top),
                    item: item,
                    isOn: (item == .toggleDisplayMirroring && content.isMirroring)
                        || (item == .toggleAutoTile && (content.autoTile?.mode ?? .off) != .off),
                    hotKey: hotKey
                )
                button.isEnabled = content.windowFound || !item.needsWindow
                button.onPress = { [weak self] in self?.onChoose?(.item(item)) }
                if let menu = menu(for: item, content: content) {
                    button.toolTip = "\(button.toolTip ?? item.title) — hold, or click the corner, for options"
                    button.onMenu = { [weak self, weak button] in
                        guard let self, let button else { return }
                        self.open(menu, under: button)
                    }
                }
                addSubview(button)
                rows[rows.count - 1].append(button)
                x += PanelButton.size.width + Metrics.buttonGap
            }
            if let note = section.note {
                let label = NSTextField(wrappingLabelWithString: note)
                label.font = .systemFont(ofSize: 10)
                label.textColor = .secondaryLabelColor
                label.frame = CGRect(x: x + 2, y: top + 8, width: area.maxX - x - 2, height: PanelButton.size.height - 16)
                addSubview(label)
            }
            return Metrics.captionHeight + PanelButton.size.height
        case .displayMap:
            let map = DisplayMapView(
                frame: CGRect(x: area.minX, y: top, width: area.width, height: Metrics.mapHeight),
                displays: content.displays,
                windowFrame: content.windowFrame
            )
            for (button, display) in zip(map.buttons, content.displays) {
                button.isEnabled = content.windowFound
                button.onPress = { [weak self] in self?.onChoose?(.display(display.id)) }
            }
            addSubview(map)
            rows[rows.count - 1].append(contentsOf: map.buttons)
            return Metrics.captionHeight + Metrics.mapHeight
        }
    }

    // MARK: - Button menus

    /// The menu with a button's options, nil for a button without any.
    private func menu(for item: PanelItem, content: ActionPanel.Content) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if item == .toggleAutoTile, let autoTile = content.autoTile {
            menu.addItem(.sectionHeader(title: "Auto Tile — Display \(autoTile.displayNumber)"))
            for mode in AutoTileSettings.Mode.allCases {
                let item = menuItem(title: mode.title, choice: .autoTile(mode))
                item.state = mode == autoTile.mode ? .on : .off
                menu.addItem(item)
            }
            if let (app, isLeftAlone) = content.autoTileApp {
                menu.addItem(.separator())
                let item = menuItem(title: "Leave \(app.name) Alone", choice: .toggleLeftAlone(app))
                item.state = isLeftAlone ? .on : .off
                menu.addItem(item)
            }
        } else if let action = NotificationAvoidingAction(item) {
            menu.addItem(menuItem(title: action.title, choice: .avoidingNotifications(action)))
        } else {
            return nil
        }
        return menu
    }

    private func menuItem(title: String, choice: ActionPanel.Choice) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(chooseFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = choice
        return item
    }

    private func open(_ menu: NSMenu, under button: NSView) {
        openMenu = menu
        menuChoice = nil
        let place = CGPoint(x: 0, y: button.bounds.height + 4)
        let opened = ProcessInfo.processInfo.systemUptime
        menu.popUp(positioning: nil, at: place, in: button)
        // Letting go of the button that opened the menu can close it. Then it
        // is opened again, now to stay.
        if menuChoice == nil, openMenu != nil, wasOnlyLetGo(since: opened), isPointer(over: button) {
            menu.popUp(positioning: nil, at: place, in: button)
        }
        let isStillOpen = openMenu != nil
        openMenu = nil
        if let menuChoice {
            onChoose?(menuChoice)
        } else if isStillOpen, !isPointer(over: self), wasClicked(since: opened) {
            // The menu can take the click, and the panel's monitor for clicks
            // in other apps then does not see it.
            onClickOutside?()
        }
    }

    @objc private func chooseFromMenu(_ sender: NSMenuItem) {
        menuChoice = sender.representedObject as? ActionPanel.Choice
    }

    private func happened(_ type: CGEventType, since time: TimeInterval) -> Bool {
        let elapsed = ProcessInfo.processInfo.systemUptime - time
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type) < elapsed
    }

    private func wasClicked(since time: TimeInterval) -> Bool {
        happened(.leftMouseDown, since: time) || happened(.rightMouseDown, since: time)
    }

    private func wasOnlyLetGo(since time: TimeInterval) -> Bool {
        happened(.leftMouseUp, since: time) && !wasClicked(since: time) && !happened(.keyDown, since: time)
    }

    private func isPointer(over view: NSView) -> Bool {
        guard let window = view.window else { return false }
        return view.bounds.contains(view.convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    /// For the panel closing under the menu.
    func closeMenu() {
        openMenu?.cancelTracking()
        openMenu = nil
    }

    // MARK: - Highlight

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        // .activeAlways: Midstile is not the frontmost app, and is not active
        // when the panel opens.
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        unarmed?.isArmed = true
        unarmed = nil
        highlight(control(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        highlight(nil)
    }

    /// Called once the panel is on screen: whatever it opened under waits
    /// for the pointer to move (see `PanelControl.isArmed`).
    func disarmUnderPointer() {
        guard let window else { return }
        unarmed = control(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
        unarmed?.isArmed = false
    }

    func moveHighlight(_ direction: PanelNavigation.Direction) {
        let enabled = rows.map { $0.filter(\.isEnabled) }
        var current: PanelNavigation.Position?
        for (row, controls) in enabled.enumerated() {
            guard let index = controls.firstIndex(where: { $0 === highlighted }) else { continue }
            current = PanelNavigation.Position(row: row, index: index)
        }
        let frames = enabled.map { $0.map { $0.convert($0.bounds, to: self) } }
        guard let target = PanelNavigation.target(from: current, direction: direction, in: frames) else { return }
        highlight(enabled[target.row][target.index])
    }

    func pressHighlighted() {
        highlighted?.onPress?()
    }

    private func control(at point: CGPoint) -> PanelControl? {
        rows.joined().first { $0.isEnabled && $0.convert($0.bounds, to: self).contains(point) }
    }

    private func highlight(_ control: PanelControl?) {
        guard control !== highlighted else { return }
        highlighted?.isHighlighted = false
        control?.isHighlighted = true
        highlighted = control
    }
}
