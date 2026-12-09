import AppKit
import MidstileCore

/// Watches the Command keys and handles shortcuts even inside NSMenu's
/// nested tracking loop, where local NSEvent monitors do not receive them.
@MainActor
final class ChordKeyboard {
    var onChord: (() -> Void)?
    var onShortcut: ((ChordMenuShortcut) -> Bool)?

    private var detector = ChordDetector()
    private var tap: CFMachPort?
    private var consumedKeys: Set<Int64> = []

    func install() -> Bool {
        guard tap == nil else { return true }
        let events: [CGEventType] = [.flagsChanged, .keyDown, .keyUp]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                let keyboard = Unmanaged<ChordKeyboard>.fromOpaque(context!).takeUnretainedValue()
                return MainActor.assumeIsolated {
                    keyboard.handle(type, event: event) ? nil : Unmanaged.passUnretained(event)
                }
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        consumedKeys.removeAll()
        detector.reset()
    }

    private func handle(_ type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            consumedKeys.removeAll()
            detector.reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            if detector.update(flags: UInt(event.flags.rawValue)) { onChord?() }
        case .keyUp:
            return consumedKeys.remove(event.getIntegerValueField(.keyboardEventKeycode)) != nil
        case .keyDown:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if isRepeat { return consumedKeys.contains(code) }
            consumedKeys.remove(code)
            guard let onShortcut, let key = NSEvent(cgEvent: event)?.charactersIgnoringModifiers,
                  let shortcut = ChordMenuShortcut(key: key, flags: UInt(event.flags.rawValue)),
                  onShortcut(shortcut)
            else { return false }
            consumedKeys.insert(code)
            return true
        default:
            break
        }
        return false
    }
}
