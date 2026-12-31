import Foundation

/// A word of a command, as a shell has to be given it.
public enum ShellWord {
    /// As it is when the shell would leave it alone, else in quotes.
    public static func quoted(_ word: String) -> String {
        let plain = word.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-_./=:@,+%".unicodeScalars.contains($0) }
        return plain && !word.isEmpty ? word : "'" + word.split(separator: "'", omittingEmptySubsequences: false).joined(separator: #"'\''"#) + "'"
    }

    public static func line(_ words: [String]) -> String { words.map(quoted).joined(separator: " ") }

    /// With a backslash before what a shell would read as its own, for a word that shows as you'd type it. Any program
    /// can be asked for one, so what isn't surely plain has it.
    public static func escaped(_ word: String) -> String {
        let plain = CharacterSet.alphanumerics.union(["/", ".", "_", "-", "+", ",", ":", "@", "%"])
        return word.unicodeScalars.reduce(into: "") { out, letter in out += (plain.contains(letter) ? "" : "\\") + String(letter) }
    }

    /// How a file is written from `folder`: from there on when it's inside it, else whole.
    public static func path(_ file: String, from folder: String?) -> String {
        guard var folder, folder != "/" else { return file }
        if !folder.hasSuffix("/") { folder += "/" }
        return file.hasPrefix(folder) && file != folder ? String(file.dropFirst(folder.count)) : file
    }
}
