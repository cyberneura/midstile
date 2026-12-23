import AppKit
import MidstileCore

/// ⌘Q asks before quitting. The menu's Quit item has no key equivalent and
/// quits at once when clicked; see AGENTS.md "Quit".
@MainActor
final class QuitConfirmation {
    private var monitor: Any?
    /// The open question, so that a second ⌘Q answers it and two never stack.
    private var alert: NSAlert?

    /// AppKit calls local monitors from `-[NSApplication sendEvent:]`, before
    /// key equivalents reach any menu, and a nil return drops the event. While
    /// the status item's menu is open, menu tracking takes the keys instead and
    /// the monitor sees nothing: ⌘Q then does nothing at all.
    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard QuitShortcut.matches(
                characters: event.characters,
                keyCode: event.keyCode,
                modifierBits: event.modifierFlags.rawValue
            ) else { return event }
            let isRepeat = event.isARepeat
            MainActor.assumeIsolated {
                self?.handleCommandQ(isRepeat: isRepeat)
            }
            return nil
        }
        if monitor == nil {
            logger.error("could not watch for ⌘Q; only the Quit menu item quits")
        }
    }

    private func handleCommandQ(isRepeat: Bool) {
        // Holding ⌘Q must not answer the question it has just asked.
        guard !isRepeat else { return }
        if let alert {
            finish(alert, with: .alertFirstButtonReturn)
            return
        }
        let window = NSApp.keyWindow
        // A sheet or modal alert that is already up would hide this one behind
        // it, and a second ⌘Q would then quit without the question being seen.
        if window?.attachedSheet != nil || NSApp.modalWindow != nil { return }
        ask(on: window)
    }

    private func ask(on window: NSWindow?) {
        let alert = NSAlert()
        alert.messageText = "Quit Midstile?"
        alert.informativeText = "Press ⌘Q again to quit."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        self.alert = alert
        // The ⌘+⌘ panel is borderless and closes when it loses the keyboard, so
        // only a window with a title bar carries the question as a sheet.
        if let window, window.styleMask.contains(.titled) {
            alert.beginSheetModal(for: window) { [weak self] response in
                self?.answered(response)
            }
        } else {
            NSApp.activate()
            answered(alert.runModal())
        }
    }

    private func finish(_ alert: NSAlert, with response: NSApplication.ModalResponse) {
        if let parent = alert.window.sheetParent {
            parent.endSheet(alert.window, returnCode: response)
        } else {
            NSApp.stopModal(withCode: response)
        }
    }

    private func answered(_ response: NSApplication.ModalResponse) {
        alert = nil
        if response == .alertFirstButtonReturn {
            NSApp.terminate(nil)
        }
    }
}
