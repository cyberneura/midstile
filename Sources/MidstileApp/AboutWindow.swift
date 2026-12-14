import AppKit
import MidstileCore

/// The window behind the menu's About item. The standard About panel has one
/// version line, "Version X (Y)", and no place for the build time below it.
@MainActor
enum AboutWindow {
    private static var window: NSWindow?

    static func show() {
        let info = Bundle.main
        // Made again unless it is on screen: the build time is shown in the
        // time zone the Mac is in now.
        let open = self.window.flatMap { $0.isVisible ? $0 : nil }
        let window = open ?? makeWindow(
            version: info.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            builtAt: AboutText.builtAt(infoValue: info.object(forInfoDictionaryKey: "MidstileBuiltAt"))
        )
        self.window = window
        // An LSUIElement app has to activate itself or the window opens behind
        // whatever the user was working in.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    static func makeWindow(version: String?, builtAt: Int?) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "About Midstile"
        window.isReleasedWhenClosed = false

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let name = NSTextField(labelWithString: "Midstile")
        name.font = .systemFont(ofSize: 20, weight: .semibold)

        var lines = [AboutText.versionLine(version)]
        if let time = builtAt.flatMap(AboutText.localTime(unixSeconds:)) {
            lines.append(AboutText.buildLine(time))
        }
        let details = NSTextField(wrappingLabelWithString: lines.joined(separator: "\n"))
        details.alignment = .center
        details.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        details.textColor = .secondaryLabelColor
        details.isSelectable = true

        let stack = NSStackView(views: [icon, name, details])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.setCustomSpacing(12, after: icon)
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 32, bottom: 28, right: 32)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            content.widthAnchor.constraint(equalToConstant: 300)
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
        return window
    }
}
