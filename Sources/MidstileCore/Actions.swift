/// A global keyboard shortcut, described independently of Carbon so the
/// defaults can be checked in tests. The app maps it to RegisterEventHotKey.
public struct HotKey: Hashable, Codable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Codable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    /// A virtual key code (kVK_*), layout independent for the keys used here.
    public var keyCode: UInt32
    public var modifiers: Modifiers
    /// What is printed for the key, e.g. "←" or "F".
    public var keyLabel: String
    /// The NSMenuItem.keyEquivalent for showing the shortcut in a menu.
    public var menuKeyEquivalent: String

    public init(keyCode: UInt32, modifiers: Modifiers, keyLabel: String, menuKeyEquivalent: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
        self.menuKeyEquivalent = menuKeyEquivalent
    }

    /// The shortcut as macOS prints it, modifiers in the system order ⌃⌥⇧⌘.
    public var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + keyLabel
    }
}

/// Virtual key codes (Carbon kVK_*) for the keys the default shortcuts use.
public enum KeyCode {
    public static let leftArrow: UInt32 = 123
    public static let rightArrow: UInt32 = 124
    public static let returnKey: UInt32 = 36
    public static let f: UInt32 = 3
    public static let g: UInt32 = 5
    public static let r: UInt32 = 15
    public static let t: UInt32 = 17
    /// The Backspace key, "delete" on Apple keyboards.
    public static let delete: UInt32 = 51
}

private extension HotKey {
    // NSLeftArrowFunctionKey / NSRightArrowFunctionKey, spelled out so Core
    // needs no AppKit.
    static func leftArrow(_ modifiers: Modifiers) -> HotKey {
        HotKey(keyCode: KeyCode.leftArrow, modifiers: modifiers, keyLabel: "←", menuKeyEquivalent: "\u{F702}")
    }

    static func rightArrow(_ modifiers: Modifiers) -> HotKey {
        HotKey(keyCode: KeyCode.rightArrow, modifiers: modifiers, keyLabel: "→", menuKeyEquivalent: "\u{F703}")
    }

    static func letter(_ code: UInt32, _ letter: String, _ modifiers: Modifiers) -> HotKey {
        HotKey(keyCode: code, modifiers: modifiers, keyLabel: letter.uppercased(), menuKeyEquivalent: letter.lowercased())
    }
}

/// Everything Midstile can do, in menu order.
public enum WindowAction: String, CaseIterable, Sendable {
    case leftHalf
    case rightHalf
    case maximize
    case toggleFullScreen
    case splitViewLeft
    case splitViewRight
    case previousDisplay
    case nextDisplay
    case rescueOffscreenWindows
    case tileWindows
    case gentleArrange
    case restorePreviousPosition

    public var title: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .splitViewLeft: return "Split View Left"
        case .splitViewRight: return "Split View Right"
        case .maximize: return "Maximize"
        case .toggleFullScreen: return "Toggle Full Screen"
        case .previousDisplay: return "Move to Previous Display"
        case .nextDisplay: return "Move to Next Display"
        case .rescueOffscreenWindows: return "Rescue Off-Screen Windows"
        case .tileWindows: return "Tile Windows"
        case .gentleArrange: return "Gentle Arrange"
        case .restorePreviousPosition: return "Restore Previous Position"
        }
    }

    /// Menu sections: actions in the same group sit together between
    /// separators.
    public var group: Int {
        switch self {
        case .leftHalf, .rightHalf, .maximize, .toggleFullScreen: return 0
        case .splitViewLeft, .splitViewRight: return 1
        case .previousDisplay, .nextDisplay: return 2
        case .rescueOffscreenWindows, .tileWindows, .gentleArrange: return 3
        case .restorePreviousPosition: return 4
        }
    }

    /// The key to press while the left + right Command panel is open.
    public var chordMenuKey: String {
        switch self {
        case .leftHalf: return "l"
        case .rightHalf: return "r"
        case .maximize: return "m"
        case .toggleFullScreen: return "f"
        case .splitViewLeft: return "a"
        case .splitViewRight: return "d"
        case .previousDisplay: return "p"
        case .nextDisplay: return "n"
        case .rescueOffscreenWindows: return "e"
        case .tileWindows: return "t"
        case .gentleArrange: return "g"
        case .restorePreviousPosition: return "z"
        }
    }

    /// The default global shortcut. All of them use ⌃⌥ as the base, which no
    /// macOS default shortcut is built on (the system's own tiling shortcuts
    /// use Fn+⌃).
    public var defaultHotKey: HotKey {
        switch self {
        case .leftHalf: return .leftArrow([.control, .option])
        case .rightHalf: return .rightArrow([.control, .option])
        case .splitViewLeft: return .leftArrow([.control, .option, .shift])
        case .splitViewRight: return .rightArrow([.control, .option, .shift])
        case .maximize:
            return HotKey(keyCode: KeyCode.returnKey, modifiers: [.control, .option], keyLabel: "↩", menuKeyEquivalent: "\r")
        case .toggleFullScreen: return .letter(KeyCode.f, "f", [.control, .option])
        case .previousDisplay: return .leftArrow([.control, .option, .command])
        case .nextDisplay: return .rightArrow([.control, .option, .command])
        case .rescueOffscreenWindows: return .letter(KeyCode.r, "r", [.control, .option])
        case .tileWindows: return .letter(KeyCode.t, "t", [.control, .option])
        case .gentleArrange: return .letter(KeyCode.g, "g", [.control, .option])
        case .restorePreviousPosition:
            // NSBackspaceCharacter.
            return HotKey(keyCode: KeyCode.delete, modifiers: [.control, .option], keyLabel: "⌫", menuKeyEquivalent: "\u{8}")
        }
    }
}

public enum ChordMenuShortcut: Equatable, Sendable {
    case action(WindowAction)
    case displayNumber(Int)
    case showDisplayNumbers
    case toggleDisplayMirroring
    case toggleNotifications

    public static let showDisplayNumbersKey = "i"
    public static let toggleDisplayMirroringKey = "o"
    public static let toggleNotificationsKey = "h"

    public static func key(forDisplayNumber number: Int) -> String? {
        (1...9).contains(number) ? String(number) : nil
    }

    /// The panel accepts these keys with Command still held or after release.
    public init?(key: String, flags: UInt) {
        guard flags & (ModifierBits.cancelling & ~ModifierBits.shift) == 0 else { return nil }
        let key = key.lowercased()
        // Some keyboard layouts put the display digits on the shifted layer.
        if let number = Int(key), Self.key(forDisplayNumber: number) == key {
            self = .displayNumber(number)
            return
        }
        guard flags & ModifierBits.shift == 0 else { return nil }
        if let action = WindowAction.allCases.first(where: { $0.chordMenuKey == key }) {
            self = .action(action)
        } else if key == Self.showDisplayNumbersKey {
            self = .showDisplayNumbers
        } else if key == Self.toggleDisplayMirroringKey {
            self = .toggleDisplayMirroring
        } else if key == Self.toggleNotificationsKey {
            self = .toggleNotifications
        } else {
            return nil
        }
    }
}
