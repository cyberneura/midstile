extension HotKey {
    /// Keys that do not type a character: what is printed for them and what
    /// an NSMenuItem takes as their key equivalent (AppKit's function key
    /// characters, spelled out so Core needs no AppKit).
    private static let namedKeys: [UInt32: (label: String, menuKeyEquivalent: String)] = {
        var keys: [UInt32: (label: String, menuKeyEquivalent: String)] = [
            KeyCode.returnKey: ("↩", "\r"),
            76: ("⌤", "\u{3}"),
            48: ("⇥", "\t"),
            49: ("Space", " "),
            KeyCode.delete: ("⌫", "\u{8}"),
            117: ("⌦", "\u{F728}"),
            53: ("⎋", "\u{1B}"),
            KeyCode.leftArrow: ("←", "\u{F702}"),
            KeyCode.rightArrow: ("→", "\u{F703}"),
            125: ("↓", "\u{F701}"),
            126: ("↑", "\u{F700}"),
            115: ("↖", "\u{F729}"),
            119: ("↘", "\u{F72B}"),
            116: ("⇞", "\u{F72C}"),
            121: ("⇟", "\u{F72D}")
        ]
        // Told apart from the same characters in the other rows, which are
        // keys of their own.
        let keypad: [UInt32: String] = [
            65: ".", 67: "*", 69: "+", 75: "/", 78: "-", 81: "=",
            82: "0", 83: "1", 84: "2", 85: "3", 86: "4", 87: "5", 88: "6", 89: "7", 91: "8", 92: "9"
        ]
        for (code, character) in keypad {
            keys[code] = ("Keypad \(character)", character)
        }
        // F1 to F20. Their key codes follow no order; their characters do.
        let functionKeys: [UInt32] = [
            122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90
        ]
        for (offset, code) in functionKeys.enumerated() {
            guard let character = UnicodeScalar(0xF704 + offset) else { continue }
            keys[code] = ("F\(offset + 1)", String(character))
        }
        return keys
    }()

    /// The shortcut for a key press, nil when it cannot be one: without
    /// Control, Option or Command it would take a key everyone types with
    /// (Shift alone only makes capitals), and a key that prints nothing could
    /// not be shown.
    ///
    /// - Parameter character: what the key types without any modifier in the
    ///   current keyboard layout.
    public init?(keyCode: UInt32, modifiers: Modifiers, character: String?) {
        guard !modifiers.isDisjoint(with: [.control, .option, .command]) else { return nil }
        if let named = Self.namedKeys[keyCode] {
            self.init(keyCode: keyCode, modifiers: modifiers, keyLabel: named.label, menuKeyEquivalent: named.menuKeyEquivalent)
            return
        }
        guard let character, let scalar = character.unicodeScalars.first,
              scalar.value > 0x20, scalar.value != 0x7F, !(0xF700...0xF8FF).contains(scalar.value)
        else { return nil }
        self.init(
            keyCode: keyCode,
            modifiers: modifiers,
            keyLabel: character.uppercased(),
            menuKeyEquivalent: character.lowercased()
        )
    }

    /// Whether both are the same keys to press, whatever is printed for them.
    public func isSameKeys(as other: HotKey) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }
}
