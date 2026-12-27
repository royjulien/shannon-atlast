import Foundation

/// A message an AI didn't take at first, written down so the reason can be found: when, how often it was tried, and
/// what its screen looked like, with every letter that could be yours blotted out.
public enum MissedMessage {
    /// The words an AI's app puts around its field. All others show as "aaaa".
    private static let known: Set<String> = [
        "local", "cloud", "cycle", "change", "enter", "return", "esc", "tab", "ctrl", "shift", "submit", "send", "confirm", "cancel", "press",
        "queue", "queued", "message", "messages", "warning", "warnings", "view", "starting", "loading", "working", "booting", "mcp", "server",
        "servers", "agents", "for", "to", "shortcuts", "ask", "codex", "do", "anything", "offline", "reconnecting", "pasted", "content", "chars",
        "interrupt", "startup", "sign", "in", "update", "available", "failed", "permissions", "updated", "model", "usage", "limit",
    ]

    /// The last rows of a screen, blotted.
    public static func masked(_ screen: [String], rows: Int = 16) -> [String] {
        guard let end = screen.lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }) else { return [] }
        return screen[max(0, end + 1 - rows)...end].map { row in
            var out = "", word = ""
            func close() { out += known.contains(word.lowercased()) ? word : String(repeating: "a", count: word.count); word = "" }
            for c in row { if c.isLetter { word.append(c) } else { close(); out.append(c.isNumber ? "0" : c) } }
            close()
            return out
        }
    }

    /// `taken`: how many seconds it took; nil when it never was.
    public static func line(_ ai: AIProvider, version: String, returns: Int, pasted: Int, taken: Int?, screen: [String], at now: Date = Date()) -> String {
        "\(now.formatted(.iso8601)) Shannon \(version), \(ai.name): " + (taken.map { "taken after \($0) s" } ?? "not taken")
            + ", \(returns) more returns" + (pasted > 0 ? ", written again after \(pasted) s" : "") + "\n" + screen.map { "  | \($0)\n" }.joined()
    }
}
