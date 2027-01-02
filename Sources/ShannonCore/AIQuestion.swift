import Foundation

extension AIProvider {
    /// It's updating itself, which takes the message field's place for a while: work, not a question.
    public func isUpdating(onScreen rows: [String]) -> Bool {
        self == .openai && !quitToUpdate(onScreen: rows)
            && rows.contains { $0.hasPrefix("Updating Codex via") || $0.hasPrefix("Updating the local background server") }
    }

    /// It has just updated itself, or tried to, and quit for it: "Please restart Codex."
    public func quitToUpdate(onScreen rows: [String]) -> Bool {
        guard self == .openai else { return false }
        let last = rows.filter { !$0.allSatisfy(\.isWhitespace) }.suffix(8).joined(separator: " ")
        return ["Please restart Codex", "Relaunch Codex to reconnect"].contains { last.contains($0) }
            || last.range(of: "(npm|bun|pnpm|brew|sh|curl)[^`]*` failed with status", options: .regularExpression) != nil
    }

    /// Why its update failed, from what the installer said before it quit; nil when it worked.
    public func updateFailure(onScreen rows: [String]) -> AIScreen.Notice? {
        guard quitToUpdate(onScreen: rows),
              let end = rows.lastIndex(where: { $0.contains("` failed with status") || $0.contains("Please restart Codex") }),
              !rows[end].contains("Please restart Codex") else { return nil }
        let start = rows[..<end].lastIndex { $0.hasPrefix("Updating Codex via") }.map { $0 + 1 } ?? max(0, end - 12)
        let said = rows[start..<end].map {
            $0.replacingOccurrences(of: #"^\s*(npm (error|ERR!)\s*)?(\[?Error:|curl: \(\d+\))?\s*|\]?\s*\{?\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespaces)
        }.filter { $0.contains(where: \.isLetter) }
        // The line that says it in words, over the installer's codes and paths.
        let words = ["denied", "not permitted", "no space", "not found", "timed out", "timeout", "network", "could not resolve", "certificate", "econn", "enotfound"]
        let why = said.first { line in words.contains { line.lowercased().contains($0) } } ?? said.last
        return AIScreen.Notice("\(name) couldn’t update" + (why.map { ": " + $0.prefix(200) } ?? ""), isError: true)
    }

    /// What another AI (Codex, Grok, Antigravity, Gemini) asks on its screen while it waits for you there, or nil.
    ///
    /// Two ways to know: the shape all their questions have (`AIScreen`: a list with one picked, or a line that
    /// says which keys answer), which catches the ones nobody listed, or words these apps are known to ask in.
    /// Never while its message field is up: the same words are then in the conversation.
    public func question(onScreen rows: [String]) -> String? {
        let screen = AIScreen.read(rows, by: self)
        if self == .antigravity, screen.state == .question, case .terms? = AntigravityStart(onScreen: rows) { return AntigravityStart.asks }
        let shown = Array(rows[screen.rows])
        switch screen.state {
        case .question:
            return ClaudeAsk(rows: shown, by: self)?.title ?? knownWords(shown) ?? Self.firstWords(shown.map { AIScreen.plain($0, by: self) })
        case .other:
            return knownWords(shown)
        case .field, .blank, .panel:
            return nil
        }
    }

    /// A line in words this AI's app asks in.
    func knownWords(_ rows: [String]) -> String? {
        let phrases: [String] = switch self {
        case .openai: ["Would you like to run the following command?", "Would you like to make the following edits?",
                       "Would you like to grant these permissions?", "Do you want to approve network access",
                       "MCP server to run tool"]
        case .grok: ["Allow", "Approve", "Run this command?", "Do you want to"]
        case .antigravity: ["Run this command?", "Allow calling this tool?", "Allow creation of this file?", "Allow editing", "Do you trust the contents of this project?"]
        case .google: ["Allow execution of", "Apply this change?", "Do you want to proceed?"]
        case .claude: []
        }
        for row in rows.reversed() {
            let line = row.trimmingCharacters(in: .whitespaces)
            if phrases.contains(where: { line.localizedCaseInsensitiveContains($0) }), line.count < 160, line.hasSuffix("?") || line.contains("(y/n)") {
                return line
            }
        }
        return nil
    }

    /// The first line with words in it: a panel's title.
    private static func firstWords(_ rows: [String]) -> String? {
        rows.lazy.map { AIScreen.undrawn($0).trimmingCharacters(in: .whitespaces) }.first { $0.contains(where: \.isLetter) && $0.count < 160 }
    }
}
