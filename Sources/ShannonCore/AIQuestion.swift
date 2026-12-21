import Foundation

extension AIProvider {
    /// What another AI (Codex, Grok, Gemini) asks on its screen while it waits for you there, or nil.
    ///
    /// Two ways to know: a question these apps are known to ask, or the shape every one of their choices has,
    /// a numbered list with one picked (`› 1. Allow`) and a line saying how to answer (enter, esc). The shape
    /// catches questions no list of phrases knows yet, such as Codex asking to let an MCP server run a tool.
    public func question(onScreen rows: [String]) -> String? {
        // The last rows with something on them: a short screen leaves empty rows under its question.
        let used = rows.lastIndex { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { rows[...$0] } ?? []
        let tail = Array(used.suffix(24))
        let phrases: [String] = switch self {
        case .openai: ["Would you like to run the following command?", "Would you like to make the following edits?",
                       "Would you like to grant these permissions?", "Do you want to approve network access",
                       "MCP server to run tool"]
        case .grok: ["Allow", "Approve", "Run this command?", "Do you want to"]
        case .google: ["Allow execution of", "Apply this change?", "Do you want to proceed?"]
        case .claude: []
        }
        for row in tail.reversed() {
            let line = row.trimmingCharacters(in: .whitespaces)
            if phrases.contains(where: { line.localizedCaseInsensitiveContains($0) }), line.count < 160, line.hasSuffix("?") || line.contains("(y/n)") {
                return line
            }
        }
        return Self.choiceQuestion(tail)
    }

    /// A numbered list of at least two choices, one of them picked, with a key to answer under it: the
    /// question is the last line above the list that ends in "?", else the line just above it.
    static func choiceQuestion(_ rows: [String]) -> String? {
        let lines = rows.map { $0.trimmingCharacters(in: .whitespaces) }
        let picked = /^[›❯>▶●]\s*\d+\.\s+\S/
        let option = /^([›❯>▶●]\s*)?\d+\.\s+\S/
        guard let on = lines.lastIndex(where: { $0.firstMatch(of: picked) != nil }) else { return nil }
        // Up to the first choice, over the lines a long choice wraps onto.
        var first = on
        for k in stride(from: on - 1, through: 0, by: -1) {
            if lines[k].firstMatch(of: option) != nil { first = k } else if lines[k].isEmpty || lines[k].hasSuffix("?") { break }
        }
        guard let keys = lines[on...].firstIndex(where: Self.answerKeys),
              lines[first..<keys].filter({ $0.firstMatch(of: option) != nil }).count >= 2 else { return nil }
        let above = lines[..<first].filter { !$0.isEmpty && !$0.allSatisfy { "─━═-▔▁".contains($0) } }
        return above.last(where: { $0.hasSuffix("?") }) ?? above.last
    }

    /// The line under a list of choices that says how to answer.
    static func answerKeys(_ line: String) -> Bool {
        let l = line.lowercased()
        return (l.contains("enter") || l.contains("esc")) && (l.contains("submit") || l.contains("confirm") || l.contains("select") || l.contains("cancel"))
    }
}
