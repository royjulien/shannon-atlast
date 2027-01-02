import Foundation

/// The model a chat answers with and how hard it thinks, before any answer has said so.
public struct ModelInUse: Equatable, Sendable {
    /// As its app puts it ("Opus 5.6") or takes it ("claude-opus-5-6", "opus").
    public var model: String?
    /// "high"; nil when its app didn't say.
    public var effort: String?

    public init(model: String? = nil, effort: String? = nil) { self.model = model; self.effort = effort }

    // Made once: written in the loop, each was put together again for every row of every chat, every second, and that was
    // most of what Shannon did while it stood still.
    nonisolated(unsafe) private static let startLine = /^[\s│]*([▐▛█▜▌▝▘▀▄▟▙▖▗]*[\s▐▛█▜▌▝▘▀▄▟▙▖▗]*)((?:Fable|Opus|Sonnet|Haiku) \d+(?:\.\d+)?)(?: \([^)]*\))?(?: with (\w+) effort)?(?: · (\S+)|\s*$)/
    nonisolated(unsafe) private static let modelAnswer = /^\s*⎿\s+(?:Set model to|Kept model as) `?([^`]+?)`?(?: with (\w+) effort)?(?: and saved .*| \(.*|\s*)$/
    nonisolated(unsafe) private static let effortAnswer = /^\s*⎿\s+Set effort(?: level)? to (\w+)/
    nonisolated(unsafe) private static let overField = /(?:^|\s)[○◯◔◐◑◒◓◕●◉] (low|medium|high|xhigh|max) · \/effort\s*$/

    /// What Claude Code's screen says, top to bottom: the line beside its logo as it starts ("Opus 5.6 with medium
    /// effort · Claude Max"), then what `/model` and `/effort` answered. `before` stands for what isn't on it any
    /// more. Only for a chat without an answer yet: from then on its transcript has it.
    public static func claude(onScreen rows: [String], before: ModelInUse? = nil) -> ModelInUse? {
        var now = before ?? ModelInUse()
        for row in rows {
            if let start = row.firstMatch(of: startLine) {
                // Without the logo, only with your plan after it: "Opus 5.6 · Deep work" is a row of a list.
                let logo = !start.output.1.allSatisfy(\.isWhitespace), plan = start.output.4.map { $0 == "Claude" || $0 == "API" } == true
                guard logo || plan else { continue }
                now = ModelInUse(model: String(start.output.2), effort: start.output.3.map { $0.lowercased() })
            } else if let set = row.firstMatch(of: modelAnswer) {
                now = ModelInUse(model: String(set.output.1), effort: set.output.2.map { $0.lowercased() })
            } else if let set = row.firstMatch(of: effortAnswer) {
                now.effort = set.output.1 == "auto" ? nil : set.output.1.lowercased()
            } else if let shown = row.firstMatch(of: overField) {
                now.effort = String(shown.output.1) // over its message box: "◐ medium · /effort"
            }
        }
        return now == ModelInUse() ? nil : now
    }

    /// What the command that started it asked for (`claude --model opus`, `codex -c model_reasoning_effort=high`).
    public static func asked(_ ai: AIProvider, arguments: [String]) -> ModelInUse? {
        func value(of names: Set<String>) -> String? {
            for (i, word) in arguments.enumerated() {
                if let eq = word.firstIndex(of: "="), names.contains(String(word[..<eq])) { return String(word[word.index(after: eq)...]) }
                if names.contains(word), i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-") { return arguments[i + 1] }
            }
            return nil
        }
        // Codex takes any setting with -c: `-c model_reasoning_effort=high`, its value maybe in quotes.
        func setting(_ key: String) -> String? {
            for (i, word) in arguments.enumerated().dropFirst().reversed() where word.hasPrefix(key + "=") && ["-c", "--config"].contains(arguments[i - 1]) {
                return word.dropFirst(key.count + 1).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            }
            return nil
        }
        let found = switch ai {
        case .claude: ModelInUse(model: value(of: ["--model"]), effort: value(of: ["--effort"]))
        case .openai: ModelInUse(model: value(of: ["-m", "--model"]) ?? setting("model"), effort: setting("model_reasoning_effort"))
        case .grok: ModelInUse(model: value(of: ["-m", "--model"]), effort: value(of: ["--effort"]))
        case .antigravity: value(of: ["--model"]).map { id in
            let (model, effort) = AIProvider.antigravityModel(id)
            return ModelInUse(model: model, effort: value(of: ["--effort"]) ?? effort)
        } ?? ModelInUse(effort: value(of: ["--effort"]))
        case .google: ModelInUse(model: value(of: ["-m", "--model"]))
        }
        return found == ModelInUse() ? nil : found
    }
}
