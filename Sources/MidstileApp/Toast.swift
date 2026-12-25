import AppKit

/// A short message in the middle of a display. It goes away by itself or with
/// a click, and never takes the keyboard.
@MainActor
final class Toast {
    private static let duration: TimeInterval = 2

    private var panel: NSPanel?
    private var timer: Timer?

    func show(_ message: String, on screen: NSScreen) {
        hide()
        let view = ToastView(message: message)
        view.onClick = { [weak self] in self?.hide() }
        let size = view.frame.size
        let panel = NSPanel(
            contentRect: CGRect(
                x: (screen.frame.midX - size.width / 2).rounded(),
                y: (screen.frame.midY - size.height / 2).rounded(),
                width: size.width,
                height: size.height
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .popUpMenu
        // A panel hides while its app is not active, and Midstile is not.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = view
        self.panel = panel
        panel.orderFrontRegardless()
        let timer = Timer(timeInterval: Self.duration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        // Also while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

@MainActor
final class ToastView: NSView {
    var onClick: (() -> Void)?

    init(message: String) {
        // The same colours in light and dark mode.
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 20, weight: .medium)
        label.textColor = .white
        let text = label.fittingSize
        super.init(frame: CGRect(x: 0, y: 0, width: ceil(text.width) + 56, height: ceil(text.height) + 36))
        label.frame = CGRect(x: 28, y: 18, width: ceil(text.width), height: ceil(text.height))
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.18, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
    }

    // The label would take the click.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    // Midstile is not the active app.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
