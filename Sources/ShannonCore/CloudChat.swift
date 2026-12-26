import Foundation

/// A chat that runs on its AI's own computers instead of this Mac.
public struct CloudChat: Codable, Hashable, Sendable {
    /// Names its files here; the AI has its own id for it.
    public let id: UUID
    public let ai: AIProvider

    public init(id: UUID = UUID(), ai: AIProvider) { self.id = id; self.ai = ai }

    /// The AIs whose app can start one: `claude --cloud`, `codex exec --cloud`.
    public static let ais: Set<AIProvider> = [.claude, .openai]

    /// The arguments that send a message. ChatGPT's app answers here, as JSON lines. Claude's says only that it
    /// has the message: its answers are on claude.ai, and it starts a chat in a real terminal alone.
    public static func arguments(_ ai: AIProvider, message: String, images: [String] = [], session: String?) -> [String] {
        // Never taken for an option.
        let words = message.hasPrefix("-") ? " " + message : message
        switch ai {
        case .openai:
            return ["exec"] + (session == nil ? [] : ["resume"]) + ["--cloud", "--json"] + images.map { "--image=" + $0 } + [session, words].compactMap { $0 }
        default:
            guard let session else { return ["--cloud", words] }
            return ["-p", words, "--cloud", session, "--output-format", "json"]
        }
    }

    /// What `claude --cloud` printed once it started a chat.
    public struct Started: Equatable, Sendable {
        public var session: String
        public var title: String?
        /// What it says about the project's copy there: not on GitHub, a branch that isn't.
        public var note: String?

        public init(session: String, title: String? = nil, note: String? = nil) { self.session = session; self.title = title; self.note = note }
    }

    public static func started(_ printed: String) -> Started? {
        let lines = plain(printed).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        func after(_ mark: String) -> (Int, String)? {
            lines.indices.lazy.compactMap { i in lines[i].range(of: mark).map { (i, String(lines[i][$0.upperBound...]).trimmingCharacters(in: .whitespaces)) } }.first
        }
        guard let (last, id) = after("claude --teleport "), let session = id.split(separator: " ").first.map(String.init), isSession(session) else { return nil }
        let note = lines[(last + 1)...].joined(separator: " ")
        return Started(session: session, title: after("Created cloud session:")?.1, note: note.isEmpty ? nil : note)
    }

    /// An id as Claude makes them, and nothing a shell or an address could trip on.
    static func isSession(_ id: String) -> Bool {
        id.hasPrefix("session_") && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    /// Claude's app wants to know first whether you trust the folder.
    public static func asksTrust(_ printed: String) -> Bool { plain(printed).filter { !$0.isWhitespace }.contains("Itrustthisfolder") }

    /// Why a message didn't go, from what the app printed, in words of ours where they're better.
    public static func reason(_ ai: AIProvider, printed: String) -> String {
        let text = plain(printed).trimmingCharacters(in: .whitespacesAndNewlines)
        if ["unexpected argument '--cloud'", "unknown option '--cloud'"].contains(where: text.contains) {
            return "The \(ai.appName) on this Mac is too old for the cloud. Update it, then send again."
        }
        let last = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty && !$0.hasPrefix("Reading additional input") }
        guard var last else { return "\(ai.appName) didn’t say why." }
        if last.hasPrefix("Error: ") { last.removeFirst(7) }
        return String(last.prefix(300))
    }

