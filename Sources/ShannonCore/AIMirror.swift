import Foundation

/// Another AI's session, written the way Claude Code writes its own: Shannon's Chat reads Claude Code's
/// transcripts, so every other AI's session file is turned into one (a mirror kept beside it), and Chat,
/// the sidebar, notifications and the usage meter work the same for all of them.
///
/// Each app writes its own format: Codex a JSONL "rollout", Grok the ACP updates it sends its UI, Gemini a
/// JSON file it rewrites. `AIMirror` takes them line by line (Gemini's messages one by one) and returns the
/// Claude Code lines that say the same: your prompt, the AI's text, each tool call and its result, and where
/// a turn ends.
public struct AIMirror: Sendable {
    public let ai: AIProvider
    /// The model the session answers with, as its app last said.
    public private(set) var model: String?
    public private(set) var effort: String?
    /// What it may do without asking (`AIProvider.permissions`), as its file last said.
    public private(set) var permission: String?
    /// A turn is going: you sent a message and the AI hasn't finished.
    public private(set) var turnOpen = false
    /// When the session file last said something.
    public internal(set) var lastActivity: Date?
    /// The session's id, from its file.
    public internal(set) var sessionID: String?
    /// For an app whose file doesn't say which conversation it is.
    public mutating func named(session id: String) { sessionID = id }
    public private(set) var cwd: String?
    /// How much of your plan is used, as its app last heard (ChatGPT).
    public private(set) var plan: PlanUsage?

    /// Answer text that came in pieces (Grok's chunks), written out as one once something else comes.
    private var pendingText = ""
    private var pendingThought = ""
    private var turnStart: Date?
    private var count = 0
    /// Tool calls started and not yet given a result, by id.
    private var openTools: Set<String> = []
    /// What of Gemini's messages is written already: "u"/"t"/"k"/"e" + message id, "c"/"r" + tool call id.
    var geminiDone: Set<String> = []
    /// Gemini's messages so far, by id, in order (each the last line written for it).
    var geminiOrder: [String] = []
    var geminiJSON: [String: String] = [:]
    /// The whole list was replaced: all of it is looked at with the next line.
    private var geminiReplaced = false

    /// Something came since your message: a step, words of its answer.
    private var workedOn = false
    /// What it said since its last step: its answer, if the turn ends here.
    private var said: String?
    /// Its app marked that as the turn's answer.
    private var saidFinal = false
    /// Its app marked that as words on the way to the answer. (Older ones mark nothing.)
    private var isNarrating = false
    /// Your message came at the very end of a turn in the file: the next one is its own.
    private var askedAhead = false
    /// Its file says where its turns begin and end (Codex), and one has begun.
    private var taskOpen = false
    private var taskStart: Date?
    /// A turn its file began and nobody wrote for, so far: what it goes on about. It gets a turn of its own with
    /// its first step, which would otherwise go to the turn before and fold its answer in among the steps.
    var ownTurn: String?
    /// All that turn did so far was sum up what came before.
    private var summedUp = false
    /// Your messages in this turn, each time its file has one: twice, once for the AI and once for the app.
    private var forAI: [String: Int] = [:], forApp: [String: Int] = [:]
    /// Which message Grok's last piece was of, when it was a piece of one.
    private var grokPiece: Int??

    /// What Codex asked in a call that has no answer yet, by the call's id.
    /// The edits a call going on said it would make (AIEdits).
    var foreseen: [(call: String, id: String, path: String, isPatch: Bool)] = []
    private var codexAsked: [String: [(id: String, text: String)]] = [:]
    /// The same for Antigravity, by the number its answer will have; and what last went wrong, until it gets further.
    var antigravityAsked: [Int: [String]] = [:]
    var antigravityProblem: String?

    public init(ai: AIProvider) { self.ai = ai }

    // MARK: Writing Claude Code lines

    static func iso(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }

