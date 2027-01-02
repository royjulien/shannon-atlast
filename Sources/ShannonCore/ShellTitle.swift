import Foundation

/// What a terminal's title (the one a program sets, with OSC 0 or 2) is worth showing.
public enum ShellTitle: Equatable, Sendable {
    /// Said by this Mac's own shell, `ana@mac:~/shop`: nothing the folder doesn't say.
    case thisMac
    /// The same from another computer, over ssh: which one is what matters.
    case elsewhere(host: String, folder: String)
    /// A program's own words: vim, htop, an AI.
    case words(String)

    /// Nil when it says nothing. `names`: what this Mac is called, in any of its ways ("Ana’s Mac", "Anas-Mac.local").
    public init?(_ title: String, thisMac names: [String]) {
        let title = title.trimmingCharacters(in: .whitespaces)
        if title.isEmpty { return nil }
        guard let prompt = title.wholeMatch(of: /(?s)[^ @]*@([^ :]+):(.*)/) else { self = .words(title); return }
        let host = Self.short(String(prompt.1))
        let isHere = (names + ["localhost"]).map(Self.short).contains { name in
            [name, name.replacing(" ", with: "-")].contains { $0.caseInsensitiveCompare(host) == .orderedSame }
        }
        let folder = prompt.2.trimmingCharacters(in: .whitespaces)
        self = isHere ? .thisMac : .elsewhere(host: host, folder: folder.isEmpty ? "~" : folder)
    }

    /// "web1.example.com" is "web1".
    private static func short(_ host: String) -> String { String(host.prefix { $0 != "." }) }
}
