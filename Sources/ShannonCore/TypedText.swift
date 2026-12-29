import Foundation

/// Text typed into a terminal for you: a command, a message, a paste. A terminal takes some characters as keys, not
/// text (Ctrl-C drops the line, Esc ends a paste), and what came after one would run as a command of its own.
public enum TypedText {
    /// Holds what you can't see, or see elsewhere than it is: not what it looks like.
    public static func hides(_ text: String) -> Bool { pasted(text) != text || seen(text) != text }

    /// For a paste, or a message: its line breaks and tabs stay. Word and PDFs have line breaks of their own.
    public static func pasted(_ text: String) -> String {
        var plain = text
        if text.unicodeScalars.contains(where: { [0xB, 0xC, 0x85].contains($0.value) }) {
            plain = String(String.UnicodeScalarView(text.unicodeScalars.map { [0xB, 0xC, 0x85].contains($0.value) ? "\n" : $0 }))
        }
        return only(plain) { $0 == "\n" || $0 == "\t" || $0 == "\r" }
    }

    /// For a shell's command line, where Return runs what's there and Tab completes it.
    public static func command(_ text: String) -> String {
        only(seen(text).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\t", with: " ")) { $0 == "\n" }
    }

    /// Without letters that take no room: nobody reads them, an AI does. Those in the flags of England, Scotland and Wales stay.
    private static func seen(_ text: String) -> String {
        func isEmpty(_ c: Unicode.Scalar) -> Bool {
            (0xE0000...0xE0FFF).contains(c.value) || c.value == 0x200B || (0x2060...0x2064).contains(c.value) || c.value == 0x3164 || c.value == 0xFFA0
        }
        guard text.unicodeScalars.contains(where: isEmpty) else { return text }
        var out = String.UnicodeScalarView(), flag = 0
        for c in text.unicodeScalars {
            let tag = (0xE0020...0xE007F).contains(c.value)
            if c.value == 0x1F3F4 { flag = 6 } else if tag { flag -= 1 } else { flag = 0 }
            if !isEmpty(c) || tag && flag >= 0 { out.append(c) }
        }
        return String(out)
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
