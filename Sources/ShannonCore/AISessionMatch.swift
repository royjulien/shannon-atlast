import Foundation

/// Which session file is a running AI's (Codex, Grok, Antigravity, Gemini): they don't say, so it's worked out from
/// how it was started, when, and in which folder. Two of one AI in one folder must never share a file:
/// the chat would show the other conversation, and its model and effort.
public enum AISessionMatch {
    /// Whether a file an AI has open can say which conversation is its own: a session's text, or Antigravity's database of one.
    public static func mayBeSession(_ path: String) -> Bool {
        path.hasSuffix(".jsonl") || path.hasSuffix(".json") || (path.hasSuffix(".db") && path.contains("/.gemini/antigravity-cli/conversations/"))
    }

    /// The session a command line resumes, by id: `codex resume <id>`, `grok -r <id>`, `gemini --resume <id>`.
    /// Nil for a new session, or one resumed without an id (`codex resume --last`, a picker).
    public static func resumed(_ ai: AIProvider, arguments: [String]) -> String? {
        func value(after flags: Set<String>) -> String? {
            for (i, word) in arguments.enumerated() {
                if let eq = word.firstIndex(of: "="), flags.contains(String(word[..<eq])) {
                    let v = String(word[word.index(after: eq)...])
                    return v.isEmpty ? nil : v
                }
                if flags.contains(word), i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-") { return arguments[i + 1] }
            }
            return nil
        }
        switch ai {
        case .openai:
            // `resume` is a subcommand; options before it take values (`-c key=value`), so look past those.
            guard let i = arguments.firstIndex(of: "resume") else { return nil }
            var j = i + 1
            while j < arguments.count {
                let word = arguments[j]
                if word == "--last" || word == "--all" { return nil }
                if word.hasPrefix("-") {
                    // `-c x=y`, `-m model`: skip the flag and its value.
                    j += word.contains("=") ? 1 : 2
                    continue
                }
                return word
            }
            return nil
        case .grok: return value(after: ["-r", "--resume", "--session", "-s"])
        case .antigravity: return value(after: ["--conversation", "--resume", "-r"])
        case .google: return value(after: ["--resume", "-r"]).flatMap { ["latest"].contains($0) || Int($0) != nil ? nil : $0 }
        case .claude: return value(after: ["--resume", "-r"])
        }
    }

    /// A command line that resumes a session without naming it (`codex resume --last`, `grok -c`, a picker):
    /// its file is found by being written to. A new session's never is: a file only written to is another's.
    public static func resumesUnnamed(_ ai: AIProvider, arguments: [String]) -> Bool {
        guard resumed(ai, arguments: arguments) == nil else { return false }
        switch ai {
        case .openai: return arguments.contains("resume")
        case .grok: return arguments.contains { ["-r", "--resume", "-c", "--continue"].contains($0) || $0.hasPrefix("--resume=") }
        case .antigravity: return arguments.contains { ["--continue", "-c", "--resume", "-r"].contains($0) || $0.hasPrefix("--resume=") }
        case .google: return arguments.contains { ["--resume", "-r"].contains($0) || $0.hasPrefix("--resume=") }
        case .claude: return false
        }
    }

    /// A process's arguments as a command that starts it again. (`node /…/bin/codex …` is what `codex …` runs:
    /// what comes before the AI's own program is left out.)
    public static func command(_ arguments: [String]) -> String? {
        // (Started again by its name: the folder has its version in it, gone after an update.)
        if let own = arguments.first, own == "antigravity" || AIProvider.isAntigravity(own) { return (["agy"] + arguments.dropFirst()).map(AgentSessionRef.shellQuote).joined(separator: " ") }
        let programs = AIProvider.allCases.flatMap(\.programs)
        guard let own = arguments.prefix(3).firstIndex(where: { programs.contains(($0 as NSString).lastPathComponent.replacingOccurrences(of: ".js", with: "")) }) else { return nil }
        return arguments[own...].map(AgentSessionRef.shellQuote).joined(separator: " ")
    }

    /// When Codex started the session in a rollout file, from its name (`rollout-2026-12-20T18-58-57-<id>.jsonl`,
    /// local time). Codex writes the file only at the first message, so this is the time to go by, not the file's.
    public static func codexStarted(fileName: String, timeZone: TimeZone = .current) -> Date? {
        guard fileName.hasPrefix("rollout-"), fileName.count >= 27 else { return nil }
        let stamp = String(fileName.dropFirst(8).prefix(19)) // 2026-12-20T18-58-57
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return f.date(from: stamp)
    }

    /// The folders a Codex session's file may be in, by its id, which says when it began (a version 7 UUID
    /// starts with its time): that day's, local time, and the ones beside it.
    public static func codexFolders(id: String, timeZone: TimeZone = .current) -> [String] {
        let digits = id.filter { $0 != "-" }
        guard digits.count == 32, digits.dropFirst(12).first == "7", let ms = UInt64(digits.prefix(12), radix: 16) else { return [] }
        let began = Date(timeIntervalSince1970: Double(ms) / 1000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return [0, -1, 1].compactMap { day in
            let c = calendar.dateComponents([.year, .month, .day], from: began.addingTimeInterval(Double(day) * 86_400))
            guard let y = c.year, let m = c.month, let d = c.day, (2020...2100).contains(y) else { return nil }
            return String(format: "%04d/%02d/%02d", y, m, d)
        }
    }

    public struct Candidate: Sendable {
        public var path: String
        /// When its session began: Codex's from the name, else when the file was made.
        public var made: Date
        public var written: Date
        /// Its file says it's about this folder.
        public var mine: Bool
        public init(path: String, made: Date, written: Date, mine: Bool) {
            self.path = path; self.made = made; self.written = written; self.mine = mine
        }
    }

    /// The file of the session started at `start`.
    /// - A resumed one's is the file with its id, whenever it was last written.
    /// - A new one's is a file begun since it started, and not after another new session of the same AI in
    ///   the same folder started (`rivals`, those still without a file): a file begun then is the later one's.
    /// - Else (a session resumed without an id) the newest written to since, in its own folder: `made` false,
    ///   so it's given up when a file of its own turns up.
    /// `followWritten`: it resumed a session without naming it, so a file only written to since may be its own.
    /// Never one another tab resumes by id (`othersResumed`).
    public static func pick(_ candidates: [Candidate], start: Date, resumed: String?, rivals: [Date] = [], strictResume: Bool = true,
                            followWritten: Bool = false, othersResumed: Set<String> = []) -> (path: String, made: Bool)? {
        if let resumed {
            if let own = candidates.filter({ ($0.path as NSString).lastPathComponent.contains(resumed) || $0.path.contains("/\(resumed)/") })
                .max(by: { $0.written < $1.written }) { return (own.path, true) }
            if strictResume { return nil }
        }
        let since = start.addingTimeInterval(-5)
        let recent = candidates.filter { $0.written >= since }
        let mine = recent.filter(\.mine)
        let pool = mine.isEmpty ? recent : mine
        let later = rivals.filter { $0 > start }
        func othersLater(_ c: Candidate) -> Bool { later.contains { $0 <= c.made } }
        let begun = pool.filter { $0.made >= since && !othersLater($0) }
        if let made = begun.min(by: { abs($0.made.timeIntervalSince(start)) < abs($1.made.timeIntervalSince(start)) }) {
            return (made.path, true)
        }
        guard followWritten else { return nil }
        let theirs = { (c: Candidate) in othersResumed.contains { c.path.contains($0) } }
        return mine.filter { !othersLater($0) && !theirs($0) }.max { $0.written < $1.written }.map { ($0.path, false) }
    }
}
