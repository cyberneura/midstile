import AppKit

@MainActor
final class DisplayNumbers {
    private var panels: [NSPanel] = []
    private var timer: Timer?
    private var clickTap: CFMachPort?

    func show() {
        hide()
        panels = Displays.numbered().map { display in
            let screenFrame = display.screen.frame
            let size: CGFloat = 144
            let frame = CGRect(x: screenFrame.midX - size / 2, y: screenFrame.midY - size / 2, width: size, height: size)
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.level = .statusBar

            let background = NSView(frame: CGRect(origin: .zero, size: frame.size))
            background.wantsLayer = true
            background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.88).cgColor
            background.layer?.cornerRadius = 24

            let label = NSTextField(labelWithString: String(display.number))
            label.font = .monospacedDigitSystemFont(ofSize: 76, weight: .semibold)
            label.textColor = .white
            label.sizeToFit()
            label.setFrameOrigin(CGPoint(x: (size - label.frame.width) / 2, y: (size - label.frame.height) / 2))
            background.addSubview(label)
            panel.contentView = background
            panel.setFrameOrigin(frame.origin)
            return panel
        }
        guard !panels.isEmpty else { return }
        monitorClicks()
        panels.forEach { $0.orderFrontRegardless() }
        let timer = Timer(timeInterval: 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        if let clickTap { CFMachPortInvalidate(clickTap) }
        clickTap = nil
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    private func monitorClicks() {
        // A mouse-only tap sees clicks in other apps and in tracking menus,
        // without intercepting them or requiring keyboard listening access.
        let events: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                let numbers = Unmanaged<DisplayNumbers>.fromOpaque(context!).takeUnretainedValue()
                MainActor.assumeIsolated {
                    switch type {
                    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                        numbers.hide()
                    case .tapDisabledByTimeout, .tapDisabledByUserInput:
                        if let tap = numbers.clickTap { CGEvent.tapEnable(tap: tap, enable: true) }
                    default:
                        break
                    }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            logger.error("display number click monitor could not be installed")
            return
        }
        clickTap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
}
