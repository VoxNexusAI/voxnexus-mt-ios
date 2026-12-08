#if os(macOS)
import AppKit
import Carbon.HIToolbox
import Observation

/// A system-wide keyboard shortcut: a key and at least one of Command, Option and Control.
struct Shortcut: Equatable {
    let keyCode: UInt32
    let modifiers: NSEvent.ModifierFlags
    /// The key as shown, e.g. "T".
    let key: String

    /// Option-Command-T.
    static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_T), modifiers: [.option, .command], key: "T")

    /// The modifier flags the Carbon hot key functions take.
    var carbonModifiers: UInt32 {
        var flags: UInt32 = 0
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        return flags
    }

    /// As menus show it: Control, Option, Shift, Command, then the key.
    var display: String {
        var text = ""
        if modifiers.contains(.control) { text += "\u{2303}" }
        if modifiers.contains(.option) { text += "\u{2325}" }
        if modifiers.contains(.shift) { text += "\u{21E7}" }
        if modifiers.contains(.command) { text += "\u{2318}" }
        return text + key
    }

    /// A key press that can be a shortcut: a printable key with Command, Option or Control. Nil otherwise.
    init?(event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !modifiers.intersection([.command, .option, .control]).isEmpty,
              let chars = event.charactersIgnoringModifiers, chars.count == 1, let char = chars.first,
              char.isASCII, char == " " || char.isLetter || char.isNumber || char.isPunctuation || char.isSymbol
        else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers, key: char == " " ? "Space" : chars.uppercased())
    }

    init(keyCode: UInt32, modifiers: NSEvent.ModifierFlags, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// "keyCode:modifiers:key", as kept in the preferences.
    var stored: String { "\(keyCode):\(modifiers.rawValue):\(key)" }

    init?(stored: String) {
        let parts = stored.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.count == 3, let code = UInt32(parts[0]), let flags = UInt(parts[1]), !parts[2].isEmpty else {
            return nil
        }
        self.init(keyCode: code, modifiers: NSEvent.ModifierFlags(rawValue: flags), key: parts[2])
    }
}

/// The Mac app's own settings (Settings window): the menu bar item and the quick translate shortcut. They are kept in
/// the app's preferences; the language pair and the theme stay in the shared settings file.
@MainActor
@Observable
final class MacPrefs {
    static let shared = MacPrefs()

    /// The menu bar item is shown and closing the window keeps the app running.
    private(set) var menuBar: Bool
    /// Nil: no shortcut.
    private(set) var shortcut: Shortcut?
    /// The Settings window is waiting for a new shortcut; the current one is off meanwhile.
    private(set) var recording = false
    /// The shortcut could not be registered, usually because another app has it.
    var shortcutTaken = false

    /// Applies a change (MacQuick).
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Keys {
        static let menuBar = "menuBar"
        static let shortcut = "quickShortcut"
    }

    init() {
        menuBar = defaults.object(forKey: Keys.menuBar) as? Bool ?? true
        if let stored = defaults.string(forKey: Keys.shortcut) {
            shortcut = stored == "off" ? nil : Shortcut(stored: stored) ?? .standard
        } else {
            shortcut = .standard
        }
    }

    func setMenuBar(_ on: Bool) {
        menuBar = on
        defaults.set(on, forKey: Keys.menuBar)
        onChange()
    }

    func setShortcut(_ new: Shortcut?) {
        shortcut = new
        defaults.set(new?.stored ?? "off", forKey: Keys.shortcut)
        onChange()
    }

    func setRecording(_ on: Bool) {
        recording = on
        onChange()
    }
}
#endif
