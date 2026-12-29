import Foundation

/// Text typed into a terminal for you: a command, a message, a paste. A terminal takes some characters as keys, not
/// text (Ctrl-C drops the line, Esc ends a paste), and what came after one would run as a command of its own.
public enum TypedText {
    /// Holds what you can't see, or see elsewhere than it is: not what it looks like.
    public static func hides(_ text: String) -> Bool { pasted(text) != text }

    /// For a paste, or a message: its line breaks and tabs stay.
    public static func pasted(_ text: String) -> String { only(text) { $0 == "\n" || $0 == "\t" || $0 == "\r" } }

    /// For a shell's command line, where Return runs what's there and Tab completes it.
    public static func command(_ text: String) -> String {
        only(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\t", with: " ")) { $0 == "\n" }
    }

    private static func only(_ text: String, _ kept: (Unicode.Scalar) -> Bool) -> String {
        guard text.unicodeScalars.contains(where: { isHidden($0) && !kept($0) }) else { return text }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: text.unicodeScalars.filter { !isHidden($0) || kept($0) })
        return String(out)
    }

    /// A control character, or one that makes text read in another order than it is.
    private static func isHidden(_ c: Unicode.Scalar) -> Bool {
        c.value < 0x20 || (0x7F...0x9F).contains(c.value) || (0x202A...0x202E).contains(c.value) || (0x2066...0x2069).contains(c.value)
    }
}
