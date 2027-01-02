import Foundation

/// A Claude Code session transcript as turns, for the Reader: your prompt, the work
/// Claude did (narration and tool calls), and its answer. Built line by line from
/// the session JSONL, like `ClaudeUsage`; subagent (sidechain) lines are skipped.
public struct Conversation: Equatable, Sendable, TranscriptReader {
    public struct Turn: Identifiable, Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            /// You typed this (text, or a slash command like "/effort high").
            case prompt(String)
            /// Claude started on its own: a background agent or shell reported back.
            case notice(String)
            /// /compact (or auto-compact) replaced everything before with a summary.
            case compacted
        }

        public let id: Int
        public var kind: Kind
        public var startedAt: Date?
        public var steps: [Step] = []
        /// Set by Claude's `turn_duration` record when the turn ends.
        public var duration: TimeInterval?
        public var endedAt: Date?
        /// `compacted`: Claude Code did it by itself, to make room; you didn't ask for it.
        public var byItself = false
        /// Who wrote the prompt, when it came from another chat (linked chats).
        public var sender: ChatLink.Sender?
        /// Pasted images in the prompt.
        public var images = 0
        /// Where the prompt's images came from, when Claude Code noted it ("[Image: source: …]").
        public var imagePaths: [String] = []
        /// What your message was an answer to, in Claude Code's file. A second message with the same one took
        /// this one's place.
        var after: String?

        /// Text after the last tool call: what Claude answered. Earlier text is narration.
        public var answerStart: Int {
            (steps.lastIndex {
                switch $0 { case .text, .message, .note: false; case .tool, .notice: true }
            }).map { $0 + 1 } ?? 0
        }
        public var work: ArraySlice<Step> { steps[..<answerStart] }
        /// What the AI's app said beside the answer.
        public var notes: [(text: String, isError: Bool)] {
            steps.compactMap { if case .note(let text, let isError) = $0 { (text, isError) } else { nil } }
        }
        /// Messages you sent while Claude worked on this turn.
        public var messages: [String] { messagesWithImages.map(\.text) }
        /// The same, with where each one's images came from.
        public var messagesWithImages: [(text: String, images: [String])] {
            steps.compactMap { if case .message(let m, let images) = $0 { (ChatLink.read(m).text, images) } else { nil } }
        }
        /// Each time Claude stopped to ask you: what it wrote just before, and what you answered. That's part
        /// of the conversation, not a step on the way to the answer.
        public var asked: [Asked] {
            steps.indices.compactMap { i in
                guard case .tool(let call) = steps[i], ["AskUserQuestion", "ExitPlanMode"].contains(call.name) else { return nil }
                var text: [String] = [], at = i - 1
                while at >= 0, case .text(let t) = steps[at] { text.insert(t, at: 0); at -= 1 }
                let asked = Asked(id: call.id, text: text, answers: call.answers)
                return asked.text.isEmpty && asked.answers.isEmpty ? nil : asked
            }
        }
        /// What it wrote right before the steps it waits on now: with a yes to give, that says what it's about.
        public var saidLast: [String] {
            var at = steps.count - 1, waits = false
            while at >= 0, case .tool(let call) = steps[at], call.result == nil {
                if ["AskUserQuestion", "ExitPlanMode"].contains(call.name) { return [] } // `asked` has it
                at -= 1
                waits = true
            }
            guard waits else { return [] }
            var said: [String] = []
            while at >= 0, case .text(let t) = steps[at] { said.insert(t, at: 0); at -= 1 }
            return said
        }
        public var answer: [String] {
            steps[answerStart...].compactMap { if case .text(let t) = $0 { t } else { nil } }
        }
    }

    public struct Asked: Equatable, Sendable, Identifiable {
        public let id: String
        public let text: [String]
        /// Empty while it waits for you.
        public let answers: [Answer]
    }

    public struct Answer: Equatable, Sendable {
        public let question: String
        public let answer: String
    }

    public enum Step: Equatable, Sendable {
        case text(String)
        case tool(ToolCall)
        case notice(String)
        /// A message you sent while Claude worked, which it read mid-turn, with where its
        /// images came from (when known).
        case message(String, images: [String] = [])
        /// What the AI's app itself said, not the AI: a slash command's result, a limit reached, a connection
        /// lost. Shown where it came, as the terminal does.
        case note(String, isError: Bool = false)
    }

    public struct ToolCall: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        /// What goes in the parentheses: a command, a path, a pattern.
        public var summary: String
        /// What Claude says a command is for ("Run the tests").
        public var about: String?
        /// The file it reads or changes, whole.
        public var path: String?
        /// First lines of the result; nil while it runs.
        public var result: String?
        public var isError = false
        /// Edits: lines added and removed, and the diff to show when expanded.
        public var added = 0
        public var removed = 0
        public var diff: [DiffLine] = []
        /// Diff lines past `diffLimit`, not kept.
        public var diffMore = 0
        /// AskUserQuestion: the questions and their options.
        public var questions: [Question] = []
        /// You said no to it: it never ran.
        public var refused: Bool { isError && result?.hasPrefix("The user doesn't want to") == true }
        /// It ran and did what it says. Tests that fail did run, and a question is asked before it's answered.
        public var happened: Bool {
            let kind = ToolKind(name)
            return kind == .question || (result != nil && !refused && (!isError || (kind == .shell && StepWords.runsTests(summary))))
        }
        /// What you answered, from `"question"="answer"` pairs in its result.
        var answers: [Answer] {
            guard let result, !isError else { return [] }
            return questions.compactMap { q in
                guard let at = result.range(of: "\"\(q.text)\"=\"") else { return nil }
                let rest = result[at.upperBound...]
                // Up to the quote that ends it: before the next question, or the end of the list.
                let ends = ["\", \"", "\" ", "\". ", "\"."].compactMap { rest.range(of: $0)?.lowerBound } + [rest.lastIndex(of: "\"")].compactMap { $0 }
                guard let end = ends.min() else { return nil }
                return Answer(question: q.text, answer: String(rest[..<end]))
            }
        }
        /// Started with run_in_background (a shell or agent that outlives the call).
        public var background = false
    }

    /// A diff line as Claude Code shows it: added, removed, or unchanged context, with its
    /// line number in the file (the old file's for removed lines). `gap` separates hunks.
    public struct DiffLine: Equatable, Sendable {
        public enum Kind: Sendable { case added, removed, context, gap }
        public let kind: Kind
        public let text: String
        public var number: Int? = nil
    }

    public struct Question: Equatable, Sendable {
        public let text: String
        public let options: [String]
    }

    public private(set) var turns: [Turn] = []
    /// From `permission-mode` records and prompts: "default", "auto", "plan", "acceptEdits"…
    public private(set) var permissionMode: String?
    private var nextID = 0

    public init() {}

    static let diffLimit = 400
    /// What a turn you stopped ends with.
    static let stopped = "You stopped it"
    /// The turn holding steps that came before any prompt.
    static let earlier = "Earlier"
    static let resultLines = 6

    public static let words = ["\"user\"", "\"assistant\"", "\"system\"", "\"queued_command\"", "\"permission-mode\""].map { Array($0.utf8) }

    /// `ingest(line:)` for a line read from a file: turns it starts are numbered by where it
    /// is in the file, so a turn keeps its id however much of the file was read.
    mutating func ingest(line: UnsafeRawBufferPointer, at offset: UInt64) {
        nextID = max(nextID, Int(offset))
        ingest(line: line)
    }

    /// Replaces the turns kept (a window on a long transcript, see `TranscriptWindow`).
    public mutating func setTurns(_ kept: [Turn]) { turns = kept; announced = [:] }
    public mutating func setPermissionMode(_ mode: String) { permissionMode = mode }

    public mutating func ingest(_ obj: [String: Any]) {
        guard let type = obj["type"] as? String else { return }
        if type == "permission-mode" { permissionMode = obj["permissionMode"] as? String ?? permissionMode; return }
        guard obj["isSidechain"] as? Bool != true else { return }
        let time = (obj["timestamp"] as? String).flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }
        switch type {
        case "user":
            if let mode = obj["permissionMode"] as? String { permissionMode = mode }
            guard let message = obj["message"] as? [String: Any] else { return }
            user(message["content"], obj: obj, time: time)
        case "assistant":
            if ClaudeAccountStatus.isSignedOutError(obj) { append(.text(ClaudeAccountStatus.signedOutText), time: time); return }
            guard let message = obj["message"] as? [String: Any] else { return }
            if obj["isApiErrorMessage"] as? Bool == true {
                // The app's words, not Claude's.
                let text = Self.text(of: message["content"] as? [[String: Any]] ?? []).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { append(.note(text, isError: true), time: time) }
                return
            }
            for block in message["content"] as? [[String: Any]] ?? [] {
                switch block["type"] as? String {
                case "text":
                    if let t = (block["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                        append(.text(t), time: time)
                    }
                case "tool_use":
                    guard let id = block["id"] as? String, let name = block["name"] as? String else { continue }
                    append(.tool(Self.toolCall(id: id, name: name, input: block["input"] as? [String: Any] ?? [:])), time: time)
                default:
                    break
                }
            }
        case "system":
            switch obj["subtype"] as? String {
            case "turn_duration":
                // Of a message that's in the field again: not of the turn before it.
                guard !turns.isEmpty, takenBack == nil else { return }
                turns[turns.count - 1].duration = (obj["durationMs"] as? Double).map { $0 / 1000 }
                turns[turns.count - 1].endedAt = time
            case "compact_boundary":
                startTurn(.compacted, time: time)
                turns[turns.count - 1].byItself = (obj["compactMetadata"] as? [String: Any])?["trigger"] as? String == "auto"
            // The three that only another AI's mirror has (`AIMirror`).
            case "own_turn":
                startTurn(.notice(obj["content"] as? String ?? ""), time: time)
            case "taken_back":
                if takenBack == nil { takeBackLast() }
            case "prompt_more":
                if let more = obj["content"] as? String, case .prompt(let text)? = turns.last?.kind, turns.last?.steps.isEmpty == true {
                    let whole = ChatLink.read(text + "\n" + more)
                    turns[turns.count - 1].kind = .prompt(whole.text)
                    turns[turns.count - 1].sender = turns[turns.count - 1].sender ?? whole.sender
                }
            case "local_command":
                if let text = obj["content"] as? String { command(text, time: time) }
            case "informational", "away_summary":
                // That it made room while you were away is its own housekeeping.
                if obj["isMeta"] as? Bool != true, let text = (obj["content"] as? String).map(Self.plainOutput), !text.isEmpty, !text.hasPrefix("Compacted while idle"),
                   // Another AI's says it on its screen and in its file.
                   turns.last?.notes.contains(where: { $0.text == text }) != true {
                    append(.note(text, isError: obj["level"] as? String == "error"), time: time)
                }
            case "api_error":
                let tries = (obj["retryAttempt"] as? Int).flatMap { n in (obj["maxRetries"] as? Int).map { " (try \(n) of \($0))" } } ?? ""
                retrying(Self.retryNote + tries, time: time)
            default:
                break
            }
        case "attachment":
            // A background task that finished while Claude was busy, delivered afterwards.
            // A prompt with images comes as content blocks rather than a string.
            if let a = obj["attachment"] as? [String: Any], a["type"] as? String == "queued_command",
               let text = (a["prompt"] as? String) ?? (a["prompt"] as? [[String: Any]]).map(Self.text(of:)) {
                switch a["commandMode"] as? String {
                case "task-notification": notifications(text, midTurn: true, time: time)
                case "prompt":
                    let origin = a["origin"] as? [String: Any]
                    if Self.isFromAnotherClaude(origin, text) { report(origin, text, midTurn: true, time: time) }
                    else if a["isMeta"] as? Bool != true || origin?["kind"] as? String == "human" { append(.message(Self.unwrapPastes(text)), time: time) }
                default: break
                }
            }
        default:
            break
        }
    }

    private mutating func user(_ content: Any?, obj: [String: Any], time: Date?) {
        // Tool results fill in their calls.
        if let blocks = content as? [[String: Any]], blocks.contains(where: { $0["type"] as? String == "tool_result" }) {
            for block in blocks where block["type"] as? String == "tool_result" {
                guard let id = block["tool_use_id"] as? String else { continue }
                setResult(id, text: SubagentActivity.text(of: block["content"]), isError: block["is_error"] as? Bool == true,
                          edit: obj["toolUseResult"] as? [String: Any])
            }
            return
        }
        if obj["isMeta"] as? Bool == true {
            let origin = obj["origin"] as? [String: Any], text = (content as? String) ?? Self.text(of: content as? [[String: Any]] ?? [])
            if Self.isFromAnotherClaude(origin, text) { report(origin, text, midTurn: false, time: time) } else { imageSources(content) }
            return
        }
        guard obj["isCompactSummary"] as? Bool != true else { return }
        let blocks = content as? [[String: Any]] ?? []
        let text = (content as? String) ?? Self.text(of: blocks)
        let images = blocks.filter { $0["type"] as? String == "image" }.count
        let t = Self.unwrapPastes(text).trimmingCharacters(in: .whitespacesAndNewlines)
        let typed = Self.isTyped(obj)
        if !typed, t.contains("<task-notification>") { notifications(t, midTurn: false, time: time); return }
        if case let origin = obj["origin"] as? [String: Any], Self.isFromAnotherClaude(origin, t) { report(origin, t, midTurn: false, time: time); return }
        if !typed, t.hasPrefix("[Request interrupted") {
            if takenBack == nil { append(.notice(Self.stopped), time: time) }
            return
        }
        if !typed, command(t, time: time) { return }
        // Hook messages, reminders: not something you typed.
        guard typed || !t.hasPrefix("<") else { return }
        guard !t.isEmpty || images > 0 else { return }
        let after = obj["parentUuid"] as? String
        // You stopped the one before, unanswered, and wrote it again.
        if let after, let last = turns.last, last.after == after { takeBackLast() }
        let message = ChatLink.read(t)
        startTurn(.prompt(message.text), time: time)
        turns[turns.count - 1].sender = message.sender
        turns[turns.count - 1].images = images
        turns[turns.count - 1].after = after
    }

    /// Written by you, says its app: also when it begins like one of the app's own tags ("<div> is too wide").
    static func isTyped(_ obj: [String: Any]) -> Bool {
        (obj["origin"] as? [String: Any])?["kind"] as? String == "human" && ["typed", "queued"].contains(obj["promptSource"] as? String)
    }

    /// Your last message, stopped before any answer: it's in the message field again, not in the conversation.
    mutating func takeBackLast() {
        guard let last = turns.last, case .prompt = last.kind, last.steps.allSatisfy({ $0 == .notice(Self.stopped) }) else { return }
        takenBack = turns.removeLast()
    }
    /// The one taken back last, until your next: what its app still says of it isn't about the turn before.
    private var takenBack: Turn?

    /// A slash command, a shell command ("! ls") or what either printed, which Claude Code logs in tags.
    @discardableResult
    private mutating func command(_ text: String, time: Date?) -> Bool {
        if let name = Self.tag("command-name", in: text) {
            if name == "/focus" { return true } // Shannon's own doing, in older versions
            let args = Self.tag("command-args", in: text) ?? ""
            startTurn(.prompt(args.isEmpty ? name : "\(name) \(args)"), time: time)
            return true
        }
        if let run = Self.tag("bash-input", in: text) {
            startTurn(.prompt("! " + run), time: time)
            return true
        }
        var known = false
        for (name, isError) in [("local-command-stdout", false), ("local-command-stderr", true), ("bash-stdout", false), ("bash-stderr", true)] {
            guard let output = Self.tag(name, in: text).map(Self.plainOutput) else { continue }
            known = true
            if !output.isEmpty, !output.hasPrefix("Focus view ") { append(.note(output, isError: isError), time: time) }
        }
        return known
    }

    static let retryNote = "Claude can’t be reached. Trying again"

    /// Each try takes the place of the one before; none is left once an answer comes.
    private mutating func retrying(_ text: String, time: Date?) {
        dropRetry()
        append(.note(text, isError: true), time: time)
    }

    private mutating func dropRetry() {
        guard let t = turns.indices.last, case .note(let last, _) = turns[t].steps.last, last.hasPrefix(Self.retryNote) else { return }
        turns[t].steps.removeLast()
    }

    /// What a command printed, without the terminal's colors and with its lines kept.
    static func plainOutput(_ text: String) -> String {
        text.replacing(/\u{1B}\[[0-9;?]*[A-Za-z]/, with: "").replacingOccurrences(of: "\u{A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func text(of blocks: [[String: Any]]) -> String {
        blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
    }

    /// Claude Code follows a message with images by a line naming where each came from:
    /// "[Image: source: /path/to/file.png]". They go with that message: the last turn's
    /// prompt, or the last message sent mid-turn.
    private mutating func imageSources(_ content: Any?) {
        let text = (content as? String) ?? Self.text(of: content as? [[String: Any]] ?? [])
        let paths = text.components(separatedBy: "[Image: source: ").dropFirst().compactMap { chunk -> String? in
            guard let end = chunk.range(of: "]", options: .backwards) ?? chunk.range(of: "]") else { return nil }
            let path = String(chunk[..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? nil : path
        }
        guard !paths.isEmpty, let t = turns.indices.last else { return }
        if let s = turns[t].steps.indices.last, case .message(let m, let known) = turns[t].steps[s] {
            turns[t].steps[s] = .message(m, images: known + paths)
        } else if case .prompt = turns[t].kind, turns[t].steps.isEmpty {
            turns[t].imagePaths += paths
        }
    }

    /// Background tasks that ended, a line each.
    private mutating func notifications(_ text: String, midTurn: Bool, time: Date?) {
        for chunk in text.components(separatedBy: "<task-notification>").dropFirst() {
            let summary = (Self.tag("summary", in: chunk) ?? "").replacingOccurrences(of: "&amp;", with: "&"), id = Self.tag("task-id", in: chunk)
            let line = QuietChat.words(for: summary, about: Self.tag("tool-use-id", in: chunk).flatMap(call)?.about)
            // Its report came first: the same line, in Claude Code's words.
            if let id, let at = announced[id], turns.indices.contains(at.turn) {
                if let step = at.step { turns[at.turn].steps[step] = .notice(line) } else { turns[at.turn].kind = .notice(line) }
            } else {
                announce(line, about: id, midTurn: midTurn, time: time)
            }
        }
    }

    /// A step still known, among the latest turns.
    private func call(_ id: String) -> ToolCall? {
        for turn in turns.suffix(12).reversed() {
            for case .tool(let call) in turn.steps.reversed() where call.id == id { return call }
        }
        return nil
    }

    /// Written by another Claude, an agent this one started or another chat, and not by you, though it comes in
    /// your place.
    static func isFromAnotherClaude(_ origin: [String: Any]?, _ text: String) -> Bool {
        if let kind = origin?["kind"] as? String { return kind == "peer" }
        return ["<agent-message ", "<teammate-message ", "<cross-session-message "].contains { text.hasPrefix($0) }
    }

    /// What another Claude wrote is for this one, which tells you what matters in it: you get a line saying that it came.
    private mutating func report(_ origin: [String: Any]?, _ text: String, midTurn: Bool, time: Date?) {
        let from = origin?["senderTaskId"] as? String ?? origin?["from"] as? String ?? Self.attribute("from", in: text)
        if origin?["handback"] as? Bool == true || text.contains("\n[Subagent hand-back]") {
            if let from, announced[from] != nil { return }
            let name = from.flatMap { agents[$0] }
            return announce(name.map { "Agent \"\($0)\" finished" } ?? "An agent finished", about: from, midTurn: midTurn, time: time)
        }
        let name = origin?["name"] as? String ?? Self.attribute("from-name", in: text) ?? Self.attribute("teammate_id", in: text)
        announce(name.map { "Message from “\($0)”" } ?? "Message from another chat", about: nil, midTurn: midTurn, time: time)
    }

    /// A line for something that came by itself. While Claude works it's one of its steps: what it wrote before
    /// isn't its answer. Otherwise it's what woke it, with any others that came along.
    private mutating func announce(_ line: String, about id: String?, midTurn: Bool, time: Date?) {
        let before = announced
        var isStep = midTurn
        if let last = turns.last, case .notice(let text) = last.kind, text != Self.earlier, last.steps.isEmpty { isStep = false }
        if isStep { append(.notice(line), time: time) } else { startTurn(.notice(line), time: time) }
        announced = before
        if let id { announced[id] = Announced(turn: turns.count - 1, step: isStep ? turns[turns.count - 1].steps.count - 1 : nil) }
    }

    private struct Announced: Equatable, Sendable { let turn: Int, step: Int? }
    /// Where the lines since Claude last did something are, by the agent or task they're about: an agent that ends
    /// is told twice, by its report and by Claude Code, and gets one.
    private var announced: [String: Announced] = [:]
    /// The agents it started, by their id: what each was for.
    private var agents: [String: String] = [:]

    private static func attribute(_ name: String, in text: String) -> String? {
        guard let tag = text.firstIndex(of: "<"), let end = text[tag...].firstIndex(of: ">"),
              let open = text.range(of: " \(name)=\"", range: tag..<end),
              let close = text[open.upperBound..<end].firstIndex(of: "\"") else { return nil }
        return String(text[open.upperBound..<close])
    }

    private mutating func startTurn(_ kind: Turn.Kind, time: Date?) {
        announced = [:]
        takenBack = nil
        turns.append(Turn(id: nextID, kind: kind, startedAt: time))
        nextID += 1
    }

    /// Steps before any prompt (a resumed session's first reply) get a turn of their own.
    private mutating func append(_ step: Step, time: Date?) {
        dropRetry()
        if let back = takenBack {
            // It's answered after all.
            switch step {
            case .text, .tool: turns.append(back); takenBack = nil
            default: break
            }
        }
        if turns.isEmpty { startTurn(.notice(Self.earlier), time: time) }
        announced = [:]
        turns[turns.count - 1].steps.append(step)
    }

    private mutating func setResult(_ id: String, text: String, isError: Bool, edit: [String: Any]? = nil) {
        // Results arrive right after their call: search from the end.
        for t in turns.indices.reversed() {
            for s in turns[t].steps.indices.reversed() {
                guard case .tool(var call) = turns[t].steps[s], call.id == id else { continue }
                if let agent = edit?["agentId"] as? String, ToolKind(call.name) == .agent, call.name != "SendMessage" { agents[agent] = call.summary }
                call.result = SubagentActivity.firstLines(text)
                call.isError = isError
                if let edit { Self.applyPatch(&call, edit) }
                turns[t].steps[s] = .tool(call)
                return
            }
            if turns.count - t > 3 { return }
        }
    }

    static func toolCall(id: String, name: String, input: [String: Any]) -> ToolCall {
        var call = ToolCall(id: id, name: name, summary: SubagentActivity.summary(name, input))
        call.background = input["run_in_background"] as? Bool == true
        if ToolKind(name) == .shell { call.about = input["description"] as? String }
        call.path = input["file_path"] as? String ?? input["notebook_path"] as? String
        func lines(_ s: Any?) -> [String] {
            guard let s = s as? String, !s.isEmpty else { return [] }
            return s.components(separatedBy: "\n")
        }
        switch name {
        case "Edit":
            addDiff(&call, old: lines(input["old_string"]), new: lines(input["new_string"]))
        case "MultiEdit":
            for edit in input["edits"] as? [[String: Any]] ?? [] {
                addDiff(&call, old: lines(edit["old_string"]), new: lines(edit["new_string"]))
            }
        case "Write":
            var new = lines(input["content"])
            if new.last == "" { new.removeLast() }
            call.added = new.count
            for (i, l) in new.prefix(diffLimit).enumerated() { call.diff.append(DiffLine(kind: .added, text: l, number: i + 1)) }
            call.diffMore = max(0, new.count - diffLimit)
        case "mcp__atlast__chat_ask":
            call.summary = input["to"] as? String ?? ""
        case "AskUserQuestion":
            call.questions = (input["questions"] as? [[String: Any]] ?? []).map { q in
                Question(text: q["question"] as? String ?? "",
                         options: (q["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String })
            }
        default:
            break
        }
        // Another AI's edit (AIMirror) comes with its lines.
        if input["structuredPatch"] != nil { applyPatch(&call, input) }
        return call
    }

    /// Counts every line, but keeps only the first `diffLimit` for display.
    private static func addDiff(_ call: inout ToolCall, old: [String], new: [String]) {
        call.removed += old.count
        call.added += new.count
        for l in old { keep(&call, DiffLine(kind: .removed, text: l)) }
        for l in new { keep(&call, DiffLine(kind: .added, text: l)) }
    }

    private static func keep(_ call: inout ToolCall, _ line: DiffLine) {
        if call.diff.count < diffLimit { call.diff.append(line) } else if line.kind != .gap { call.diffMore += 1 }
    }

    /// The edit's result carries the patch Claude Code shows: hunks with line numbers and
    /// context. It replaces the diff guessed from the call (a Write over a file isn't all new).
    static func applyPatch(_ call: inout ToolCall, _ result: [String: Any]) {
        guard let hunks = result["structuredPatch"] as? [[String: Any]], !hunks.isEmpty else { return }
        call.diff = []
        call.diffMore = 0
        call.added = 0
        call.removed = 0
        for (h, hunk) in hunks.enumerated() {
            if h > 0 { keep(&call, DiffLine(kind: .gap, text: "")) }
            // A patch that isn't made yet doesn't say which lines they'll be.
            let numbered = hunk["newStart"] != nil
            var old = hunk["oldStart"] as? Int ?? 1, new = hunk["newStart"] as? Int ?? 1
            for raw in hunk["lines"] as? [String] ?? [] {
                let text = String(raw.dropFirst())
                switch raw.first {
                case "+": keep(&call, DiffLine(kind: .added, text: text, number: numbered ? new : nil)); new += 1; call.added += 1
                case "-": keep(&call, DiffLine(kind: .removed, text: text, number: numbered ? old : nil)); old += 1; call.removed += 1
                case " ": keep(&call, DiffLine(kind: .context, text: text, number: numbered ? new : nil)); old += 1; new += 1
                default: break // "\ No newline at end of file"
                }
            }
        }
    }

    private static let pasteTag = try! NSRegularExpression(pattern: #"</?pasted_content[^>]*>"#)

    /// Claude Code wraps pasted text (and every bracketed paste, so whatever Shannon
    /// sends) in `<pasted_content id=…>` tags: it's still something you sent.
    /// The text without Claude Code's "[Image #1]" markers, for showing it where the images
    /// are previewed, or not shown at all. An image alone reads "Image".
    public static func withoutImageMarkers(_ text: String) -> String {
        let t = text.replacingOccurrences(of: #"\[Image #\d+\]\s?"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty && !text.isEmpty ? "Image" : t
    }

    public static func unwrapPastes(_ text: String) -> String {
        guard text.contains("pasted_content") else { return text }
        return pasteTag.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length),
                                                 withTemplate: "")
    }

    static func tag(_ name: String, in text: String) -> String? {
        guard let open = text.range(of: "<\(name)>"),
              let close = text.range(of: "</\(name)>", range: open.upperBound..<text.endIndex) else { return nil }
        return String(text[open.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// What a tool does, for the words its steps are told in (`StepWords`).
public enum ToolKind: Sendable {
    case shell, edit, read, web, agent, question, browser
    /// Another chat, linked with this one.
    case chat
    case other

    public init(_ name: String) {
        switch name {
        case "Bash", "BashOutput", "KillShell", "KillBash", "PowerShell", "Monitor": self = .shell
        case "Edit", "MultiEdit", "Write", "NotebookEdit": self = .edit
        case "Read", "Grep", "Glob", "LS", "NotebookRead": self = .read
        case "WebFetch", "WebSearch": self = .web
        case "Agent", "Task", "SendMessage", "Workflow": self = .agent
        case "AskUserQuestion": self = .question
        default: self = name.hasPrefix("mcp__atlast__chat") ? .chat : name.hasPrefix("mcp__atlast__") ? .browser : .other
        }
    }
}