    static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    mutating func prompt(_ text: String, images: [String] = [], at time: Date) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var lines = flush(at: time)
        if turnOpen { lines += endTurn(at: time) }
        begin(at: time)
        // Marked as Claude Code marks what you typed: it may begin like one of an app's own tags.
        lines.append(Self.json(["type": "user", "timestamp": Self.iso(time), "origin": ["kind": "human"], "promptSource": "typed",
                                "message": ["role": "user", "content": trimmed]]))
        return lines + images.map { imageLine($0, at: time) }
    }

    /// Where a picture in your message came from, as Claude Code says it right after.
    private func imageLine(_ path: String, at time: Date) -> String {
        Self.json(["type": "user", "isMeta": true, "timestamp": Self.iso(time), "message": ["role": "user", "content": "[Image: source: \(path)]"]])
    }

    /// A message you sent while it works, which it reads as it goes: part of the turn, as with Claude.
    private mutating func midTurn(_ text: String, images: [String], at time: Date) -> [String] {
        flush(at: time) + [Self.json(["type": "attachment", "timestamp": Self.iso(time),
                                      "attachment": ["type": "queued_command", "commandMode": "prompt", "prompt": text]])]
            + images.map { imageLine($0, at: time) }
    }

    /// What you wrote, in one of a mirror's lines that has it.
    public static func written(in line: [String: Any]) -> String? {
        if line["type"] as? String == "user", line["isMeta"] as? Bool != true { return (line["message"] as? [String: Any])?["content"] as? String }
        guard line["type"] as? String == "attachment", let sent = line["attachment"] as? [String: Any], sent["commandMode"] as? String == "prompt" else { return nil }
        return sent["prompt"] as? String
    }

    private mutating func begin(at time: Date) {
        turnOpen = true
        turnStart = time
        (workedOn, said, saidFinal, ownTurn) = (false, nil, false, nil)
    }

    /// The turn that began without a message of yours has something to show: it's a turn in Chat too.
    private mutating func beginOwn(at time: Date) -> [String] {
        guard let about = ownTurn else { return [] }
        let lines = endTurn(at: time)
        begin(at: time)
        return lines + [Self.json(["type": "system", "subtype": "own_turn", "content": about, "timestamp": Self.iso(time)])]
    }

    var byItself: String { "\(ai.name) went on by itself" }

    /// Your last message went back to its app's field, unanswered.
    private mutating func takenBack(at time: Date) -> [String] {
        guard !workedOn, turnStart != nil, ownTurn == nil else { return [] }
        turnOpen = false
        turnStart = nil
        return [Self.json(["type": "system", "subtype": "taken_back", "timestamp": Self.iso(time)])]
    }

    /// You stopped it, as Claude Code writes it.
    private func stoppedLine(at time: Date) -> String {
        Self.json(["type": "user", "timestamp": Self.iso(time), "message": ["role": "user", "content": [["type": "text", "text": "[Request interrupted by user]"]]]])
    }

    /// Something came after the turn was taken as done (the AI only paused): it's going again.
    private mutating func reopen() {
        if !turnOpen, turnStart != nil { turnOpen = true }
    }

    /// Answer text still waiting for the rest of it.
    public var hasPending: Bool { !pendingText.isEmpty }

    mutating func text(_ text: String, at time: Date, usage: [String: Int]? = nil, isFinal: Bool = false) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lines = beginOwn(at: time)
        reopen()
        (workedOn, said, saidFinal) = (true, trimmed, isFinal)
        return lines + [assistant([["type": "text", "text": trimmed]], at: time, usage: usage)]
    }

    /// A tool call, named the way Chat knows (Bash, Read, Edit…) when it's one of those.
    mutating func tool(id: String, name: String, input: [String: Any], at time: Date) -> [String] {
        var lines = flush(at: time)
        // Its answer was given: what it does now is something else, and the answer stays one.
        if saidFinal, ownTurn == nil { ownTurn = byItself }
        lines += beginOwn(at: time)
        reopen()
        (workedOn, said) = (true, nil)
        openTools.insert(id)
        lines.append(assistant([["type": "tool_use", "id": id, "name": name, "input": input]], at: time, stop: "tool_use"))
        return lines
    }

    mutating func result(id: String, output: String, isError: Bool = false, patch: [[String: Any]]? = nil, at time: Date) -> [String] {
        guard openTools.remove(id) != nil else { return [] }
        var line: [String: Any] = ["type": "user", "timestamp": Self.iso(time),
                                   "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": id, "content": output, "is_error": isError]]]]
        if let patch, !patch.isEmpty { line["toolUseResult"] = ["structuredPatch": patch] }
        return [Self.json(line)]
    }

    /// Token counts for the usage meter: what the last call took in (the context) and gave out.
    mutating func usage(input: Int, cached: Int = 0, output: Int, at time: Date) -> [String] {
        [assistant([], at: time, usage: ["input_tokens": max(0, input - cached), "cache_read_input_tokens": cached, "output_tokens": output])]
    }

    mutating func endTurn(at time: Date) -> [String] {
        guard turnOpen else { return [] }
        var lines = flush(at: time)
        turnOpen = false
        // Tools left without a result (the turn was stopped) stop being "running".
        foreseen = []
        for id in openTools { lines += result(id: id, output: "(stopped)", isError: true, at: time) }
        let ms = turnStart.map { time.timeIntervalSince($0) * 1000 } ?? 0
        lines.append(Self.json(["type": "system", "subtype": "turn_duration", "durationMs": ms, "timestamp": Self.iso(time)]))
        return lines
    }

    /// The turn's answer, as its app has it at the end: the last thing in the turn, whatever came in between.
    private mutating func answer(_ text: String?, at time: Date) -> [String] {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return [] }
        if let said, said.contains(text) || text.contains(said) { return [] }
        return self.text(text, at: time, isFinal: true)
    }

    /// Text that came in pieces, written out.
    public mutating func flush(at time: Date) -> [String] {
        let text = pendingText
        pendingText = ""
        pendingThought = ""
        return self.text(text, at: time)
    }

    private mutating func assistant(_ content: [[String: Any]], at time: Date, usage: [String: Int]? = nil, stop: String? = nil) -> String {
        count += 1
        var message: [String: Any] = ["id": "\(ai.rawValue)-\(count)", "role": "assistant", "content": content]
        if let model { message["model"] = model }
        if let usage { message["usage"] = usage }
        if let stop { message["stop_reason"] = stop }
        var line: [String: Any] = ["type": "assistant", "timestamp": Self.iso(time), "message": message]
        // As Claude Code writes it: the effort this answer was made at.
        if let effort { line["effort"] = effort }
        return Self.json(line)
    }

    mutating func noteModel(_ model: String?, effort: String? = nil) {
        if let model, !model.isEmpty { self.model = model }
        if let effort, !effort.isEmpty { self.effort = effort }
    }

    static func date(_ value: Any?) -> Date? {
        if let s = value as? String {
            return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(s)) ?? (try? Date.ISO8601FormatStyle().parse(s))
        }
        if let n = value as? Double { return Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n) }
        if let n = value as? Int { return Date(timeIntervalSince1970: n > 1_000_000_000_000 ? Double(n) / 1000 : Double(n)) }
        return nil
    }

    // MARK: Reading the other apps' lines

    /// One line of a JSONL session file (Codex, Grok). Gemini's file is whole: see `gemini(_:)`.
    public mutating func lines(from line: UnsafeRawBufferPointer, now: Date = Date()) -> [String] {
        guard let obj = TranscriptLine.object(line, whole: true) else { return [] }
        switch ai {
        case .openai: return codex(obj, now: now)
        case .grok: return grok(obj, now: now)
        case .antigravity: return antigravity(obj, now: now)
        case .google: return geminiLine(obj)
        case .claude: return []
        }
    }

    mutating func lines(from line: some StringProtocol, now: Date = Date()) -> [String] {
        var line = String(line)
        return line.withUTF8 { lines(from: UnsafeRawBufferPointer($0), now: now) }
    }

    // MARK: Grok: the ACP session updates it keeps in updates.jsonl

    /// Each line holds one ACP `session/update` (`sessionUpdate` says which), alone or inside the
    /// notification that carried it.
    mutating func grok(_ obj: [String: Any], now: Date) -> [String] {
        let update = (obj["update"] as? [String: Any]) ?? ((obj["params"] as? [String: Any])?["update"] as? [String: Any]) ?? obj
        let time = Self.date(obj["timestamp"] ?? obj["ts"] ?? update["timestamp"]) ?? now
        lastActivity = time
        if let id = obj["sessionId"] as? String ?? (obj["params"] as? [String: Any])?["sessionId"] as? String { sessionID = id }
        func text(_ content: Any?) -> String {
            if let c = content as? [String: Any] { return c["text"] as? String ?? "" }
            if let list = content as? [[String: Any]] { return list.compactMap { ($0["text"] as? String) ?? (($0["content"] as? [String: Any])?["text"] as? String) }.joined() }
            return content as? String ?? ""
        }
        let kind = update["sessionUpdate"] as? String ?? update["type"] as? String
        if kind?.hasPrefix("user_message") != true { grokPiece = nil }
        switch kind {
        case "user_message_chunk", "user_message":
            // A message with a picture comes in pieces, which say which message they're of.
            let index = (update["_meta"] as? [String: Any])?["promptIndex"] as? Int
            defer { grokPiece = .some(index) }
            let content = update["content"] as? [String: Any], isPicture = content?["type"] as? String == "image"
            let path = isPicture ? (content?["uri"] as? String).flatMap { $0.hasPrefix("file:") ? URL(string: $0)?.path : nil } : nil
            let words = isPicture ? "" : text(update["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !Self.isAppsOwn(words) else { return [] }
            if case .some(let last) = grokPiece, last == index, turnOpen, !workedOn {
                if isPicture { return path.map { [imageLine($0, at: time)] } ?? [] }
                return words.isEmpty ? [] : [Self.json(["type": "system", "subtype": "prompt_more", "content": words, "timestamp": Self.iso(time)])]
            }
            return prompt(isPicture ? "[Image #1]" : words, images: path.map { [$0] } ?? [], at: time)
        case "agent_message_chunk", "agent_message", "text":
            reopen()
            pendingText += text(update["content"] ?? update["data"])
            return []
        case "agent_thought_chunk", "thought":
            // It thinks again: what it wrote was whole.
            return flush(at: time)
        case "tool_call":
            guard let id = update["toolCallId"] as? String else { return [] }
            var (name, input) = Self.grokTool(update)
            if let edit = Self.acpEdit(update, cwd: cwd) { (name, input) = ("Edit", ["file_path": edit.path, "structuredPatch": edit.hunks]) }
            var lines = tool(id: id, name: name, input: input, at: time)
            if let status = update["status"] as? String, status == "completed" || status == "failed" {
                lines += result(id: id, output: Self.acpOutput(update), isError: status == "failed", at: time)
            }
            return lines
        case "tool_call_update":
            guard let id = update["toolCallId"] as? String, let status = update["status"] as? String,
                  status == "completed" || status == "failed" else { return [] }
            return flush(at: time) + result(id: id, output: Self.acpOutput(update), isError: status == "failed", patch: Self.acpEdit(update, cwd: cwd)?.hunks, at: time)
        case "turn_completed":
            var lines = flush(at: time)
            // Its answer whole, when none of it came.
            if said == nil { lines += answer(update["agent_result"] as? String, at: time) }
            if let kind = update["error_kind"] as? String, !kind.isEmpty {
                lines.append(notice(AIScreen.Notice("Grok stopped: " + kind.replacingOccurrences(of: "_", with: " "), isError: true), at: time))
            }
            if turnOpen, (update["stop_reason"] as? String)?.hasPrefix("cancel") == true { lines.append(stoppedLine(at: time)) }
            lines += endTurn(at: time)
            // Anything before your next message is a turn of its own.
            ownTurn = byItself
            return lines
        case "usage":
            var lines = flush(at: time)
            if let u = update["usage"] as? [String: Any] {
                let input = (u["input_tokens"] as? Int ?? 0) + (u["cache_read_input_tokens"] as? Int ?? 0)
                lines += usage(input: input, cached: u["cache_read_input_tokens"] as? Int ?? 0, output: u["output_tokens"] as? Int ?? 0, at: time)
            }
            if update["stopReason"] as? String == "end_turn" { lines += endTurn(at: time) }
            return lines
        case "end", "turn_end", "prompt_response":
            return endTurn(at: time)
        case "current_model_update", "model":
            noteModel(update["modelId"] as? String ?? update["model"] as? String)
            return []
        default:
            if let stop = update["stopReason"] as? String, !stop.isEmpty { return endTurn(at: time) }
            return []
        }
    }

    /// An ACP tool call as one Chat knows: a shell command, a read, an edit, a search, a fetch.
    static func grokTool(_ update: [String: Any]) -> (String, [String: Any]) {
        let raw = update["rawInput"] as? [String: Any] ?? [:]
        let title = update["title"] as? String ?? ""
        let tool = update["toolName"] as? String ?? title
        func first(_ keys: String...) -> String? { keys.lazy.compactMap { raw[$0] as? String }.first }
        let path = first("path", "file_path", "target_file", "file") ?? (update["locations"] as? [[String: Any]])?.first?["path"] as? String
        switch update["kind"] as? String {
        case "execute": return ("Bash", ["command": first("command", "cmd") ?? title])
        case "read": return ("Read", ["file_path": path ?? title])
        case "edit", "delete", "move":
            var input = ["file_path": path ?? title]
            if let old = first("old_string", "old_str"), let new = first("new_string", "new_str") { (input["old_string"], input["new_string"]) = (old, new) }
            return ("Edit", input)
        case "search": return ("Grep", ["pattern": first("pattern", "query", "glob") ?? title])
        case "fetch": return (first("url") != nil ? "WebFetch" : "WebSearch", ["url": first("url") ?? "", "query": first("query") ?? title])
        default: return (tool.isEmpty ? "Tool" : tool, raw.isEmpty ? ["description": title] : raw)
        }
    }

    static func acpOutput(_ update: [String: Any]) -> String {
        if let out = update["rawOutput"] {
            if let s = out as? String { return s }
            if let d = out as? [String: Any] {
                for key in ["output", "stdout", "content", "text", "result", "error"] { if let s = d[key] as? String { return s } }
                return json(d)
            }
        }
        let parts = (update["content"] as? [[String: Any]] ?? []).compactMap { item -> String? in
            if let c = item["content"] as? [String: Any] { return c["text"] as? String }
            return item["text"] as? String
        }
        return parts.joined(separator: "\n")
    }

    // MARK: Codex: its rollout file

    /// Each line is `{"timestamp", "type", "payload"}`: the session's meta, each turn's context (model,
    /// effort), the items the model saw and made (`response_item`), and events (`event_msg`). Your prompt is
    /// taken from the model's own `user` items (which also carry context Codex adds) or from the app's own note
    /// of what you typed (`item_completed`, `UserMessage`); the answer and tool calls from the response items.
    mutating func codex(_ obj: [String: Any], now: Date) -> [String] {
        let time = Self.date(obj["timestamp"]) ?? now
        lastActivity = time
        let payload = obj["payload"] as? [String: Any] ?? [:]
        switch obj["type"] as? String {
        case "session_meta":
            sessionID = payload["id"] as? String ?? (payload["meta"] as? [String: Any])?["id"] as? String ?? sessionID
            cwd = payload["cwd"] as? String ?? cwd
            return []
        case "turn_context":
            noteModel(payload["model"] as? String, effort: payload["effort"] as? String ?? payload["reasoning_effort"] as? String)
            cwd = payload["cwd"] as? String ?? cwd
            return codexPermission(payload)
        case "event_msg":
            switch payload["type"] as? String {
            case "token_count":
                if let rates = payload["rate_limits"] as? [String: Any], let new = PlanUsage(codex: rates, at: time) { plan = new }
                guard let info = payload["info"] as? [String: Any],
                      let last = info["last_token_usage"] as? [String: Any] else { return [] }
                return usage(input: last["input_tokens"] as? Int ?? 0, cached: last["cached_input_tokens"] as? Int ?? 0,
                             output: last["output_tokens"] as? Int ?? 0, at: time)
            case "task_started", "turn_started":
                // The one before never ended: its app was closed.
                let lines = endTurn(at: time)
                (taskOpen, taskStart, summedUp) = (true, time, false)
                // Your message came just before (as in a chat from an older version): this is what comes of it.
                if askedAhead { askedAhead = false; return lines }
                (ownTurn, saidFinal, forAI, forApp) = (byItself, false, [:], [:])
                return lines
            case "task_complete", "turn_complete":
                var lines = answer(codexWords(payload["last_agent_message"] as? String ?? ""), at: time)
                // Why there's none: out of credits, a model that's too busy.
                let error = (payload["error"] as? [String: Any])?["message"] as? String ?? ""
                if !error.isEmpty { lines += beginOwn(at: time) + [notice(AIScreen.Notice(error, isError: true), at: time)] }
                askedAhead = turnOpen && !workedOn && error.isEmpty
                // You asked it to sum up what came before (/compact).
                if ownTurn != nil, summedUp { lines.append(Self.json(["type": "system", "subtype": "compact_boundary", "timestamp": Self.iso(time)])) }
                (taskOpen, ownTurn) = (false, nil)
                return lines + endTurn(at: time)
            case "turn_aborted":
                let stopped = (turnOpen || taskOpen) && ownTurn == nil && payload["reason"] as? String == "interrupted"
                (taskOpen, ownTurn, askedAhead) = (false, nil, false)
                return (stopped ? [stoppedLine(at: time)] : []) + endTurn(at: time)
            case "thread_rolled_back":
                return takenBack(at: time)
            case "item_completed":
                if let item = payload["item"] as? [String: Any], item["type"] as? String == "FileChange" { return codexChanged(item, at: time) }
                // What you typed, word for word, even where the AI's own copy looks like something its app added.
                guard let item = payload["item"] as? [String: Any], item["type"] as? String == "UserMessage", item["client_id"] is String else { return [] }
                let parts = item["content"] as? [[String: Any]] ?? []
                let words = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
                guard Self.codexAnswers(words) == nil else { return [] }
                return codexPrompt(words, images: parts.compactMap { $0["path"] as? String }, pictures: parts.filter { $0["type"] as? String != "text" }.count,
                                   counting: \.forApp, at: time)
            case "thread_settings_applied":
                // A /model change, the moment Codex takes it.
                let settings = payload["thread_settings"] as? [String: Any] ?? [:]
                noteModel(settings["model"] as? String, effort: settings["reasoning_effort"] as? String)
                return codexPermission(settings)
            default:
                return []
            }
        case "response_item":
            return codexItem(payload, at: time)
        case "compacted":
            summedUp = true
            return []
        default:
            return []
        }
    }

    /// Its permissions changed: a line as Claude Code writes when its mode does, which Chat reads.
    private mutating func codexPermission(_ settings: [String: Any]) -> [String] {
        let profile = (settings["active_permission_profile"] as? [String: Any])?["id"] as? String
        guard let mode = AIProvider.codexPermission(profile: profile, reviewer: settings["approvals_reviewer"] as? String),
              mode != permission else { return [] }
        permission = mode
        return [Self.json(["type": "permission-mode", "permissionMode": mode])]
    }

    private mutating func codexItem(_ item: [String: Any], at time: Date) -> [String] {
        switch item["type"] as? String {
        case "message":
            let parts = item["content"] as? [[String: Any]] ?? []
            switch item["role"] as? String {
            case "assistant":
                let text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
                isNarrating = item["phase"] as? String == "commentary"
                return self.text(codexWords(text), at: time, isFinal: item["phase"] as? String == "final_answer")
            // Your prompt; not what Codex adds as the user (its environment, AGENTS.md, its modes).
            case "user":
                let (text, images, pictures) = Self.codexMessage(parts)
                if let answers = Self.codexAnswers(text) {
                    if ownTurn != nil || saidFinal { ownTurn = "Your answer came in" }
                    return answers.flatMap { answered($0.question, $0.answer, at: time) }
                }
                guard !Self.codexAdded(text) else {
                    if ownTurn != nil {
                        if text.contains("source=\"goal\"") { ownTurn = "\(ai.name) went on with your goal" }
                        if text.contains("<subagent_notification>") { ownTurn = "An agent finished" }
                    }
                    return []
                }
                return codexPrompt(text, images: images, pictures: pictures, counting: \.forAI, at: time)
            default: return []
            }
        case "agent_message":
            if ownTurn != nil { ownTurn = "An agent reported back" }
            return []
        case "function_call", "custom_tool_call", "local_shell_call":
            let id = item["call_id"] as? String ?? item["id"] as? String ?? UUID().uuidString
            let name = item["name"] as? String ?? (item["type"] as? String == "local_shell_call" ? "shell" : "tool")
            var arguments: [String: Any] = [:]
            if let raw = item["arguments"] as? String, let data = raw.data(using: .utf8) {
                arguments = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? ["input": raw]
            } else if let raw = item["input"] as? String {
                arguments = ["input": raw]
            } else if let action = item["action"] as? [String: Any] {
                arguments = action
            }
            if name.hasPrefix("request_user_input") {
                codexAsked[id] = (arguments["questions"] as? [[String: Any]] ?? []).map { ($0["id"] as? String ?? "", $0["question"] as? String ?? $0["title"] as? String ?? "") }
            }
            if let lines = codexEdits(id, name: name, arguments: arguments, at: time) { return lines }
            let (tool, input) = Self.codexTool(name, arguments)
            return self.tool(id: id, name: tool, input: input, at: time)
        case "function_call_output", "custom_tool_call_output":
            guard let id = item["call_id"] as? String else { return [] }
            var output = item["output"] as? String
                ?? (item["output"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
            var failed = false
            if let data = output.data(using: .utf8), let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                output = decoded["output"] as? String ?? output
                failed = ((decoded["metadata"] as? [String: Any])?["exit_code"] as? Int).map { $0 != 0 } ?? false
            }
            if let asked = codexAsked.removeValue(forKey: id) {
                // {"answers": {"<question's id>": {"answers": ["Blue"]}}}: as Claude Code writes it.
                let answers = (output.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])?["answers"] as? [String: Any] ?? [:]
                output = asked.compactMap { q in
                    let given = ((answers[q.id] as? [String: Any])?["answers"] as? [String] ?? []).joined(separator: ", ")
                    return given.isEmpty ? nil : "\"\(q.text)\"=\"\(given)\""
                }.joined(separator: ", ")
            }
            return codexEditsEnded(id, output: output, isError: failed, at: time) + result(id: id, output: output, isError: failed, at: time)
        case "web_search_call":
            let id = item["id"] as? String ?? UUID().uuidString
            let query = (item["action"] as? [String: Any])?["query"] as? String ?? ""
            return self.tool(id: id, name: "WebSearch", input: ["query": query], at: time) + result(id: id, output: "", at: time)
        default:
            return []
        }
    }

    /// Your message as you wrote it, without the tags Codex puts around a picture in it (`<image name=[Image #1]
    /// path="…">`, the picture, `</image>`): taken for one of its own tags, the message never came to Chat, and
    /// the next answer's steps went to the turn before, over its answer.
    static func codexMessage(_ parts: [[String: Any]]) -> (text: String, images: [String], pictures: Int) {
        func isFile(_ i: Int) -> Bool { parts.indices.contains(i) && parts[i]["text"] == nil }
        var words: [String] = [], images: [String] = []
        for i in parts.indices {
            guard let text = parts[i]["text"] as? String else { continue }
            let tag = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if isFile(i + 1), tag.hasPrefix("<image") || tag.hasPrefix("<audio"), tag.hasSuffix(">") {
                if let open = tag.range(of: " path=\""), tag.hasSuffix("\">") {
                    images.append(String(tag[open.upperBound...].dropLast(2)))
                }
                continue
            }
            if isFile(i - 1), tag == "</image>" || tag == "</audio>" { continue }
            words.append(text)
        }
        return (words.joined(separator: "\n"), images, parts.indices.filter(isFile).count)
    }

    /// A message of yours, which the file has twice: it's shown once, whichever of the two comes first, and once
    /// more when you did send the same words again.
    private mutating func codexPrompt(_ text: String, images: [String], pictures: Int, counting: WritableKeyPath<AIMirror, [String: Int]>, at time: Date) -> [String] {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // What your editor adds comes before it.
        if text.hasPrefix(Self.fromEditor) {
            guard let asked = text.range(of: "## My request for Codex:") else { return [] }
            text = text[asked.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.isEmpty, pictures > 0 { text = (1...pictures).map { "[Image #\($0)]" }.joined(separator: " ") }
        guard !text.isEmpty else { return [] }
        let shown = max(forAI[text] ?? 0, forApp[text] ?? 0)
        self[keyPath: counting][text, default: 0] += 1
        guard self[keyPath: counting][text]! > shown else { return [] }
        // Sent while it works, it's read on the way. After the answer, it's the next message.
        if taskOpen, turnOpen, ownTurn == nil, !saidFinal, said == nil || isNarrating { return midTurn(text, images: images, at: time) }
        return prompt(text, images: images, at: time)
    }

    /// What it wrote, without what's only for its app: where it remembers something from, the tags around a plan.
    private func codexWords(_ text: String) -> String {
        guard text.contains("<") || text.contains(":codex-file-citation{") else { return text }
        let plain = text.replacing(#/<oai-mem-citation>.*?(?:</oai-mem-citation>|$)/#.dotMatchesNewlines(), with: "")
            .replacing(#/(?m)^[ \t]*</?proposed_plan>[ \t]*$/#, with: "")
        return Self.codexCitations(plain, cwd: cwd)
    }

    private static let fromEditor = "# Context from my IDE"

    /// Codex points at files it made or read with `:codex-file-citation{path="…" purpose="…"}`, which its
    /// terminal shows as the file's path: here a link to it, named by its path from the session's folder.
    static func codexCitations(_ text: String, cwd: String?) -> String {
        guard text.contains(":codex-file-citation{") else { return text }
        let pattern = #/:codex-file-citation\{([^}]*)\}/#
        return text.replacing(pattern) { match in
            let attributes = String(match.output.1)
            guard let path = attributes.firstMatch(of: #/path="([^"]+)"/#).map({ String($0.output.1) }) else { return "" }
            var name = (path as NSString).lastPathComponent
            if let cwd, path.hasPrefix(cwd.hasSuffix("/") ? cwd : cwd + "/") { name = String(path.dropFirst(cwd.count).drop { $0 == "/" }) }
            let target = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
            return "[\(name)](\(target))"
        }
    }

    /// Your answer to what it asked while it went on working, which its file has as a message of yours:
    /// `<send_user_message_question_reply>{"question": "Which one?", "answer": "Blue"}</…>`, or a list of them.
    static func codexAnswers(_ text: String) -> [(question: String, answer: String)]? {
        let tag = "send_user_message_question_reply>", t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("<" + tag), t.hasSuffix("</" + tag) else { return nil }
        let json = try? JSONSerialization.jsonObject(with: Data(t.dropFirst(tag.count + 1).dropLast(tag.count + 2).utf8))
        let list = (json as? [[String: Any]]) ?? (json as? [String: Any]).map { [$0] } ?? []
        let answers = list.compactMap { a in (a["question"] as? String).flatMap { q in (a["answer"] as? String).map { (q, $0) } } }
        return answers.isEmpty ? nil : answers
    }

    /// What it asked and what you said, as Claude Code writes both.
    private mutating func answered(_ question: String, _ answer: String, at time: Date) -> [String] {
        let id = UUID().uuidString
        return tool(id: id, name: "AskUserQuestion", input: ["questions": [["question": question, "options": [[String: Any]]()]]], at: time)
            + result(id: id, output: "\"\(question)\"=\"\(answer)\"", at: time)
    }

    /// Text Codex itself puts in the user's place: tagged blocks (<environment_context>…) and AGENTS.md.
    static func codexAdded(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("<") || t.hasPrefix("# AGENTS.md")
    }

    /// What Grok's and Gemini's apps put in your place: `<session_context>…`, `<system-reminder>…`.
    static func isAppsOwn(_ text: String) -> Bool { text.prefixMatch(of: #/\s*<[a-z]+[_-][a-z_-]+[ >]/#) != nil }

    /// Codex's tools as Chat knows them: its shell, its patches, its reads.
    static func codexTool(_ name: String, _ args: [String: Any]) -> (String, [String: Any]) {
        func command() -> String? {
            if let list = args["command"] as? [String] {
                // ["bash", "-lc", "ls"]: the script is what was run.
                if list.count >= 3, ["bash", "zsh", "sh"].contains((list[0] as NSString).lastPathComponent), list[1].hasPrefix("-") { return list[2] }
                return list.joined(separator: " ")
            }
            return args["command"] as? String ?? args["cmd"] as? String
        }
        switch name {
        case "shell", "exec_command", "local_shell", "container.exec", "unified_exec":
            return ("Bash", ["command": command() ?? ""])
        case "apply_patch":
            let patch = args["input"] as? String ?? args["patch"] as? String ?? ""
            let file = patch.split(separator: "\n").lazy.compactMap { line -> String? in
                for marker in ["*** Update File: ", "*** Add File: ", "*** Delete File: "] where line.hasPrefix(marker) {
                    return String(line.dropFirst(marker.count))
                }
                return nil
            }.first
            return ("Edit", ["file_path": file ?? "files"])
        case "request_user_input", "request_user_input_async":
            // Asked while it goes on working, a question is a title, and its answers plain words.
            let questions = (args["questions"] as? [[String: Any]] ?? []).map { q -> [String: Any] in
                let options = (q["options"] as? [Any] ?? []).compactMap { ($0 as? String) ?? ($0 as? [String: Any])?["label"] as? String }
                return ["question": q["question"] as? String ?? q["title"] as? String ?? "", "options": options.map { ["label": $0] }]
            }
            return ("AskUserQuestion", ["questions": questions])
        case "read_file", "view_image":
            return ("Read", ["file_path": args["path"] as? String ?? args["file_path"] as? String ?? ""])
        case "search":
            return ("WebSearch", ["query": args["query"] as? String ?? ""])
        default:
            return (name, args)
        }
    }

    // MARK: Gemini: its whole session file

    /// Gemini CLI keeps a session as one JSON file it rewrites: `messages` in order, each `user`, `gemini`
    /// (its text, `toolCalls` with their results, `tokens`, `model`), `info` or `error`. Only what's new
    /// since the last read is written out; a message still being written (its tools running) is read again.
    public mutating func gemini(_ data: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let messages = root["messages"] as? [[String: Any]] else { return [] }
        sessionID = root["sessionId"] as? String ?? sessionID
        return gemini(messages: messages)
    }

    /// Gemini CLI's session log (`session-….jsonl`): a metadata line, then each message as a line with its
    /// `id`, written again whenever it changes (its tools' status, its tokens): the last one counts.
    /// `$set` changes the metadata (or, with `messages`, the whole list); `$patch` updates messages.
    mutating func geminiLine(_ obj: [String: Any]) -> [String] {
        var changed: [[String: Any]] = []
        if let id = obj["id"] as? String {
            if geminiJSON[id] == nil { geminiOrder.append(id) }
            geminiJSON[id] = Self.json(obj)
            changed = [obj]
        } else if let set = obj["$set"] as? [String: Any] {
            if let list = set["messages"] as? [[String: Any]] {
                geminiOrder = []; geminiJSON = [:]
                for m in list { if let id = m["id"] as? String { geminiOrder.append(id); geminiJSON[id] = Self.json(m) } }
                geminiReplaced = true
            }
            return []
        } else if let patch = obj["$patch"] as? [String: Any] {
            // One message's changes, or those of several. What it forgets to make room stays in Chat.
            for change in [patch] + (patch["updates"] as? [[String: Any]] ?? []) {
                guard let id = change["id"] as? String, let raw = geminiJSON[id], var message = Self.object(raw) else { continue }
                if let content = change["content"] { message["content"] = content }
                if let results = change["toolCalls"] as? [[String: Any]], var calls = message["toolCalls"] as? [[String: Any]] {
                    for r in results { if let i = calls.firstIndex(where: { $0["id"] as? String == r["id"] as? String }) { calls[i].merge(r) { $1 } } }
                    message["toolCalls"] = calls
                }
                geminiJSON[id] = Self.json(message)
                changed.append(message)
            }
        } else if let first = obj["$rewindTo"] as? String {
            // Back to before a message: one with no answer is in its field again.
            let cut = geminiOrder.firstIndex(of: first) ?? geminiOrder.count
            var lines: [String] = []
            if let last = geminiOrder.last(where: { geminiJSON[$0].flatMap(Self.object)?["type"] as? String == "user" }),
               let at = geminiOrder.lastIndex(of: last), at >= cut, geminiDone.contains("u" + last) { lines = takenBack(at: lastActivity ?? Date()) }
            for id in geminiOrder[cut...] { geminiJSON[id] = nil }
            geminiOrder.removeSubrange(cut...)
            return lines
        } else {
            sessionID = obj["sessionId"] as? String ?? sessionID
            return []
        }
        if geminiReplaced {
            geminiReplaced = false
            return gemini(messages: geminiOrder.compactMap { geminiJSON[$0].flatMap(Self.object) })
        }
        // The others are written already. The last one says which model answers.
        let model = model
        defer { if !changed.contains(where: { $0["id"] as? String == geminiOrder.last }) { self.model = model } }
        return gemini(messages: changed)
    }

    static func object(_ json: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
    }

    /// Walks the messages, writing what's new: a prompt once, each tool call once and its result once it has
    /// one, the answer once it has text, the tokens once counted. A message rewritten as it grows (Gemini's
    /// way) adds what it gained since.
    mutating func gemini(messages: [[String: Any]]) -> [String] {
        var out: [String] = []
        for (index, message) in messages.enumerated() {
            let time = Self.date(message["timestamp"]) ?? Date()
            let key = message["id"] as? String ?? "\(index)"
            switch message["type"] as? String {
            case "user":
                guard geminiDone.insert("u" + key).inserted else { continue }
                lastActivity = time
                // As you typed it, where what the AI got has more (a file's content).
                let typed = Self.geminiText(message["displayContent"]), text = typed.isEmpty ? Self.geminiText(message["content"]) : typed
                if !typed.isEmpty || !Self.isAppsOwn(text) { out += prompt(text, at: time) }
            case "gemini", "model", "assistant":
                noteModel(message["model"] as? String)
                let calls = message["toolCalls"] as? [[String: Any]] ?? []
                for (i, call) in calls.enumerated() {
                    let id = call["id"] as? String ?? "\(key)-\(i)"
                    if geminiDone.insert("c" + id).inserted { out += geminiCall(call, index: i, message: key, at: time); lastActivity = time }
                    if let status = call["status"] as? String, ["success", "error", "cancelled"].contains(status),
                       geminiDone.insert("r" + id).inserted {
                        out += result(id: id, output: Self.geminiResult(call), isError: status != "success", at: time)
                        lastActivity = time
                    }
                }
                let text = Self.geminiText(message["content"])
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, geminiDone.insert("t" + key).inserted {
                    out += self.text(text, at: time)
                    lastActivity = time
                }
                if let tokens = message["tokens"] as? [String: Any], geminiDone.insert("k" + key).inserted {
                    out += usage(input: tokens["input"] as? Int ?? 0, cached: tokens["cached"] as? Int ?? 0, output: tokens["output"] as? Int ?? 0, at: time)
                }
            case "error", "warning", "info":
                let text = Self.geminiText(message["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, geminiDone.insert("e" + key).inserted {
                    out += flush(at: time) + [notice(AIScreen.Notice(text, isError: message["type"] as? String == "error"), at: time)]
                }
            default:
                break
            }
        }
        return out
    }

    private mutating func geminiCall(_ call: [String: Any], index: Int, message: String, at time: Date) -> [String] {
        let id = call["id"] as? String ?? "\(message)-\(index)"
        let args = call["args"] as? [String: Any] ?? [:]
        let name = call["name"] as? String ?? "tool"
        func s(_ keys: String...) -> String { keys.lazy.compactMap { args[$0] as? String }.first ?? "" }
        let (tool, input): (String, [String: Any]) = switch name {
        case "run_shell_command": ("Bash", ["command": s("command")])
        case "read_file", "read_many_files": ("Read", ["file_path": s("absolute_path", "file_path", "path")])
        case "write_file": ("Write", ["file_path": s("file_path", "absolute_path"), "content": s("content")])
        case "replace", "edit": ("Edit", ["file_path": s("file_path", "absolute_path"), "old_string": s("old_string"), "new_string": s("new_string")])
        case "glob": ("Glob", ["pattern": s("pattern")])
        case "search_file_content", "grep": ("Grep", ["pattern": s("pattern")])
        case "web_fetch": ("WebFetch", ["url": s("url", "prompt")])
        case "google_web_search": ("WebSearch", ["query": s("query")])
        default: (call["displayName"] as? String ?? name, args)
        }
        return self.tool(id: id, name: tool, input: input, at: time)
    }

    static func geminiText(_ content: Any?) -> String {
        if let s = content as? String { return s }
        let parts = (content as? [Any]) ?? content.map { [$0] } ?? []
        // Not what it thought on the way.
        return parts.compactMap { ($0 as? String) ?? ($0 as? [String: Any]).flatMap { $0["thought"] as? Bool == true ? nil : $0["text"] as? String } }.joined(separator: "\n")
    }

    static func geminiResult(_ call: [String: Any]) -> String {
        if let display = call["resultDisplay"] as? String, !display.isEmpty { return display }
        for part in call["result"] as? [[String: Any]] ?? [] {
            if let response = (part["functionResponse"] as? [String: Any])?["response"] as? [String: Any] {
                if let output = response["output"] as? String { return output }
                if let error = response["error"] as? String { return error }
            }
        }
        return ""
    }

    // MARK: What only its screen says

    /// A line its app wrote on its screen and not in its file, as Claude Code writes its own notices.
    public func notice(_ notice: AIScreen.Notice, at time: Date = Date()) -> String {
        Self.json(["type": "system", "subtype": "informational", "level": notice.isError ? "error" : "warning",
                   "content": notice.text, "timestamp": Self.iso(time)])
    }

    // MARK: Turns its file doesn't end

    /// The AI stopped working (its screen no longer says so) with a turn its file left open.
    public mutating func finishTurn(at time: Date = Date(), stopped: Bool = false) -> [String] {
        stopped && turnOpen ? [stoppedLine(at: time)] + endTurn(at: time) : gaveUp(at: time) + endTurn(at: time)
    }

    /// Its file says it's still at it, whatever its screen shows: ChatGPT writes down when each task begins and ends, and
    /// its screen stops saying "esc to interrupt" for minutes once it has told you something along the way. Taken as done,
    /// every pause of its long task was another "ChatGPT is done". Not a task from before its app was started (that one was
    /// cut short, and nothing will end it), nor one it hasn't written about in half an hour.
    public func isUnderway(since started: Date, now: Date = Date()) -> Bool {
        guard taskOpen, let taskStart, let lastActivity else { return false }
        return taskStart >= started && now.timeIntervalSince(lastActivity) < 30 * 60
    }
}
