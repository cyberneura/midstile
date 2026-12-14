import AppKit
import MidstileCore

/// Asks how long to prevent the screen saver: for an amount of time, or until
/// a date and time.
///
/// It is a non-activating panel, which takes the keyboard without Midstile
/// becoming the active app. A window would need that, and an app without a
/// Dock icon is only let in front right after a click on something of its
/// own: chosen with the Return key on the ⌘+⌘ panel, a window opened behind
/// the app the user was in.
@MainActor
final class TimeLimitWindow: NSObject, NSTextFieldDelegate {
    private let onStart: (Date) -> Void

    private let window = NSPanel(
        contentRect: .zero,
        styleMask: [.titled, .closable, .nonactivatingPanel],
        backing: .buffered,
        defer: true
    )
    private let forButton = NSButton(radioButtonWithTitle: "For", target: nil, action: nil)
    private let untilButton = NSButton(radioButtonWithTitle: "Until", target: nil, action: nil)
    private let amountField = NSTextField(string: "1")
    private let unitButton = NSPopUpButton()
    private let datePicker = NSDatePicker()
    private let startButton = NSButton(title: "Start", target: nil, action: nil)

    init(onStart: @escaping (Date) -> Void) {
        self.onStart = onStart
        super.init()
        setUp()
    }

    func show() {
        if !window.isVisible {
            let now = Date()
            datePicker.minDate = now
            datePicker.maxDate = now.addingTimeInterval(ScreenSaverPrevention.maximumDuration)
            datePicker.dateValue = now.addingTimeInterval(3600)
            validate()
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        if forButton.state == .on { window.makeFirstResponder(amountField) }
    }

    private func setUp() {
        forButton.state = .on
        for button in [forButton, untilButton] {
            button.target = self
            button.action = #selector(chooseMode(_:))
        }

        amountField.alignment = .right
        amountField.delegate = self
        amountField.setAccessibilityLabel("Amount")
        amountField.widthAnchor.constraint(equalToConstant: 60).isActive = true

        unitButton.addItems(withTitles: ScreenSaverPrevention.TimeUnit.allCases.map(\.title))
        unitButton.selectItem(at: ScreenSaverPrevention.TimeUnit.hours.rawValue)
        unitButton.target = self
        unitButton.action = #selector(changeAmount)
        unitButton.setAccessibilityLabel("Unit")

        datePicker.datePickerStyle = .textFieldAndStepper
        datePicker.datePickerElements = [.yearMonthDay, .hourMinute]
        datePicker.target = self
        datePicker.action = #selector(changeDate)
        datePicker.setAccessibilityLabel("End")

        startButton.target = self
        startButton.action = #selector(start)
        startButton.keyEquivalent = "\r"
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancelButton.keyEquivalent = "\u{1B}"

        let grid = NSGridView(views: [
            [forButton, NSStackView(views: [amountField, unitButton])],
            [untilButton, datePicker]
        ])
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 12
        let buttons = NSStackView(views: [NSView(), cancelButton, startButton])
        let content = NSStackView(views: [
            NSTextField(labelWithString: "Keep the screen saver and display sleep off:"),
            grid,
            buttons
        ])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 16
        content.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(content)
        NSLayoutConstraint.activate([
            buttons.widthAnchor.constraint(equalTo: content.widthAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20)
        ])

        window.title = "Prevent Screen Saver"
        window.isReleasedWhenClosed = false
        // A panel hides while its app is not active, and Midstile is not
        // when this one opens.
        window.hidesOnDeactivate = false
        // Above the windows of the frontmost app.
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.contentView = container
        window.setContentSize(container.fittingSize)
    }

    private var end: Date? {
        let now = Date()
        if untilButton.state == .on {
            return ScreenSaverPrevention.end(atMinuteOf: datePicker.dateValue, now: now)
        }
        guard let unit = ScreenSaverPrevention.TimeUnit(rawValue: unitButton.indexOfSelectedItem) else { return nil }
        return ScreenSaverPrevention.end(afterAmount: amountField.stringValue, unit: unit, from: now)
    }

    private func select(_ mode: NSButton) {
        forButton.state = mode === forButton ? .on : .off
        untilButton.state = mode === untilButton ? .on : .off
        validate()
    }

    private func validate() {
        startButton.isEnabled = end != nil
    }

    @objc private func chooseMode(_ sender: NSButton) {
        select(sender)
        window.makeFirstResponder(sender === forButton ? amountField : datePicker)
    }

    @objc private func changeAmount() {
        select(forButton)
    }

    @objc private func changeDate() {
        select(untilButton)
    }

    func controlTextDidChange(_ notification: Notification) {
        select(forButton)
    }

    @objc private func start() {
        // A date picker holds back a typed digit while it waits for a second
        // one. Taking the focus away makes it commit the digit.
        window.makeFirstResponder(nil)
        // The picked time can have passed while the window was open.
        guard let end else {
            validate()
            NSSound.beep()
            return
        }
        window.close()
        onStart(end)
    }

    @objc private func cancel() {
        window.close()
    }
}
