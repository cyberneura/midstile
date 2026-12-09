import CoreGraphics
import Foundation
import MidstileCore

/// Reads the chord and filters menu shortcuts on a separate run loop. A
/// filtering tap must return promptly even when a window's AX calls are slow.
@MainActor
final class ChordKeyboard {
    private var tap: CFMachPort?
    private var handler: TapHandler?

    var hasSelection: Bool { handler?.hasSelection ?? false }

    func finishMenu() -> ChordMenuShortcut? {
        handler?.finishMenu()
    }

    func install(
        onChord: @escaping @MainActor @Sendable () -> Void,
        onSelection: @escaping @MainActor @Sendable () -> Void
    ) -> Bool {
        guard tap == nil else { return true }
        let handler = TapHandler(
            openMenu: { DispatchQueue.main.async { onChord() } },
            closeMenu: {
                let main = CFRunLoopGetMain()
                CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) {
                    MainActor.assumeIsolated { onSelection() }
                }
                CFRunLoopWakeUp(main)
            }
        )
        let events: [CGEventType] = [.flagsChanged, .keyDown, .keyUp]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                let handler = Unmanaged<TapHandler>.fromOpaque(context!).takeUnretainedValue()
                return handler.handle(type, event: event) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(handler).toOpaque()
        ) else { return false }
        CGEvent.tapEnable(tap: tap, enable: false)
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        self.tap = tap
        self.handler = handler
        handler.start(tap: tap, source: source)
        return true
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        handler = nil
    }

    private final class TapHandler: @unchecked Sendable {
        private let openMenu: @Sendable () -> Void
        private let closeMenu: @Sendable () -> Void

        // The tap thread owns these after start passes them to it.
        private var tap: CFMachPort?
        private var source: CFRunLoopSource?
        private var detector = ChordDetector()
        private var consumedKeys: Set<Int64> = []

        // The app and tap threads only share these values under the lock.
        private let menuLock = NSLock()
        private var menuIsActive = false
        private var selection: ChordMenuShortcut?

        init(openMenu: @escaping @Sendable () -> Void, closeMenu: @escaping @Sendable () -> Void) {
            self.openMenu = openMenu
            self.closeMenu = closeMenu
        }

        func start(tap: CFMachPort, source: CFRunLoopSource) {
            self.tap = tap
            self.source = source
            let thread = Thread { [self] in run() }
            thread.name = "Midstile keyboard shortcuts"
            thread.start()
        }

        private func run() {
            guard let tap, let source else { return }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
            if CFMachPortIsValid(tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
                CFRunLoopRun()
            }
            self.tap = nil
            self.source = nil
        }

        var hasSelection: Bool {
            menuLock.withLock { selection != nil }
        }

        func finishMenu() -> ChordMenuShortcut? {
            menuLock.withLock {
                defer {
                    selection = nil
                    menuIsActive = false
                }
                return selection
            }
        }

        func handle(_ type: CGEventType, event: CGEvent) -> Bool {
            switch type {
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                consumedKeys.removeAll()
                detector.reset()
                if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            case .flagsChanged:
                guard detector.update(flags: UInt(event.flags.rawValue)) else { return false }
                let shouldOpen = menuLock.withLock {
                    guard !menuIsActive else { return false }
                    menuIsActive = true
                    return true
                }
                if shouldOpen { openMenu() }
            case .keyUp:
                return consumedKeys.remove(event.getIntegerValueField(.keyboardEventKeycode)) != nil
            case .keyDown:
                return handleKeyDown(event)
            default:
                break
            }
            return false
        }

        private func handleKeyDown(_ event: CGEvent) -> Bool {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if isRepeat { return consumedKeys.contains(code) }
            consumedKeys.remove(code)

            guard menuLock.withLock({ menuIsActive }) else { return false }
            // Read the translated character from the event. AppKit's event
            // conversion can wait on the main thread while the menu opens.
            var character: UniChar = 0
            var length = 0
            event.keyboardGetUnicodeString(maxStringLength: 1, actualStringLength: &length, unicodeString: &character)
            guard length == 1, let key = UnicodeScalar(character),
                  let shortcut = ChordMenuShortcut(key: String(key), flags: UInt(event.flags.rawValue))
            else { return false }

            let result = menuLock.withLock { () -> (consume: Bool, close: Bool) in
                guard menuIsActive else { return (false, false) }
                guard selection == nil else { return (true, false) }
                selection = shortcut
                return (true, true)
            }
            guard result.consume else { return false }
            // A second menu key can arrive before the first closes the menu.
            consumedKeys.insert(code)
            if result.close { closeMenu() }
            return true
        }
    }
}
