import Carbon.HIToolbox
import MidstileCore

/// Global keyboard shortcuts through Carbon's RegisterEventHotKey. It is old,
/// but it is still the only API that takes a shortcut system-wide without the
/// Input Monitoring permission, and it swallows the key so the frontmost app
/// never sees it.
final class HotKeyCenter {
    /// "MDST": tags Midstile's hot keys among any other in the process.
    private static let signature: OSType = 0x4D44_5354

    private var handlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var actions: [UInt32: WindowAction] = [:]
    /// Never used twice: a press from before a change must not be taken for
    /// the shortcut that has its number after it.
    private var nextID: UInt32 = 1

    /// Called on the main thread when one of the registered shortcuts is pressed.
    var onPress: ((WindowAction) -> Void)?

    deinit {
        unregisterAll()
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    /// Registers these shortcuts in place of the ones there were. Returns the
    /// actions whose shortcut could not be registered (typically because
    /// another app already holds it).
    func register(_ shortcuts: [(action: WindowAction, hotKey: HotKey)]) -> Set<WindowAction> {
        unregisterAll()
        guard installHandler() else { return Set(shortcuts.map(\.action)) }
        var failed: Set<WindowAction> = []
        for shortcut in shortcuts {
            if !register(shortcut.hotKey, for: shortcut.action, id: nextID) {
                failed.insert(shortcut.action)
            }
            nextID += 1
        }
        return failed
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs = []
        actions = [:]
    }

    private func installHandler() -> Bool {
        if handlerRef != nil { return true }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            hotKeyEventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
        if status != noErr {
            logger.error("InstallEventHandler failed: \(status, privacy: .public)")
            return false
        }
        return true
    }

    private func register(_ hotKey: HotKey, for action: WindowAction, id: UInt32) -> Bool {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            hotKey.keyCode,
            Self.carbonModifiers(hotKey.modifiers),
            hotKeyID,
            GetApplicationEventTarget(),
            // Without it another app's hold on the keys is never reported.
            OptionBits(kEventHotKeyExclusive),
            &ref
        )
        guard status == noErr, let ref else {
            logger.error("could not register \(hotKey.displayString, privacy: .public) for \(action.rawValue, privacy: .public): \(status, privacy: .public)")
            return false
        }
        hotKeyRefs.append(ref)
        actions[id] = action
        return true
    }

    fileprivate func handle(_ hotKeyID: EventHotKeyID) {
        guard hotKeyID.signature == Self.signature, let action = actions[hotKeyID.id] else { return }
        onPress?(action)
    }

    static func carbonModifiers(_ modifiers: HotKey.Modifiers) -> UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }
}

/// The C callback Carbon calls for every hot key press. It cannot capture
/// anything, so the HotKeyCenter travels in `userData`.
private func hotKeyEventHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard status == noErr else { return status }
    let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
    center.handle(hotKeyID)
    return OSStatus(noErr)
}
