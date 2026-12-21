import Foundation

/// Numbered choices with lettered options in Claude's answer ("1. Where it lives:
/// (a) … (my pick) (b) …"), so the Reader can offer them as one-click replies.
public struct ChoiceQuestion: Equatable, Sendable {
    public struct Option: Equatable, Sendable {
        public let letter: String
        public let text: String
        /// Claude marked it "(my pick)" or "(recommended)".
        public let recommended: Bool
    }

    public let number: String
    public let title: String
    public var options: [Option]
    public var pick: String? { options.first(where: \.recommended)?.letter }

    /// Questions with at least two options each; empty when the answer offers none.
    public static func parse(_ markdown: String) -> [ChoiceQuestion] {
        var questions: [ChoiceQuestion] = []
        for block in MarkdownBlock.parse(markdown) {
            guard case .list(let items) = block else { continue }
            for item in items {
                if let option = Self.option(item.text), !questions.isEmpty, item.indent > 0 || item.marker == "•" {
                    questions[questions.count - 1].options.append(option)
                } else if item.indent == 0, item.marker != "•" {
                    let title = item.text.replacingOccurrences(of: "**", with: "")
                        .trimmingCharacters(in: CharacterSet(charactersIn: ": ").union(.whitespaces))
                    questions.append(ChoiceQuestion(number: String(item.marker.dropLast()), title: title, options: []))
                }
            }
        }
        let valid = questions.filter { $0.options.count >= 2 }
        return valid.count == questions.count ? valid : []
    }

    private static let optionPattern = try! NSRegularExpression(pattern: #"^\(?([a-zA-Z])[).]\s+(.+)$"#)
    private static let pickMarkers = ["(my pick)", "(recommended)", "(my recommendation)", "(suggested)"]

    private static func option(_ text: String) -> Option? {
        let ns = text as NSString
        guard let m = optionPattern.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var body = ns.substring(with: m.range(at: 2))
        let lower = body.lowercased()
        let recommended = pickMarkers.contains { lower.contains($0) }
        for marker in pickMarkers {
            if let r = body.range(of: marker, options: .caseInsensitive) { body.removeSubrange(r) }
        }
        return Option(letter: ns.substring(with: m.range(at: 1)).lowercased(),
                      text: body.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces),
                      recommended: recommended)
    }

    /// The answer ends by asking something you'd answer yes or no ("Should I go ahead?").
    public static func endsWithQuestion(_ markdown: String) -> Bool {
        guard let last = MarkdownBlock.parse(markdown).last, case .paragraph(let text) = last else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
    }
}

/// Commands Claude gives you to run yourself, and whether their output looks like a failure.
public enum ShellCommand {
    static let shells: Set<String> = ["bash", "sh", "zsh", "shell", "console", "terminal", "fish"]
    static let notShell = ["{", "<", "//", "/*", "#!", "func ", "let ", "var ", "const ", "import ", "def ", "class ",
                           "struct ", "export default", "return ", "SELECT ", "select "]

    /// The command to type for a code block, or nil when it isn't one: a shell-tagged
    /// block, or an untagged one of a few lines that reads like a command. A leading
    /// "$ " prompt is dropped, and so is Claude Code's "! " (run it from Claude's prompt).
    public static func runnable(language: String?, code: String) -> String? {
        let lines = code.components(separatedBy: "\n")
            .map(dropPrompt)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return nil }
        let command = lines.joined(separator: "\n")
        if let language, !language.isEmpty { return shells.contains(language.lowercased()) ? command : nil }
        guard lines.count <= 6, let first = lines.first?.trimmingCharacters(in: .whitespaces),
              !notShell.contains(where: { first.hasPrefix($0) }),
              let head = first.split(separator: " ").first,
              head.allSatisfy({ $0.isLetter || $0.isNumber || "._-/~=".contains($0) }) else { return nil }
        return command
    }

    /// Programs whose name starting a code span in Claude's prose (`bash scripts/db-roles.sh`)
    /// says it's a command to run.
    static let commandHeads: Set<String> = [
        "bash", "sh", "zsh", "npm", "npx", "pnpm", "yarn", "bun", "bunx", "node", "deno", "python", "python3", "pip", "pip3",
        "uv", "uvx", "poetry", "brew", "git", "gh", "make", "cargo", "swift", "go", "docker", "kubectl", "psql", "supabase",
        "wrangler", "vercel", "curl", "chmod", "open", "bundle", "rails", "rake", "php", "composer", "terraform",
        "xcodebuild", "pod", "flutter", "dart", "claude", "sudo", "source", "launchctl", "defaults", "tmux", "ssh", "scp",
        "rsync", "ls", "mkdir", "cp", "mv", "rm", "cat", "echo", "touch", "cd", "export", "kill", "lsof", "find", "grep", "tail", "jq", "createdb", "dropdb", "pg_dump", "redis-cli", "mvn", "gradle", "dotnet", "mix", "pytest", "ruff", "tsc", "turbo",
    ]

    /// The command in an inline code span of Claude's prose, or nil when the span isn't one:
    /// one line, at least two words, starting with a known program or a `./script`.
    /// A leading "$ " or "! " is dropped.
    public static func inlineRunnable(_ span: String) -> String? {
        let command = dropPrompt(span).trimmingCharacters(in: .whitespaces)
        guard !command.contains("\n"), !command.contains("`"), command.count < 400 else { return nil }
        let words = command.split(separator: " ")
        guard words.count >= 2, let head = words.first else { return nil }
        if head.hasPrefix("./"), head.count > 2 { return command }
        return commandHeads.contains(String(head)) ? command : nil
    }

    /// A command Claude wants you to run with its "!": usually one that asks you something
    /// (a password, a token at a hidden prompt), so its terminal takes the keyboard.
    public static func expectsYou(_ code: String) -> Bool {
        code.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("!")
    }

    private static func dropPrompt(_ line: String) -> String {
        let trimmed = line.drop { $0 == " " }
        for prompt in ["$ ", "! "] where trimmed.hasPrefix(prompt) { return String(trimmed.dropFirst(prompt.count)) }
        return trimmed == "!" || trimmed == "$" ? "" : line
    }

    private static let failure = try! NSRegularExpression(
        pattern: #"\berror\b|\bfailed\b|command not found|no such file|permission denied|traceback|\bfatal:|\bpanic:|exception\b|cannot find|\bERR!|not recognized"#,
        options: [.caseInsensitive])
    private static let noProblem = try! NSRegularExpression(
        pattern: #"\b0 (errors?|failed|failures)\b|\bno errors?\b|without errors"#, options: [.caseInsensitive])

    /// Output that reports an error on some line (but not "0 errors").
    public static func looksFailed(_ output: String) -> Bool {
        output.components(separatedBy: "\n").contains { line in
            let r = NSRange(location: 0, length: (line as NSString).length)
            return failure.firstMatch(in: line, range: r) != nil && noProblem.firstMatch(in: line, range: r) == nil
        }
    }
}
