import AppKit
import MidstileCore

/// Lists the displays with their Auto Tile switches. Changes take effect at
/// once.
///
/// A non-activating panel for the same reason as `TimeLimitWindow`.
@MainActor
final class AutoTileWindow: NSObject {
    private let autoTile: AutoTile
    private let window = NSPanel(
        contentRect: .zero,
        styleMask: [.titled, .closable, .nonactivatingPanel],
        backing: .buffered,
        defer: true
    )
    /// The settings keys of the listed displays; a switch's tag is an index.
    private var keys: [String] = []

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
        let content = NSStackView(views: [grid, note, buttons])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 16
        content.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(content)
        NSLayoutConstraint.activate([
            grid.widthAnchor.constraint(greaterThanOrEqualToConstant: 440),
            note.widthAnchor.constraint(equalTo: grid.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: grid.widthAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20)
        ])
        return container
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

    @objc private func turnAllOn() {
        autoTile.update { $0.setAll(true, keys: keys) }
    }

    @objc private func turnAllOff() {
        autoTile.update { $0.setAll(false, keys: keys) }
    }
}
