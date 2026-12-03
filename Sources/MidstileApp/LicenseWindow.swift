import AppKit
import MidstileCore

/// The window behind the menu's Third-Party Licenses item: Midstile's own
/// license followed by the notices for what it bundles, read-only and
/// selectable. The text is compiled in (MidstileCore's `Licenses`), so the
/// window shows what this build shipped with.
@MainActor
enum LicenseWindow {
    // Kept so that a second press brings the open window forward instead of
    // stacking another one.
    private static var window: NSWindow?

    static func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        // An LSUIElement app has to activate itself or the window opens behind
        // whatever the user was working in.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private static func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Third-Party Licenses"
        window.isReleasedWhenClosed = false

        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            textView.textContainerInset = NSSize(width: 12, height: 12)
            textView.string = Licenses.license + "\n" + Licenses.thirdPartyNotices
        }
        window.contentView = scrollView
        window.center()
        return window
    }
}
