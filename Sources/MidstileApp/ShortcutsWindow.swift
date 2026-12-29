import AppKit
import MidstileCore

/// Lists the actions with their global shortcuts. A click on a shortcut waits
/// for the new keys. Changes take effect at once.
///
/// A non-activating panel for the same reason as `TimeLimitWindow`.
@MainActor
final class ShortcutsWindow: NSObject, NSWindowDelegate {
    private struct Row {
        let isOn: NSButton
        let keys: NSButton
        let note: NSTextField
    }

    private let shortcuts: Shortcuts
    private let window = NSPanel(
        contentRect: .zero,
        styleMask: [.titled, .closable, .nonactivatingPanel],
        backing: .buffered,
        defer: true
    )
    /// By the index of the action, which is also the tag of its controls.
    private var rows: [Row] = []
    private let actions = WindowAction.allCases
    private let restoreButton = NSButton(title: "Restore Defaults", target: nil, action: nil)

    /// The action whose new keys are waited for.
    private var recording: WindowAction?
    private var monitor: Any?
    /// Why the last change was not made, until the next one.
    private var refusal: (action: WindowAction, text: String)?

    init(shortcuts: Shortcuts) {
        self.shortcuts = shortcuts
        super.init()
        window.title = "Keyboard Shortcuts"
        window.isReleasedWhenClosed = false
        // A panel hides while its app is not active, and Midstile is not
        // when this one opens.
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        let content = makeContent()
        window.contentView = content
        window.setContentSize(content.fittingSize)
    }

    func show() {
        if !window.isVisible {
            refusal = nil
            window.center()
            // Another app may have let go of its keys in the meantime.
            if !shortcuts.failed.isEmpty { shortcuts.register() }
        }
        reload()
        window.makeKeyAndOrderFront(nil)
    }

    func reload() {
        for (action, row) in zip(actions, rows) {
            let isOn = shortcuts.settings.isOn(action)
            let isRecording = recording == action
            row.isOn.state = isOn ? .on : .off
            row.keys.title = isRecording ? "Type Shortcut" : shortcuts.settings.hotKey(for: action).displayString
            row.keys.setAccessibilityLabel("\(action.title) shortcut, \(row.keys.title)")
            row.keys.contentTintColor = isRecording ? .controlAccentColor : (isOn ? nil : .tertiaryLabelColor)
            let warning = warning(for: action)
            row.note.stringValue = warning ?? (isRecording ? "Escape cancels" : "")
            row.note.textColor = warning == nil ? .secondaryLabelColor : .systemRed
        }
        restoreButton.isEnabled = !shortcuts.settings.isDefault
    }

    private func warning(for action: WindowAction) -> String? {
        if let refusal, refusal.action == action { return refusal.text }
        guard recording != action, shortcuts.failed.contains(action) else { return nil }
        return "Could not be registered (used by another app?)"
    }

    // MARK: - Content

    private func makeContent() -> NSView {
        rows = actions.enumerated().map { index, action in
            let isOn = NSButton(checkboxWithTitle: action.title, target: self, action: #selector(toggle(_:)))
            isOn.tag = index
            let keys = NSButton(title: "", target: self, action: #selector(record(_:)))
            keys.tag = index
            keys.widthAnchor.constraint(equalToConstant: 130).isActive = true
            let note = NSTextField(labelWithString: "")
            note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            note.lineBreakMode = .byTruncatingTail
            note.widthAnchor.constraint(equalToConstant: 250).isActive = true
            return Row(isOn: isOn, keys: keys, note: note)
        }
        let grid = NSGridView(views: rows.map { [$0.isOn, $0.keys, $0.note] })
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 6
        grid.columnSpacing = 16

        let help = NSTextField(wrappingLabelWithString: """
            Click a shortcut and type the new keys, with Control, Option or Command. The key that opens the panel \
            (both Command keys) and the panel's own keys are not changed here.
            """)
        help.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        help.preferredMaxLayoutWidth = 560

        restoreButton.target = self
        restoreButton.action = #selector(restoreDefaults)
        let done = NSButton(title: "Done", target: window, action: #selector(NSWindow.performClose(_:)))
        done.keyEquivalent = "\r"
        let buttons = NSStackView(views: [restoreButton, NSView(), done])

        let content = NSStackView(views: [grid, help, buttons])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 16
        content.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(content)
        NSLayoutConstraint.activate([
            help.widthAnchor.constraint(equalTo: grid.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: grid.widthAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20)
        ])
        return container
    }

    // MARK: - Changing

    @objc private func toggle(_ sender: NSButton) {
        stopRecording()
        let action = actions[sender.tag]
        change(action) { $0.setOn(sender.state == .on, for: action) }
    }

    @objc private func restoreDefaults() {
        stopRecording()
        refusal = nil
        _ = shortcuts.update {
            $0.restoreDefaults()
            return nil
        }
        reload()
    }

    /// Returns whether the change was made.
    @discardableResult
    private func change(_ action: WindowAction, _ change: (inout ShortcutSettings) -> WindowAction?) -> Bool {
        let conflict = shortcuts.update(change)
        refusal = conflict.map { (action, "Already used for \($0.title)") }
        if conflict != nil { NSSound.beep() }
        reload()
        return conflict == nil
    }

    @objc private func record(_ sender: NSButton) {
        let action = actions[sender.tag]
        let isSame = recording == action
        stopRecording()
        refusal = nil
        if !isSame {
            recording = action
            shortcuts.suspend()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let isUsedUp = MainActor.assumeIsolated {
                    guard let self, self.window.isKeyWindow else { return false }
                    return self.typed(event)
                }
                return isUsedUp ? nil : event
            }
            if monitor == nil {
                logger.error("could not watch for the new shortcut")
                NSSound.beep()
                stopRecording()
            }
        }
        reload()
    }

    /// Returns whether the key press was used up.
    private func typed(_ event: NSEvent) -> Bool {
        guard let action = recording else { return false }
        // ⌘Q stays with QuitConfirmation.
        guard !QuitShortcut.matches(
            characters: event.characters,
            keyCode: event.keyCode,
            modifierBits: event.modifierFlags.rawValue
        ) else { return false }
        guard !event.isARepeat else { return true }
        let modifiers = Self.modifiers(event.modifierFlags)
        if event.keyCode == 53, modifiers.isEmpty {
            stopRecording()
            reload()
            return true
        }
        guard let hotKey = HotKey(
            keyCode: UInt32(event.keyCode),
            modifiers: modifiers,
            character: event.characters(byApplyingModifiers: [])
        ) else {
            refusal = (action, "Use Control, Option or Command with a key")
            NSSound.beep()
            reload()
            return true
        }
        // Keeps waiting for other keys when these are taken.
        if change(action, { $0.assign(hotKey, to: action) }) { stopRecording() }
        reload()
        return true
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard recording != nil else { return }
        recording = nil
        shortcuts.register()
    }

    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> HotKey.Modifiers {
        var modifiers: HotKey.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }

    // MARK: - NSWindowDelegate

    /// The shortcuts must work again as soon as the user is elsewhere.
    func windowDidResignKey(_ notification: Notification) {
        stopRecording()
        reload()
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
        refusal = nil
    }
}
