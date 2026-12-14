/// Bits of `NSEvent.modifierFlags.rawValue` (the CGEventFlags / NX event flag
/// layout). The low bits are device dependent and tell the left key from the
/// right one, which the public NSEvent.ModifierFlags does not.
public enum ModifierBits {
    /// NX_DEVICELCMDKEYMASK
    public static let leftCommand: UInt = 0x0000_0008
    /// NX_DEVICERCMDKEYMASK
    public static let rightCommand: UInt = 0x0000_0010
    /// NSEvent.ModifierFlags.capsLock
    public static let capsLock: UInt = 1 << 16
    /// NSEvent.ModifierFlags.shift
    public static let shift: UInt = 1 << 17
    /// NSEvent.ModifierFlags.control
    public static let control: UInt = 1 << 18
    /// NSEvent.ModifierFlags.option
    public static let option: UInt = 1 << 19
    /// NSEvent.ModifierFlags.command
    public static let command: UInt = 1 << 20
    /// NSEvent.ModifierFlags.function
    public static let function: UInt = 1 << 23

    /// Modifiers that cancel the chord when held with it. Caps Lock is a
    /// toggle rather than a held key, so it is ignored.
    public static let cancelling: UInt = shift | control | option | function
}

/// Detects the left-and-right Command chord from a stream of modifier flags
/// (one value per `.flagsChanged` event).
///
/// - Pressing both Command keys with no other modifier triggers once.
/// - Holding them does not trigger again; releasing either one re-arms it, so
///   pressing that key again while still holding the other triggers again.
/// - Any other modifier (Shift, Control, Option, Fn) held together with a
///   Command key cancels: nothing triggers until both Command keys have been
///   released. This keeps shortcuts like ⇧⌘ typed with both hands from opening
///   the panel.
public struct ChordDetector: Sendable {
    private var fired = false
    private var cancelled = false

    public init() {}

    /// Feed the flags of one `.flagsChanged` event. Returns true exactly when
    /// the chord should trigger.
    public mutating func update(flags: UInt) -> Bool {
        let left = flags & ModifierBits.leftCommand != 0
        let right = flags & ModifierBits.rightCommand != 0
        let others = flags & ModifierBits.cancelling != 0

        if !left && !right {
            cancelled = false
        }
        if !(left && right) {
            fired = false
        }
        if others && (left || right) {
            cancelled = true
        }
        guard left, right, !others, !cancelled, !fired else { return false }
        fired = true
        return true
    }

    /// Forget everything, as if all keys were up.
    public mutating func reset() {
        fired = false
        cancelled = false
    }
}
