import AppKit
import MidstileCore

/// Lists the displays with their Auto Tile switches, and the apps it leaves
/// alone. Changes take effect at once.
///
/// A non-activating panel for the same reason as `TimeLimitWindow`.
@MainActor
final class AutoTileWindow: NSObject, NSMenuDelegate {
    private let autoTile: AutoTile
    private let window = NSPanel(
        contentRect: .zero,
        styleMask: [.titled, .closable, .nonactivatingPanel],
        backing: .buffered,
        defer: true
    )
    /// The settings keys of the listed displays; a switch's tag is an index.
    private var keys: [String] = []
    /// The listed apps; a Remove button's tag is an index.
    private var apps: [AutoTileSettings.App] = []
    /// With more apps than this the list scrolls.
    private static let visibleApps = 6

    /// Starts at the top in a scroll view.
    private final class FlippedStackView: NSStackView {
        override var isFlipped: Bool { true }
    }

    init(autoTile: AutoTile) {
        self.autoTile = autoTile
        super.init()
        window.title = "Auto Tile"
        window.isReleasedWhenClosed = false
        // A panel hides while its app is not active, and Midstile is not
        // when this one opens.
        window.hidesOnDeactivate = false
        // Above the windows of the frontmost app.
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    }

    func show() {
        let wasVisible = window.isVisible
        rebuild()
        if !wasVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    func reload() {
        if window.isVisible { rebuild() }
    }

    private func rebuild() {
        let displays = Displays.numbered()
        keys = displays.map { Displays.key(of: $0.screen) }
        let content = makeContent(displays)
        // Keeps the title bar in place when the number of displays changes.
        let top = window.frame.maxY
        window.contentView = content
        window.setContentSize(content.fittingSize)
        if window.isVisible {
            window.setFrameTopLeftPoint(CGPoint(x: window.frame.minX, y: top))
        }
    }

    private func makeContent(_ displays: [Displays.Numbered]) -> NSView {
        let grid = NSGridView(views: zip(displays, keys).enumerated().map { index, row in
            let (display, key) = row
            let setting = autoTile.settings[key]
            let name = "\(display.number) — \(display.screen.localizedName)"
            return [
                NSTextField(labelWithString: name),
                checkbox("Auto Tile", isOn: setting.isOn, action: #selector(toggleOn(_:)), tag: index, display: name),
                checkbox(
                    "Keep the notification area free",
                    isOn: setting.avoidsNotifications,
                    action: #selector(toggleNotifications(_:)),
                    tag: index,
                    display: name
                )
            ]
        })
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 10
        grid.columnSpacing = 20

        let note = NSTextField(wrappingLabelWithString: """
            Windows are tiled again when one opens, closes or moves. Drag a window by its title bar onto another tile \
            to change places. The notification area is a strip along the right edge.
            """)
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        // Without it the note asks for a single line and widens the window.
        note.preferredMaxLayoutWidth = 440

        let done = NSButton(title: "Done", target: window, action: #selector(NSWindow.performClose(_:)))
        done.keyEquivalent = "\r"
        let buttons = NSStackView(views: [
            NSButton(title: "All On", target: self, action: #selector(turnAllOn)),
            NSButton(title: "All Off", target: self, action: #selector(turnAllOff)),
            NSView(),
            done
        ])
        let apps = makeApps()
        let content = NSStackView(views: [grid, note, apps, buttons])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 16
        content.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(content)
        NSLayoutConstraint.activate([
            grid.widthAnchor.constraint(greaterThanOrEqualToConstant: 440),
            note.widthAnchor.constraint(equalTo: grid.widthAnchor),
            apps.widthAnchor.constraint(equalTo: grid.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: grid.widthAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20)
        ])
        return container
    }

    private func makeApps() -> NSView {
        let title = NSTextField(labelWithString: "Apps left alone")
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let help = NSTextField(wrappingLabelWithString: """
            Auto Tile does not move the windows of these apps, on any display, and gives their space to the others.
            """)
        help.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        help.preferredMaxLayoutWidth = 440
        apps = autoTile.settings.appsLeftAlone
        let rows = apps.enumerated().map { index, app in
            let remove = NSButton(title: "Remove", target: self, action: #selector(removeApp(_:)))
            remove.controlSize = .small
            remove.tag = index
            remove.setAccessibilityLabel("Remove \(app.name)")
            let name = NSTextField(labelWithString: app.name)
            name.toolTip = app.id
            return NSStackView(views: [remove, name])
        }
        let add = NSPopUpButton(frame: .zero, pullsDown: true)
        // A pull-down shows its first item as its title.
        add.addItem(withTitle: "Add App…")
        add.menu?.delegate = self
        var views: [NSView] = [title, help]
        if rows.count > Self.visibleApps {
            views.append(scrolling(rows))
        } else {
            views.append(contentsOf: rows)
        }
        views.append(add)
        let section = NSStackView(views: views)
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 8
        return section
    }

    private func scrolling(_ rows: [NSView]) -> NSView {
        let list = FlippedStackView(views: rows)
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 8
        list.translatesAutoresizingMaskIntoConstraints = false
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = list
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: 440),
            scroll.heightAnchor.constraint(equalToConstant: 160),
            list.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            list.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            list.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        return scroll
    }

    /// The running apps, as they are when the list is opened.
    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            while menu.numberOfItems > 1 { menu.removeItem(at: 1) }
            // Several copies of an app share an identifier.
            let running = Dictionary(
                NSWorkspace.shared.runningApplications.compactMap { AutoTile.app($0) }.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            ).values
                .filter { !autoTile.settings.leavesAlone($0.id) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            for app in running {
                let item = NSMenuItem(title: app.name, action: #selector(addApp(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = app
                menu.addItem(item)
            }
        }
    }

    private func checkbox(_ title: String, isOn: Bool, action: Selector, tag: Int, display: String) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: self, action: action)
        button.state = isOn ? .on : .off
        button.tag = tag
        button.setAccessibilityLabel("\(title), display \(display)")
        return button
    }

    @objc private func toggleOn(_ sender: NSButton) {
        autoTile.update { $0[keys[sender.tag]].isOn = sender.state == .on }
    }

    @objc private func toggleNotifications(_ sender: NSButton) {
        autoTile.update { $0[keys[sender.tag]].avoidsNotifications = sender.state == .on }
    }

    @objc private func addApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? AutoTileSettings.App else { return }
        autoTile.update { $0.setLeftAlone(true, app) }
    }

    @objc private func removeApp(_ sender: NSButton) {
        let app = apps[sender.tag]
        autoTile.update { $0.setLeftAlone(false, app) }
    }

    @objc private func turnAllOn() {
        autoTile.update { $0.setAll(true, keys: keys) }
    }

    @objc private func turnAllOff() {
        autoTile.update { $0.setAll(false, keys: keys) }
    }
}