    /// Text without a terminal's colors and moves.
    static func plain(_ text: String) -> String {
        text.replacing(#/\u{1B}\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\)/#, with: "")
            .replacing(#/\u{1B}\[[0-9;?<>=]*[ -\/]*[@-~]/#, with: "")
            .replacing(#/\u{1B}[()][A-Za-z0-9]|\u{1B}[=>78]/#, with: "")
            .replacing("\r\n", with: "\n").replacing("\r", with: "\n")
            .filter { $0 == "\n" || $0 == "\t" || !$0.unicodeScalars.allSatisfy { $0.value < 32 || $0.value == 127 } }
    }

    /// What the cloud has of a project: its copy on GitHub, or nothing.
    public enum Copy: Equatable, Sendable {
        case none
        /// `ahead`: changes here that GitHub doesn't have.
        case github(String, ahead: Bool)

        /// `remote`, `status` and `unpushed` as git prints them.
        public static func of(remote: String?, status: String?, unpushed: String?) -> Copy {
            guard let repo = remote.flatMap(PullRequest.repo(fromRemote:)) else { return .none }
            let blank = { (s: String?) in s?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true }
            return .github(repo, ahead: !blank(status) || !blank(unpushed))
        }

        public var words: String {
            switch self {
            case .none: "This folder isn’t on GitHub, so the cloud has none of its files."
            case .github(let repo, false): "Works on a copy of \(repo) from GitHub."
            case .github(let repo, true): "Works on a copy of \(repo) from GitHub, without the changes you haven’t pushed."
            }
        }
    }
}

/// One cloud chat's file: what you sent, and what the AI's app printed, line by line. It's all there is to know
/// about the chat, so reading it again from the start gives the same conversation. `lines(from:)` returns it as
/// Claude Code writes its own, for Chat.
///
/// Shannon's own lines have a `shannon` key: `sent` (a message handed to the app), `taken` (Claude has it),
/// `end` (the app has quit, or was found gone).
public struct CloudLog: Sendable {
    public struct Unsent: Equatable, Sendable { public var text: String; public var reason: String }

    public let ai: AIProvider
    /// The AI's id for the chat, once it has one.
    public private(set) var session: String?
    public private(set) var title: String?
    public private(set) var note: String?
    public private(set) var firstPrompt: String?
    public private(set) var lastPrompt: String?
    /// The app is at work on a message.
    public private(set) var running = false
    /// The last message, when it didn't go.
    public private(set) var unsent: Unsent?

    /// Handed over, and the AI hasn't shown it has it.
    private var waiting: String?
    private var sentAt: Date?
    private var mirror: AIMirror
    private var turn = 0
    private var lastError: String?
    private var open: Set<String> = []
    /// When its last dated line was: the app's own lines have no date, and read again they're from then.
    private var lastAt: Date?

    public init(ai: AIProvider) { self.ai = ai; mirror = AIMirror(ai: ai) }

    // MARK: Shannon's lines

    public static func sent(_ text: String, at: Date) -> String { line("sent", at, ["text": text]) }
    public static func taken(_ started: CloudChat.Started, at: Date) -> String {
        line("taken", at, ["session": started.session, "title": started.title, "note": started.note])
    }
    /// `reason`: why it stopped, when it went wrong. `stopped`: you did it.
    public static func ended(_ reason: String?, stopped: Bool = false, at: Date) -> String { line("end", at, ["reason": reason, "stopped": stopped ? "yes" : nil]) }

    private static func line(_ kind: String, _ at: Date, _ rest: [String: String?]) -> String {
        AIMirror.json(rest.compactMapValues { $0 }.merging(["shannon": kind, "at": AIMirror.iso(at)]) { a, _ in a })
    }

    // MARK: Reading

    /// When one of Shannon's lines is from.
    public static func date(of line: String) -> Date? {
        guard line.contains(#""shannon":"#), let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], obj["shannon"] != nil else { return nil }
        return AIMirror.date(obj["at"])
    }

    /// `now` nil: a line from before, read again.
    public mutating func lines(from line: String, now: Date?) -> [String] {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return [] }
        let at = AIMirror.date(obj["at"]) ?? now ?? lastAt ?? Date()
        lastAt = at
        switch obj["shannon"] as? String {
        case "sent":
            waiting = obj["text"] as? String
            sentAt = at
            running = true
            unsent = nil
            lastError = nil
            turn += 1
            open = []
            return []
        case "taken":
            session = obj["session"] as? String ?? session
            title = obj["title"] as? String ?? title
            note = obj["note"] as? String ?? note
            return take(at)
        case "end": return end(obj["reason"] as? String, stopped: obj["stopped"] != nil, at)
        case .some: return []
        case nil: return event(obj, at)
        }
    }

    /// The AI has the message: it's in the conversation.
    private mutating func take(_ at: Date) -> [String] {
        guard let text = waiting else { return [] }
        waiting = nil
        lastPrompt = text
        if firstPrompt == nil { firstPrompt = text }
        let lines = mirror.prompt(text, at: sentAt ?? at)
        // How long Claude took with the one before isn't known here.
        return ai == .claude ? lines.suffix(1) : lines
    }

    private mutating func end(_ reason: String?, stopped: Bool, _ at: Date) -> [String] {
        running = false
        if let text = waiting {
            waiting = nil
            unsent = Unsent(text: text, reason: stopped ? "You stopped it." : lastError ?? reason ?? "\(ai.appName) didn’t say why.")
            return []
        }
        // Claude's answers aren't here, so neither is the end of its turn.
        guard ai != .claude, mirror.turnOpen else { return [] }
        var lines: [String] = []
        if !stopped {
            lines.append(note(lastError ?? "The connection to the cloud ended before the answer did. \(ai.name) may still be working there: ask it how far it is.", at))
        }
        return lines + mirror.endTurn(at: at)
    }

    private func note(_ text: String, _ at: Date) -> String {
        AIMirror.json(["type": "assistant", "isApiErrorMessage": true, "timestamp": AIMirror.iso(at),
                       "message": ["id": "note-\(turn)", "role": "assistant", "content": [["type": "text", "text": text]]]])
    }

    /// One of `codex exec --json`'s.
    private mutating func event(_ obj: [String: Any], _ at: Date) -> [String] {
        switch obj["type"] as? String {
        case "thread.started":
            session = obj["thread_id"] as? String ?? session
            return []
        case "turn.started": return take(at)
        case "turn.completed":
            var lines = take(at)
            if let used = obj["usage"] as? [String: Any], let input = used["input_tokens"] as? Int, input > 0 {
                lines += mirror.usage(input: input, cached: used["cached_input_tokens"] as? Int ?? 0, output: used["output_tokens"] as? Int ?? 0, at: at)
            }
            return lines + mirror.endTurn(at: at)
        case "turn.failed":
            lastError = (obj["error"] as? [String: Any])?["message"] as? String ?? lastError
            return []
        case "error":
            lastError = obj["message"] as? String ?? lastError
            return []
        case "item.started", "item.completed":
            guard let item = obj["item"] as? [String: Any] else { return [] }
            return take(at) + self.item(item, done: obj["type"] as? String == "item.completed", at)
        default: return []
        }
    }

    private mutating func item(_ item: [String: Any], done: Bool, _ at: Date) -> [String] {
        // Its ids start again with every message.
        let id = "cloud-\(turn)-\(item["id"] as? String ?? "")"
        func text(_ key: String) -> String { item[key] as? String ?? "" }
        let failed = ["failed", "declined"].contains(text("status"))
        switch item["type"] as? String {
        case "agent_message": return done ? mirror.text(text("text"), at: at) : []
        case "command_execution":
            return step(id, "Bash", ["command": Self.script(text("command"))], text("aggregated_output"), failed, done, at)
        case "file_change":
            let changes = item["changes"] as? [[String: Any]] ?? []
            guard done else { return [] }
            return changes.enumerated().flatMap { i, change in
                step("\(id)-\(i)", "Edit", ["file_path": change["path"] as? String ?? "files"], "", failed, true, at)
            }
        case "web_search": return done ? step(id, "WebSearch", ["query": text("query")], "", false, true, at) : []
        case "mcp_tool_call":
            let error = (item["error"] as? [String: Any])?["message"] as? String
            return step(id, text("tool"), item["arguments"] as? [String: Any] ?? [:], error ?? "", failed, done, at)
        case "error": return done && !text("message").isEmpty && text("severity") != "warning" ? [note(text("message"), at)] : []
        default: return []
        }
    }

    private mutating func step(_ id: String, _ name: String, _ input: [String: Any], _ output: String, _ failed: Bool, _ done: Bool, _ at: Date) -> [String] {
        var lines = open.insert(id).inserted ? mirror.tool(id: id, name: name, input: input, at: at) : []
        if done { lines += mirror.result(id: id, output: String(output.suffix(20_000)), isError: failed, at: at) }
        return lines
    }

    /// `/bin/bash -lc 'ls -la'` as what was run.
    static func script(_ command: String) -> String {
        guard let match = command.wholeMatch(of: #/(?:\S*\/)?(?:bash|zsh|sh) -l?c (.+)/#.dotMatchesNewlines()) else { return command }
        let script = String(match.output.1)
        guard script.count > 1, let quote = script.first, quote == "'" || quote == "\"", script.last == quote else { return script }
        return String(script.dropFirst().dropLast()).replacing(#"'\''"#, with: "'")
    }
}
