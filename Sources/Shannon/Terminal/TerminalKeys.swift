import AppKit

/// Keys, as what a terminal sends for them.
enum TerminalKeys {
    private static let escape = "\u{1B}"
    /// What starts the longer ones.
    private static let long = escape + "["

    private struct Press: Hashable {
        let key: Int
        let with: NSEvent.ModifierFlags.RawValue
        init(_ key: Int, _ with: NSEvent.ModifierFlags) { (self.key, self.with) = (key, with.rawValue) }
    }

    private static let left = NSLeftArrowFunctionKey, right = NSRightArrowFunctionKey
    private static let back = NSDeleteCharacter, forward = NSDeleteFunctionKey

    /// What a Mac text field does with these, in the words shells and AIs know: Emacs's (⌥ goes by word, ⌘ to the
    /// line's end). With ⇧ they select, for programs that can: xterm's arrows, that a shell ignores.
    private static let text: [Press: String] = [
        Press(left, .option): escape + "b", Press(right, .option): escape + "f",
        Press(back, .option): escape + "\u{7F}", Press(forward, .option): escape + "d",
        Press(left, .command): "\u{01}", Press(right, .command): "\u{05}", // ⌃A, ⌃E
        Press(back, .command): "\u{15}", Press(forward, .command): "\u{0B}", // ⌃U, ⌃K
        Press(left, [.option, .shift]): long + "1;4D", Press(right, [.option, .shift]): long + "1;4C",
        Press(left, [.command, .shift]): long + "1;2H", Press(right, [.command, .shift]): long + "1;2F",
    ]

    /// Nil for a key that isn't one of those.
    static func inText(_ event: NSEvent) -> String? {
        guard let key = event.charactersIgnoringModifiers?.unicodeScalars.first else { return nil }
        return text[Press(Int(key.value), event.modifierFlags.intersection([.command, .option, .control, .shift]))]
    }

    /// Any other key, by its place on the keyboard: a character has none for the arrows and the like.
    /// `arrowsForApp`: the program asked for the arrows' other form.
    static func plain(_ event: NSEvent, arrowsForApp: Bool) -> String {
        let arrow = arrowsForApp ? escape + "O" : long
        return switch event.keyCode {
        case 126: arrow + "A"
        case 125: arrow + "B"
        case 124: arrow + "C"
        case 123: arrow + "D"
        case 36, 76: "\r"
        case 48: event.modifierFlags.contains(.shift) ? long + "Z" : "\t"
        case 51: "\u{7F}"
        case 53: escape
        case 115: long + "H" // Home
        case 116: long + "5~" // Page Up
        case 117: long + "3~" // Delete, forward
        case 119: long + "F" // End
        case 121: long + "6~" // Page Down
        default: event.characters ?? ""
        }
    }
}
