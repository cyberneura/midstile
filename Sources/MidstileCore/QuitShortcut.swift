/// Recognises ⌘Q in a key-down event, the way the menu would.
public enum QuitShortcut {
    /// kVK_ANSI_Q: the Q position, which is Q in the QWERTY layer that
    /// non-Latin layouts switch to while ⌘ is held.
    public static let qKeyCode: UInt16 = 12

    /// - Parameters:
    ///   - characters: `NSEvent.characters`, the text ⌘ produces. Not
    ///     `charactersIgnoringModifiers`: "Dvorak - QWERTY ⌘" gives `'` there
    ///     on the key that is Q with ⌘ held.
    ///   - modifierBits: `NSEvent.modifierFlags.rawValue`.
    public static func matches(characters: String?, keyCode: UInt16, modifierBits: UInt) -> Bool {
        let held = modifierBits & (ModifierBits.command | ModifierBits.shift | ModifierBits.option | ModifierBits.control)
        // Shift-⌘Q is the system's Log Out and Option-⌘Q is AppKit's Quit and
        // Keep Windows.
        guard held == ModifierBits.command else { return false }
        if let characters, !characters.isEmpty, characters.unicodeScalars.allSatisfy(\.isASCII) {
            return characters.lowercased() == "q"
        }
        return keyCode == qKeyCode
    }
}
