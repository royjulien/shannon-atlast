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
}

/// Commands Claude gives you to run yourself, and whether their output looks like a failure.
public enum ShellCommand {
    static let shells: Set<String> = ["bash", "sh", "zsh", "shell", "console", "terminal", "fish"]
    /// The command to type for a code block, or nil when it isn't one: a shell-tagged
    /// block, or an untagged one of a few lines that starts like a command does. A title or a
    /// message to copy comes in the same kind of block, so it has to look like one, not just
    /// not look like something else. A leading
    /// "$ " prompt is dropped, and so is Claude Code's "! " (run it from Claude's prompt).
    public static func runnable(language: String?, code: String) -> String? {
        guard !TypedText.hides(code) else { return nil }
        let lines = code.components(separatedBy: "\n")
            .map(dropPrompt)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return nil }
        let command = lines.joined(separator: "\n")
        if let language, !language.isEmpty { return shells.contains(language.lowercased()) ? command : nil }
        guard lines.count <= 6, let first = lines.first(where: { !$0.hasPrefix("#") }) else { return nil }
        // "$ " in front says it's typed at a prompt.
        let isPrompted = !code.components(separatedBy: "\n").contains(first)
        return startsLikeCommand(first, all: command, isPrompted: isPrompted) ? command : nil
    }

    private static func startsLikeCommand(_ line: String, all: String, isPrompted: Bool) -> Bool {
        guard !readsAsSentence(line) else { return false }
        var words = line.split(separator: " ")
        // NAME=value in front of the program; alone, it's a line of a settings file.
        while let word = words.first, word.firstMatch(of: /^[A-Za-z_][A-Za-z0-9_]*=/) != nil {
            // Its value can have spaces: "$(gh auth token)".
            var open = word.count { $0 == "\"" } % 2 == 1
            words.removeFirst()
            while open, let next = words.first { if next.count(where: { $0 == "\"" }) % 2 == 1 { open = false }; words.removeFirst() }
        }
        guard let head = words.first.map(String.init), head.allSatisfy({ $0.isLetter || $0.isNumber || "._-/~".contains($0) }) else { return false }
        if commandHeads.contains(head) { return true }
        if ["for", "while", "until", "if"].contains(head) { return all.contains("; do") || all.contains("; then") || all.contains("\ndo") || all.contains("\nthen") }
        guard head.first?.isUppercase == false else { return false }
        if isPrompted || head.hasPrefix("./") && head.count > 2 { return true }
        if head.contains("/") {
            let parts = head.split(separator: "/")
            if let name = parts.last, name.hasSuffix(".sh") || commandHeads.contains(String(name)) || parts.dropLast().last.map({ ["bin", "sbin"].contains($0) }) == true { return true }
        }
        // A program we don't know, given options or followed by another command.
        return words.dropFirst().contains { $0 == "&&" || $0.firstMatch(of: /^--?[A-Za-z][A-Za-z0-9-]*(=.*)?$/) != nil }
    }

    /// "make sure it works" starts with a program's name too. What's in quotes or a comment doesn't count: a commit has a message.
    private static func readsAsSentence(_ line: String) -> Bool {
        let bare = line.replacing(/"[^"]*"|'[^']*'|\s#.*/, with: "")
        return bare.split(whereSeparator: { " ,.;:!?".contains($0) }).contains { sentenceWords.contains($0.lowercased()) }
    }
    private static let sentenceWords: Set<String> = ["a", "an", "the", "it", "its", "is", "are", "was", "your", "my", "our", "their", "this", "that", "of", "with", "and", "you", "we", "me", "them", "what", "how", "sure"]

    /// Words to read or paste somewhere (a post, an email, a title), not code: they have no colors, and their
    /// lines wrap. Whatever a line's place matters in (code, a drawing, a table) isn't.
    public static func isProse(language: String?, code: String) -> Bool {
        guard ["", "text", "txt", "plaintext", "plain"].contains(language?.lowercased() ?? ""), runnable(language: nil, code: code) == nil else { return false }
        let lines = code.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var long = 0
        for line in lines {
            if line.hasPrefix("  ") || line.hasPrefix("\t") || line.contains("   ") || line.contains("|") { return false }
            if let last = line.trimmingCharacters(in: .whitespaces).last, "{};\\".contains(last) { return false }
            if line.unicodeScalars.contains(where: { (0x2190...0x21FF).contains($0.value) || (0x2500...0x259F).contains($0.value) }) { return false }
            let words = line.split(separator: " ")
            let plain = words.count(where: isPlainWord)
            if words.count >= 6 {
                guard Double(plain) >= Double(words.count) * 0.8 else { return false }
                long += 1
            }
        }
        return long > 0
    }

    private static func isPlainWord(_ word: Substring) -> Bool {
        let bare = word.drop { "\"'“‘(".contains($0) }
        guard bare.first?.isLetter == true || bare.first?.isNumber == true, let end = bare.lastIndex(where: { $0.isLetter || $0.isNumber }) else { return false }
        return bare[...end].allSatisfy { $0.isLetter || $0.isNumber || "'’-".contains($0) } && bare[bare.index(after: end)...].allSatisfy { "\"'”’).,:;!?…*".contains($0) }
    }

    /// Programs whose name starting a code span in Claude's prose (`bash scripts/db-roles.sh`)
    /// says it's a command to run.
    static let commandHeads: Set<String> = [
        "bash", "sh", "zsh", "npm", "npx", "pnpm", "yarn", "bun", "bunx", "node", "deno", "python", "python3", "pip", "pip3",
        "uv", "uvx", "poetry", "brew", "git", "gh", "make", "cargo", "swift", "go", "docker", "kubectl", "psql", "supabase",
        "wrangler", "vercel", "curl", "chmod", "open", "bundle", "rails", "rake", "php", "composer", "terraform",
        "xcodebuild", "pod", "flutter", "dart", "claude", "sudo", "source", "launchctl", "defaults", "tmux", "ssh", "scp",
        "rsync", "ls", "mkdir", "cp", "mv", "rm", "cat", "echo", "touch", "cd", "export", "kill", "lsof", "find", "grep", "tail", "jq", "createdb", "dropdb", "pg_dump", "redis-cli", "mvn", "gradle", "dotnet", "mix", "pytest", "ruff", "tsc", "turbo",
        "ffmpeg", "wget", "tar", "unzip", "zip", "sed", "awk", "ps", "pkill", "killall", "which", "env", "printf", "head", "diff", "ln", "du", "df", "chown", "nohup", "xcrun", "codesign", "security", "plutil", "osascript", "softwareupdate", "mas", "caffeinate", "ping", "dig", "nvm", "fnm", "volta", "corepack", "vite", "next", "astro", "expo", "eas", "jest", "vitest", "playwright", "eslint", "prettier", "prisma", "drizzle-kit", "shopify", "firebase", "gcloud", "aws", "az", "heroku", "fly", "flyctl", "railway", "netlify", "stripe", "ollama", "codex", "gemini", "grok", "ruby", "gem", "perl", "java", "javac", "gcc", "clang", "cmake", "ninja", "rustc", "rustup", "conda", "pipx", "alembic", "flask", "django-admin", "uvicorn", "gunicorn", "streamlit", "jupyter", "mysql", "sqlite3", "mongosh", "ansible", "helm", "docker-compose", "podman", "nginx", "caddy", "ngrok", "cloudflared", "ssh-keygen", "ssh-add", "openssl", "gpg", "systemctl", "apt", "apt-get", "act", "just", "task", "direnv", "mise", "asdf",
    ]

    /// The command in an inline code span of Claude's prose, or nil when the span isn't one:
    /// one line, at least two words, starting with a known program or a `./script`.
    /// A leading "$ " or "! " is dropped.
    public static func inlineRunnable(_ span: String) -> String? {
        guard !TypedText.hides(span) else { return nil }
        let command = dropPrompt(span).trimmingCharacters(in: .whitespaces)
        guard !command.contains("\n"), !command.contains("`"), command.count < 400 else { return nil }
        let words = command.split(separator: " ")
        guard words.count >= 2, let head = words.first, !readsAsSentence(command) else { return nil }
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
