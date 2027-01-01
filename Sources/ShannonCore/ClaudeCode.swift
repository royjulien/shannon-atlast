import Foundation

/// What we can learn about a Claude Code session running in a tab.
///
/// Sources (verified against Claude Code 2.1.x):
/// - terminal title (OSC 0/2): "◐ <title>" while busy (◐◓◑◒ spinner), "✳ <title>" when idle
/// - `~/.claude/sessions/<pid>.json`: status busy/idle/shell, sessionId, name, nameSource
/// - `~/.claude/projects/<dir>/<sessionId>.jsonl`: appended `custom-title` (/rename),
///   `ai-title`, `agent-name`, `last-prompt`, `pr-link` entries
public enum AgentStatus: String, Codable, Sendable {
    case busy, idle
    /// A dialog blocks Claude: a permission prompt, a question, an elicitation.
    /// Only the session file knows this; the title just shows ✳.
    case waiting
}

public enum ClaudeTitle {
    static let busyGlyphs: Set<Character> = ["◐", "◓", "◑", "◒",
                                             "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏",
                                             "·", "✢", "✶", "✻", "✽"]
    static let idleGlyphs: Set<Character> = ["✳"]

    /// Parses Claude Code's terminal title. Returns nil when the title does not
    /// carry Claude's status glyph (so it is some other program's title).
    public static func parse(_ raw: String) -> (status: AgentStatus, title: String)? {
        let t = raw.trimmingCharacters(in: .whitespaces)
        guard let first = t.first else { return nil }
        let status: AgentStatus
        if idleGlyphs.contains(first) { status = .idle }
        else if busyGlyphs.contains(first) { status = .busy }
        else { return nil }
        let rest = t.dropFirst().trimmingCharacters(in: .whitespaces)
        return (status, rest)
    }
}

/// `~/.claude/sessions/<pid>.json`
public struct ClaudeSessionRecord: Decodable, Equatable, Sendable {
    public let pid: Int32
    public let sessionId: String
    public let cwd: String?
    public let status: String?
    public let name: String?
    public let nameSource: String?
    /// Why it is waiting when status == "waiting", e.g. "input needed", "dialog open".
    public let waitingFor: String?
    /// Epoch milliseconds.
    public let startedAt: Double?

    public init(pid: Int32, sessionId: String, cwd: String?, status: String?, name: String?,
                nameSource: String?, waitingFor: String? = nil, startedAt: Double? = nil) {
        self.pid = pid; self.sessionId = sessionId; self.cwd = cwd
        self.status = status; self.name = name; self.nameSource = nameSource; self.waitingFor = waitingFor
        self.startedAt = startedAt
    }

    public var startDate: Date? { startedAt.map { Date(timeIntervalSince1970: $0 / 1000) } }

    /// "shell" is Claude idle with a background shell still running; older versions also
    /// wrote it mid-turn, so `AgentSnapshot.make` checks the transcript before calling it idle.
    public var agentStatus: AgentStatus? {
        switch status {
        case "busy", "shell": .busy
        case "idle": .idle
        case "waiting": .waiting
        default: nil
        }
    }

    /// Names Claude derives itself ("shannon-92") are folder + noise.
    public var meaningfulName: String? {
        guard let name, !name.isEmpty, nameSource != "derived" else { return nil }
        return name.trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespaces))
    }
}

/// Accumulates the naming-relevant entries of a transcript. Later entries win.
public struct ClaudeTranscriptState: Equatable, Sendable, TranscriptReader {
    public var customTitle: String?
    public var aiTitle: String?
    public var agentName: String?
    public var lastPrompt: String?
    public var prURL: String?
    public var prNumber: String?
    /// The folder Claude works in by now: it can have gone to another than it was started in (a copy of the project,
    /// a git worktree), which its session file doesn't say.
    public var folder: String?

    public init() {}

    /// The folder the last of these lines was written in; nil when none says. Text that quotes such a line has its
    /// quotes escaped, and isn't one.
    static func folder(in bytes: UnsafeRawBufferPointer) -> String? {
        let key = Array("\"cwd\":\"".utf8)
        var end = bytes.count, tries = 0
        while end > 0, tries < 40 {
            let line = line(around: end - 1, in: bytes), text = UnsafeRawBufferPointer(rebasing: bytes[line])
            if TranscriptLine.find(key, in: text) != nil {
                tries += 1
                // Cut off at either end, it doesn't parse. An agent's own folder isn't the chat's.
                var state = ClaudeTranscriptState()
                if let object = TranscriptLine.object(text) { state.noteFolder(object) }
                if let folder = state.folder { return folder }
            }
            end = line.lowerBound - 1
        }
        return nil
    }

    private mutating func noteFolder(_ line: [String: Any]) {
        if line["isSidechain"] as? Bool != true, let cwd = line["cwd"] as? String, cwd.hasPrefix("/") { folder = cwd }
    }

    private static func line(around at: Int, in bytes: UnsafeRawBufferPointer) -> Range<Int> {
        let newline = UInt8(ascii: "\n")
        return (bytes[..<at].lastIndex(of: newline).map { $0 + 1 } ?? 0)..<(TranscriptLine.find(newline, in: bytes, from: at) ?? bytes.count)
    }

    public static let words = ["\"custom-title\"", "\"ai-title\"", "\"agent-name\"", "\"last-prompt\"", "\"pr-link\""].map { Array($0.utf8) }

    public var hasTitle: Bool { customTitle != nil || aiTitle != nil || agentName != nil }

    /// What the lines of a piece of transcript say, reading only the lines that carry one of the words: they're
    /// found in the raw bytes first. Decoding every line to look took 26 s on a 190 MB transcript whose title was
    /// far back. `cutFirst`: the piece starts mid-line, so its first line is left out.
    public static func reading(_ data: Data, cutFirst: Bool) -> ClaudeTranscriptState {
        data.withUnsafeBytes { bytes in
            var state = ClaudeTranscriptState()
            var lines: [Int: Int] = [:] // start: end
            for word in words {
                var from = 0
                while let hit = TranscriptLine.find(word, in: bytes, from: from) {
                    let line = line(around: hit, in: bytes)
                    if !(cutFirst && line.lowerBound == 0) { lines[line.lowerBound] = line.upperBound }
                    from = line.upperBound + 1
                }
            }
            for (start, end) in lines.sorted(by: { $0.key < $1.key }) { state.ingest(line: UnsafeRawBufferPointer(rebasing: bytes[start..<end])) }
            state.folder = folder(in: bytes)
            return state
        }
    }

    /// What a chat's file says by now, and how long it is. Its titles repeat, but can be hundreds of MB back: they're
    /// looked for near its end, then in all of it.
    public static func latest(in path: String) -> (state: ClaudeTranscriptState, size: UInt64) {
        guard let size = LineTail.size(of: path), let file = FileHandle(forReadingAtPath: path) else { return (ClaudeTranscriptState(), 0) }
        defer { try? file.close() }
        var state = ClaudeTranscriptState()
        for length: UInt64 in [512 * 1024, 8 * 1024 * 1024] {
            let start = size > length ? size - length : 0
            try? file.seek(toOffset: start)
            state = reading((try? file.read(upToCount: Int(size - start))) ?? Data(), cutFirst: start > 0)
            if state.hasTitle || start == 0 { return (state, size) }
        }
        var all = ClaudeTranscriptState(), tail = LineTail()
        tail.read(path, to: size) { line, _ in all.ingest(line: line) }
        tail.readRest { all.ingest(line: $0) }
        all.folder = state.folder ?? all.folder
        return (all, size)
    }

    /// Unrelated lines are ignored.
    public mutating func ingest(_ obj: [String: Any]) {
        noteFolder(obj)
        guard let type = obj["type"] as? String else { return }
        func str(_ k: String) -> String? {
            let v: String? = (obj[k] as? String) ?? (obj[k] as? Int).map(String.init)
            guard let v else { return nil }
            let t = v.trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespacesAndNewlines))
            return t.isEmpty ? nil : t
        }
        switch type {
        case "custom-title": customTitle = str("customTitle")
        case "ai-title": aiTitle = str("aiTitle") ?? aiTitle
        case "agent-name": agentName = str("agentName") ?? agentName
        case "last-prompt": lastPrompt = str("lastPrompt").map(Conversation.withoutImageMarkers) ?? lastPrompt
        case "pr-link": prURL = str("prUrl") ?? prURL; prNumber = str("prNumber") ?? prNumber
        default: break
        }
    }
}

/// A subagent Claude started with its Agent tool.
public struct ClaudeSubagent: Identifiable, Equatable, Sendable {
    public enum Status: String, Sendable { case running, completed, failed }

    /// The Agent tool call's id; results and notifications refer back to it.
    public let id: String
    public var description: String
    public var type: String?
    public var background: Bool
    public var status: Status = .running
    public var startedAt: Date?
    /// Set when Claude continued it with SendMessage: its current run started here.
    public var resumedAt: Date?
    public var finishedAt: Date?
    /// The agent's own id (from its launch result), which SendMessage addresses.
    public var agentID: String?
    public var duration: TimeInterval?
    public var totalTokens: Int?
    public var toolUses: Int?

    public init(id: String, description: String, type: String? = nil, background: Bool = false,
                status: Status = .running, startedAt: Date? = nil) {
        self.id = id; self.description = description; self.type = type
        self.background = background; self.status = status; self.startedAt = startedAt
    }
}

/// A command Claude runs in the background (Bash with run_in_background): a dev server,
/// a long test run. It reports back with a `<task-notification>` like a background agent.
public struct ClaudeShell: Identifiable, Equatable, Sendable {
    public enum Status: String, Sendable { case running, completed, failed, stopped }

    /// The Bash call's id; its result and notification refer back to it.
    public let id: String
    public var description: String
    public var command: String
    public var status: Status = .running
    /// Claude Code's id for it, which TaskStop names.
    public var taskID: String?
    /// Where Claude Code writes its output.
    public var outputFile: String?
    public var startedAt: Date?
    public var finishedAt: Date?
    /// "exit code 1", from the notification.
    public var exit: String?

    public init(id: String, description: String, command: String, startedAt: Date? = nil) {
        self.id = id; self.description = description; self.command = command; self.startedAt = startedAt
    }

    public var duration: TimeInterval? {
        guard let startedAt, let finishedAt else { return nil }
        return finishedAt.timeIntervalSince(startedAt)
    }
}

/// Something else Claude starts that runs beside the chat: a workflow (a script running agents of its own), or a
/// monitor (a command it watches, told of each thing that happens).
public struct ClaudeTask: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case workflow, monitor }

    /// The tool call's id; its result and the notification that ends it refer back to it.
    public let id: String
    public let kind: Kind
    public var running = true
    /// Claude Code's id for it, which TaskStop and some notifications name instead.
    public var taskID: String?
    public var startedAt: Date?

    public init(id: String, kind: Kind, startedAt: Date? = nil) { self.id = id; self.kind = kind; self.startedAt = startedAt }
}

/// Token use and turn timing, accumulated from a session transcript.
///
/// One API response is logged as several lines (one per content block), each
/// repeating the same usage, so totals count each message id once.
public struct ClaudeUsage: Sendable, TranscriptReader {
    public var inputTokens = 0
    public var outputTokens = 0
    public var cacheReadTokens = 0
    public var cacheCreationTokens = 0
    /// Size of the context at the latest reply: its input plus cache tokens.
    public var contextTokens = 0
    public var peakContextTokens = 0
    /// What the context holds before the conversation: system prompt, tools, memory files,
    /// skills. Measured from the first reply's context less what you'd sent by then.
    public var baseContextTokens: Int?
    /// Text you'd sent before the first reply, for `baseContextTokens`.
    private var charsBeforeFirstReply = 0
    /// The latest `/context` output in the transcript, and when it came.
    public var contextReport: ContextReport?
    public var contextReportAt: Date?
    /// The savvy-progress mod's flow, from Claude's `progress` calls; nil without one.
    public var savvyFlow: SavvyFlow?
    public var model: String?
    /// The effort Claude last answered at ("low"…"max"), as each reply records it.
    public var effort: String?
    /// Prompts you typed (not tool results, slash-command output or subagent turns).
    public var prompts = 0
    public var lastPromptAt: Date?
    public var lastReplyAt: Date?
    /// When you or the AI last said something. The conversation's file says less: a chat that's only opened again writes in it too.
    public var lastWordAt: Date? { [lastPromptAt, lastReplyAt].compactMap { $0 }.max() }
    public var lastTurnDuration: TimeInterval?
    /// When Claude last finished a turn (its `turn_duration` record).
    public var lastTurnEndAt: Date?
    /// Why Claude's last reply stopped: "end_turn" when it answered, "tool_use" mid-turn.
    public var lastStopReason: String?
    /// Window stated by `/context` or `/model` output in the transcript (latest wins).
    public var declaredWindow: Int?
    /// `declaredWindow` is only what a `/model` switch without "1M" suggests: 200k.
    public var declaredWindowIsGuess = false
    /// Claude Code's focus view (/focus), as its last toggle in the transcript said; nil if never toggled.
    public var focusView: Bool?
    /// Claude's last reply was "login expired": your message went unanswered. False once it answers again.
    public var signedOut = false
    /// From outside the transcript: `~/.claude.json` shows this folder last used the 1M model.
    public var lastUsedWindow: Int?
    /// From outside the transcript: the model's window in Claude Code's model catalog.
    public var catalogWindow: Int?
    /// In launch order. Only the main conversation's; nested ones live in subagent transcripts.
    public var subagents: [ClaudeSubagent] = []
    /// `prompts` when the last subagent was launched: a higher count means a new prompt.
    private var promptsAtLastLaunch = 0
    /// Background shells, in launch order. Finished ones go when a new prompt starts another.
    public var shells: [ClaudeShell] = []
    private var promptsAtLastShell = 0
    /// Workflows and monitors, in launch order.
    public var tasks: [ClaudeTask] = []
    /// TaskStop calls awaiting their result: call id → the task it stops.
    private var pendingStops: [String: String] = [:]
    /// When this Claude process started. A subagent launched before it (the session
    /// was resumed) that never finished won't report back, so it counts as done.
    public var processStart: Date?
    private var seen: Set<String> = []
    /// SendMessage calls awaiting their result; one that resumes a finished subagent runs it again.
    private var pendingMessages: Set<String> = []

    public init(processStart: Date? = nil) { self.processStart = processStart }

    /// Launched before this process and never finished: it will never report back.
    public func isStale(_ a: ClaudeSubagent) -> Bool {
        guard a.status == .running, let start = a.startedAt, let processStart else { return false }
        return start < processStart
    }

    public func isStale(_ s: ClaudeShell) -> Bool {
        guard s.status == .running, let start = s.startedAt, let processStart else { return false }
        return start < processStart
    }

    public func isStale(_ t: ClaudeTask) -> Bool {
        guard t.running, let start = t.startedAt, let processStart else { return false }
        return start < processStart
    }

    /// Claude's last turn ended after the last thing that happened (your prompt, its reply):
    /// it answered, whatever still runs in the background. A turn Claude started itself (an
    /// agent reported back) has no prompt, but its replies come after the previous turn's end.
    public var turnEnded: Bool {
        let lastActivity = [lastPromptAt, lastReplyAt, lastWakeAt].compactMap { $0 }.max()
        if let end = lastTurnEndAt, lastActivity.map({ end >= $0 }) ?? true { return true }
        // Claude Code holds a turn's `turn_duration` back until the commands it moved to the
        // background finish, so a turn that left shells running has none yet. Its last reply
        // still says the turn ended, if no prompt came after it.
        guard lastStopReason == "end_turn", let reply = lastReplyAt else { return false }
        return [lastPromptAt, lastWakeAt].compactMap { $0 }.max().map { reply >= $0 } ?? true
    }

    /// Background shells and agents still running (not ones a resume left behind).
    public var runningShells: Int { shells.filter { $0.status == .running && !isStale($0) }.count }
    public var runningAgents: Int { subagents.filter { $0.status == .running && !isStale($0) }.count }
    public func running(_ kind: ClaudeTask.Kind) -> Int { tasks.filter { $0.kind == kind && $0.running && !isStale($0) }.count }

    /// What runs beside the chat now, counted: ["1 shell", "2 agents"].
    public var runningNow: [String] {
        [(runningShells, "shell"), (runningAgents, "agent"), (running(.workflow), "workflow"), (running(.monitor), "monitor")]
            .compactMap { count, name in count == 0 ? nil : "\(count) \(name)\(count == 1 ? "" : "s")" }
    }

    /// Claude woke itself up: a background shell or agent reported back while it was idle.
    public var lastWakeAt: Date?
    /// When it goes on by itself (a /loop between two rounds), as it last said.
    public var wakesAt: Date?

    public var totalTokens: Int { inputTokens + outputTokens + cacheReadTokens + cacheCreationTokens }

    public enum WindowSource: Sendable { case declared, observed, catalog, lastUsed, assumed }

    /// Replies log the model without its "[1m]" suffix, so the window comes from,
    /// in order: `/context` or `/model` output, a context already past 200k, Claude
    /// Code's model catalog (some models have 1M without the suffix), the folder's
    /// last-used model, else an assumed 200k.
    public var contextWindow: (tokens: Int, source: WindowSource) {
        if let declaredWindow {
            if declaredWindowIsGuess, let catalogWindow { return (catalogWindow, .catalog) }
            return (declaredWindow, .declared)
        }
        if peakContextTokens > 200_000 { return (1_000_000, .observed) }
        if let catalogWindow, catalogWindow >= lastUsedWindow ?? 0 { return (catalogWindow, .catalog) }
        if let lastUsedWindow { return (lastUsedWindow, .lastUsed) }
        return (200_000, .assumed)
    }

    public static let words = ["\"assistant\"", "\"user\"", "\"turn_duration\"", "\"local_command\"",
                               "\"queue-operation\"", "\"queued_command\"", "\"compact_boundary\""].map { Array($0.utf8) }

    public mutating func ingest(_ obj: [String: Any]) {
        guard let type = obj["type"] as? String else { return }
        let sidechain = obj["isSidechain"] as? Bool == true
        let time = (obj["timestamp"] as? String).flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }
        switch type {
        case "assistant":
            if !sidechain {
                signedOut = ClaudeAccountStatus.isSignedOutError(obj)
                if signedOut { lastReplyAt = time ?? lastReplyAt }
                if let level = obj["effort"] as? String { effort = level }
                // Another model that says none: not the last one's.
                else if let now = (obj["message"] as? [String: Any])?["model"] as? String, now != "<synthetic>", now != model { effort = nil }
            }
            guard let message = obj["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any] else { return }
            func n(_ k: String) -> Int { usage[k] as? Int ?? 0 }
            let id = message["id"] as? String ?? UUID().uuidString
            if seen.insert(id).inserted {
                inputTokens += n("input_tokens")
                outputTokens += n("output_tokens")
                cacheReadTokens += n("cache_read_input_tokens")
                cacheCreationTokens += n("cache_creation_input_tokens")
            }
            guard !sidechain else { return }
            for block in message["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "tool_use"
                && ["Agent", "Task"].contains(block["name"] as? String ?? "") {
                guard let id = block["id"] as? String, !subagents.contains(where: { $0.id == id }) else { continue }
                // A new prompt's first subagent starts a fresh list, if the previous
                // ones all completed. Running or failed ones keep it, so they aren't missed.
                if prompts > promptsAtLastLaunch, subagents.allSatisfy({ $0.status == .completed || isStale($0) }) {
                    subagents.removeAll()
                }
                promptsAtLastLaunch = prompts
                let input = block["input"] as? [String: Any] ?? [:]
                subagents.append(ClaudeSubagent(
                    id: id, description: input["description"] as? String ?? "Subagent",
                    type: input["subagent_type"] as? String,
                    background: input["run_in_background"] as? Bool == true, startedAt: time))
            }
            for block in message["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "tool_use" {
                guard let id = block["id"] as? String else { continue }
                let input = block["input"] as? [String: Any] ?? [:]
                let name = block["name"] as? String ?? ""
                if SavvyFlow.isProgressTool(name) { savvyFlow = SavvyFlow.merge(savvyFlow, input) }
                if ["Agent", "Task"].contains(name), SavvyFlow.isWorker(input["subagent_type"] as? String) {
                    savvyFlow = SavvyFlow.workerStarted(savvyFlow)
                }
                switch name {
                case "SendMessage":
                    pendingMessages.insert(id)
                case "Bash" where input["run_in_background"] as? Bool == true:
                    guard !shells.contains(where: { $0.id == id }) else { continue }
                    if prompts > promptsAtLastShell { shells = shells.filter { $0.status == .running && !isStale($0) } }
                    promptsAtLastShell = prompts
                    let command = input["command"] as? String ?? ""
                    let description = (input["description"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? command
                    shells.append(ClaudeShell(id: id, description: description, command: command, startedAt: time))
                case "Workflow", "Monitor":
                    guard !tasks.contains(where: { $0.id == id }) else { continue }
                    tasks.append(ClaudeTask(id: id, kind: name == "Workflow" ? .workflow : .monitor, startedAt: time))
                case "ScheduleWakeup":
                    if input["stop"] as? Bool == true { wakesAt = nil }
                    else if let time, let delay = (input["delaySeconds"] as? NSNumber)?.doubleValue {
                        wakesAt = time.addingTimeInterval(min(3600, max(60, delay)))
                    }
                case "TaskStop", "KillShell", "KillBash":
                    if let task = input["task_id"] as? String ?? input["shell_id"] as? String { pendingStops[id] = task }
                default:
                    break
                }
            }
            if let m = message["model"] as? String, m != "<synthetic>" { model = m }
            let context = n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens")
            if context > 0 { contextTokens = context; peakContextTokens = max(peakContextTokens, context) }
            if context > 0, baseContextTokens == nil { baseContextTokens = max(0, context - charsBeforeFirstReply / 4) }
            if let time { lastReplyAt = time }
            lastStopReason = message["stop_reason"] as? String
        case "user":
            guard !sidechain else { return }
            if let message = obj["message"] as? [String: Any] { trackSubagents(message["content"], result: obj["toolUseResult"], time: time) }
            if let time, (obj["origin"] as? [String: Any])?["kind"] as? String == "peer" { lastWakeAt = time }
            if baseContextTokens == nil, let message = obj["message"] as? [String: Any] {
                charsBeforeFirstReply += Self.size(of: message["content"])
            }
            guard obj["toolUseResult"] == nil, obj["isMeta"] as? Bool != true,
                  let message = obj["message"] as? [String: Any], Conversation.isTyped(obj) || Self.isTypedPrompt(message["content"]) else { return }
            prompts += 1
            if let time { lastPromptAt = time }
        case "queue-operation":
            // A background subagent that finishes while Claude is mid-turn has its
            // notification queued; the enqueue is the moment it finished.
            if obj["operation"] as? String == "enqueue", let text = obj["content"] as? String {
                finishSubagents(notifications: text, time: time)
            }
        case "attachment":
            // ...and the queued notification is later delivered as an attachment.
            if let a = obj["attachment"] as? [String: Any], a["type"] as? String == "queued_command",
               a["commandMode"] as? String == "task-notification", let text = a["prompt"] as? String {
                finishSubagents(notifications: text, time: time)
            }
        case "system":
            guard !sidechain else { return }
            switch obj["subtype"] as? String {
            case "turn_duration":
                if let ms = obj["durationMs"] as? Double { lastTurnDuration = ms / 1000 }
                if let time { lastTurnEndAt = time }
            case "local_command":
                if let text = obj["content"] as? String {
                    if let w = Self.window(inCommandOutput: text) {
                        declaredWindow = w
                        declaredWindowIsGuess = w == 200_000 && text.contains("Set model to")
                    }
                    if let report = ContextReport.parse(text) { contextReport = report; contextReportAt = time }
                    if text.contains("Focus view enabled") { focusView = true }
                    if text.contains("Focus view disabled") { focusView = false }
                }
            case "compact_boundary":
                // /compact (or auto-compact) shrank the context; the next reply would only
                // say so once you send another prompt. The peak stays: same model, same window.
                if let meta = obj["compactMetadata"] as? [String: Any], let post = meta["postTokens"] as? Int, post > 0 {
                    contextTokens = post
                }
            default:
                break
            }
        default:
            break
        }
    }

    /// Finishes subagents: a regular one by its tool result (status and stats in
    /// `toolUseResult`), a background one by a `<task-notification>` naming its tool call.
    private mutating func trackSubagents(_ content: Any?, result: Any?, time: Date?) {
        let text = (content as? String)
            ?? (content as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n")
        if let text, text.contains("<task-notification>") {
            finishSubagents(notifications: text, time: time)
            if let time { lastWakeAt = time }
            return
        }
        for block in content as? [[String: Any]] ?? [] where block["type"] as? String == "tool_result" {
            guard let toolID = block["tool_use_id"] as? String else { continue }
            let r = result as? [String: Any] ?? [:]
            let isError = block["is_error"] as? Bool == true
            if let i = shells.firstIndex(where: { $0.id == toolID }) {
                if let task = r["backgroundTaskId"] as? String {
                    shells[i].taskID = task
                    shells[i].outputFile = Self.outputFile(in: block["content"])
                    // It starts now: Claude Code can run a reply's calls well after writing them.
                    if let time { shells[i].startedAt = time }
                } else {
                    // It never went to the background: finished (or failed) right away.
                    shells[i].status = isError ? .failed : .completed
                    shells[i].finishedAt = time
                }
                continue
            }
            if let i = tasks.firstIndex(where: { $0.id == toolID }) {
                if !isError, let task = r["taskId"] as? String {
                    tasks[i].taskID = task
                    if let time { tasks[i].startedAt = time }
                } else {
                    tasks[i].running = false // refused, or over already
                }
                continue
            }
            if let task = pendingStops.removeValue(forKey: toolID) {
                if !isError, let i = tasks.firstIndex(where: { $0.taskID == task }) { tasks[i].running = false }
                if !isError, let i = shells.firstIndex(where: { $0.taskID == task }), shells[i].status == .running {
                    shells[i].status = .stopped
                    shells[i].finishedAt = time
                }
                continue
            }
            if pendingMessages.remove(toolID) != nil {
                // SendMessage woke a finished subagent: same card, running again.
                // Its next notification names the original Agent call, as the first did.
                if let agentID = r["resumedAgentId"] as? String ?? r["revivedAgentId"] as? String,
                   let i = subagents.firstIndex(where: { $0.agentID == agentID }), subagents[i].status != .running {
                    subagents[i].status = .running
                    subagents[i].resumedAt = time
                    subagents[i].finishedAt = nil
                }
                continue
            }
            guard let i = subagents.firstIndex(where: { $0.id == toolID }) else { continue }
            if let agentID = r["agentId"] as? String { subagents[i].agentID = agentID }
            if r["status"] as? String == "async_launched" { subagents[i].background = true; continue }
            subagents[i].status = block["is_error"] as? Bool == true || (r["status"] as? String).map({ $0 != "completed" }) == true
                ? .failed : .completed
            subagents[i].finishedAt = time
            if let ms = r["totalDurationMs"] as? Double { subagents[i].duration = ms / 1000 }
            else if let start = subagents[i].resumedAt ?? subagents[i].startedAt, let time { subagents[i].duration = time.timeIntervalSince(start) }
            subagents[i].totalTokens = r["totalTokens"] as? Int
            subagents[i].toolUses = r["totalToolUseCount"] as? Int
        }
    }

    /// Every `<task-notification>` in `text` (several can arrive together). The first
    /// one for a subagent wins, so a queued notification delivered later isn't counted twice.
    private mutating func finishSubagents(notifications text: String, time: Date?) {
        for chunk in text.components(separatedBy: "<task-notification>").dropFirst() {
            // A monitor reports each event as it comes, with no status: only one with a status ends it. Stopped, it's
            // named by its task alone.
            if let i = tasks.firstIndex(where: { $0.id == Self.tag("tool-use-id", in: chunk) })
                ?? Self.tag("task-id", in: chunk).flatMap({ task in tasks.firstIndex { $0.taskID == task } }) {
                if Self.tag("status", in: chunk) != nil { tasks[i].running = false }
                continue
            }
            if let toolID = Self.tag("tool-use-id", in: chunk), let i = shells.firstIndex(where: { $0.id == toolID }) {
                guard shells[i].status == .running else { continue }
                shells[i].status = switch Self.tag("status", in: chunk) {
                case "completed": .completed
                case "killed", "stopped": .stopped
                default: .failed
                }
                shells[i].finishedAt = time
                if let file = Self.tag("output-file", in: chunk) { shells[i].outputFile = file }
                if let summary = Self.tag("summary", in: chunk), let r = summary.range(of: #"exit code -?\d+"#, options: .regularExpression) {
                    shells[i].exit = String(summary[r])
                }
                continue
            }
            guard let toolID = Self.tag("tool-use-id", in: chunk),
                  let i = subagents.firstIndex(where: { $0.id == toolID }),
                  subagents[i].status == .running else { continue }
            subagents[i].status = Self.tag("status", in: chunk) == "completed" ? .completed : .failed
            subagents[i].finishedAt = time
            // The notification's own stats; the timestamps would include the queueing delay.
            if let ms = Self.tag("duration_ms", in: chunk).flatMap(Double.init) { subagents[i].duration = ms / 1000 }
            else if let start = subagents[i].resumedAt ?? subagents[i].startedAt, let time { subagents[i].duration = time.timeIntervalSince(start) }
            subagents[i].totalTokens = Self.tag("subagent_tokens", in: chunk).flatMap { Int($0) }
            subagents[i].toolUses = Self.tag("tool_uses", in: chunk).flatMap { Int($0) }
        }
    }

    /// "Command running in background with ID: b1. Output is being written to: /tmp/…/b1.output. …"
    static func outputFile(in content: Any?) -> String? {
        let text = (content as? String) ?? (content as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
        guard let text, let start = text.range(of: "Output is being written to: ") else { return nil }
        let rest = text[start.upperBound...]
        let end = rest.range(of: ".output")?.upperBound ?? rest.firstIndex(where: \.isWhitespace) ?? rest.endIndex
        return String(rest[..<end])
    }

    private static func tag(_ name: String, in text: String) -> String? {
        guard let open = text.range(of: "<\(name)>"),
              let close = text.range(of: "</\(name)>", range: open.upperBound..<text.endIndex) else { return nil }
        return String(text[open.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Characters of a message's text, and ~6k per image (1.5k tokens).
    private static func size(of content: Any?) -> Int {
        if let s = content as? String { return s.count }
        return (content as? [[String: Any]])?.reduce(0) { sum, block in
            sum + ((block["text"] as? String)?.count ?? (block["type"] as? String == "image" ? 6_000 : 0))
        } ?? 0
    }

    /// `/context` prints "Opus 5.5 (1M context)" and "claude-opus-5-5[1m]"; `/model`
    /// prints "Set model to …". Nil for output that says nothing about the model.
    static func window(inCommandOutput text: String) -> Int? {
        if text.contains("(1M context)") || text.contains("[1m]") { return 1_000_000 }
        if let window = ContextReport.parse(text)?.window, window > 0 { return window } // "395.1k/1m tokens"
        if text.contains("Set model to") || text.contains("Context Usage") { return 200_000 }
        return nil
    }

    /// `model`'s context window in Claude Code's model catalog
    /// (`~/.claude/cache/model-catalog/*.json`), an undocumented file: nil if it isn't as expected.
    public static func catalogWindow(catalogJSON: Data, model: String) -> Int? {
        guard let root = try? JSONSerialization.jsonObject(with: catalogJSON) as? [String: Any],
              let config = (root["catalog"] as? [String: Any])?["config"] as? [String: Any],
              let models = config["models"] as? [[String: Any]],
              // A reply may log the dated id: claude-haiku-4-5-20251001.
              let entry = models.first(where: { ($0["id"] as? String).map { model == $0 || model.hasPrefix($0 + "-20") } ?? false }),
              let window = ((entry["runtime"] as? [String: Any])?["max_input_tokens"] as? NSNumber)?.intValue,
              window > 0 else { return nil }
        return window
    }

    /// Whether `~/.claude.json` shows you told Claude you trust `folder`, or one it's in. Before that, Claude started
    /// there without a question would run what the folder's own settings name.
    public static func isTrusted(claudeJSON: Data, folder: String) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: claudeJSON) as? [String: Any],
              let projects = root["projects"] as? [String: Any] else { return false }
        var at = folder
        while true {
            if (projects[at] as? [String: Any])?["hasTrustDialogAccepted"] as? Bool == true { return true }
            let up = (at as NSString).deletingLastPathComponent
            if up == at || up.isEmpty { return false }
            at = up
        }
    }

    /// Whether `~/.claude.json` shows `folder` last used the 1M variant of `model`.
    /// It's written when a session ends, so it describes the folder's previous session.
    public static func lastUsedWindow(claudeJSON: Data, folder: String, model: String) -> Int? {
        guard let root = try? JSONSerialization.jsonObject(with: claudeJSON) as? [String: Any],
              let projects = root["projects"] as? [String: Any],
              let project = projects[folder] as? [String: Any],
              let usage = project["lastModelUsage"] as? [String: Any] else { return nil }
        if usage["\(model)[1m]"] != nil { return 1_000_000 }
        if usage[model] != nil { return 200_000 }
        return nil
    }

    /// Text you typed: not a tool result, and not the `<command-…>` / `<local-command-…>`
    /// wrappers Claude Code logs for slash commands.
    private static func isTypedPrompt(_ content: Any?) -> Bool {
        if let s = content as? String {
            let t = Conversation.unwrapPastes(s).trimmingCharacters(in: .whitespacesAndNewlines)
            return !t.isEmpty && !t.hasPrefix("<")
        }
        guard let blocks = content as? [[String: Any]] else { return false }
        let types = blocks.compactMap { $0["type"] as? String }
        guard !types.contains("tool_result") else { return false }
        return blocks.contains { ($0["type"] as? String) == "text"
            && !(($0["text"] as? String).map { Conversation.unwrapPastes($0).trimmingCharacters(in: .whitespacesAndNewlines) }?
                .hasPrefix("<") ?? true) }
    }
}

extension ClaudeUsage: Equatable {
    public static func == (a: Self, b: Self) -> Bool {
        a.inputTokens == b.inputTokens && a.outputTokens == b.outputTokens
            && a.cacheReadTokens == b.cacheReadTokens && a.cacheCreationTokens == b.cacheCreationTokens
            && a.contextTokens == b.contextTokens && a.peakContextTokens == b.peakContextTokens
            && a.baseContextTokens == b.baseContextTokens && a.contextReport == b.contextReport && a.savvyFlow == b.savvyFlow
            && a.model == b.model && a.prompts == b.prompts && a.lastPromptAt == b.lastPromptAt
            && a.lastReplyAt == b.lastReplyAt && a.lastStopReason == b.lastStopReason && a.lastWakeAt == b.lastWakeAt && a.wakesAt == b.wakesAt && a.lastTurnDuration == b.lastTurnDuration && a.lastTurnEndAt == b.lastTurnEndAt
            && a.declaredWindow == b.declaredWindow && a.lastUsedWindow == b.lastUsedWindow && a.catalogWindow == b.catalogWindow
            && a.declaredWindowIsGuess == b.declaredWindowIsGuess && a.focusView == b.focusView && a.signedOut == b.signedOut
            && a.subagents == b.subagents && a.shells == b.shells && a.tasks == b.tasks
    }
}

/// Everything the UI needs about the Claude session in a tab.
public struct AgentSnapshot: Equatable, Sendable {
    public var status: AgentStatus
    public var waitingFor: String?
    public var title: String?
    /// As its file has it: what came from a linked chat says so on its first line.
    public var lastPrompt: String?
    /// The same, to show you.
    public var asked: String? { lastPrompt.map { ChatLink.read($0).text } }
    public var prNumber: String?
    public var prURL: String?
    public var sessionID: String?
    public var startedAt: Date?
    /// Started with --resume / --continue: the transcript predates this process.
    public var resumed = false
    public var usage: ClaudeUsage?
    /// What it answers with, as its app says when it starts: for what no answer has said yet.
    public var starts: ModelInUse?
    /// The session transcript; its subagents' transcripts are in `<name>/subagents/`.
    public var transcriptPath: String?
    /// Claude's working folder, from its session file.
    public var cwd: String?
    /// Where it works by now, when that's known: its project's other copy, say.
    public var workFolder: String?
    /// Claude answered, but what it started (agents, shells, a workflow, a monitor) still runs beside the chat.
    public var backgroundWork = false
    /// The AI answering, when it isn't Claude (its session read through `AIMirror`).
    public var ai: AIProvider?
    /// It carries on an earlier conversation that Shannon hasn't found or read yet: Chat isn't empty, it's early.
    public var readingBack = false
    /// What its app said on its screen before the conversation began ("MCP server failed to start").
    public var notices: [AIScreen.Notice] = []

    /// The model that answers: its last answer's, or the one it starts with.
    public var model: String? { usage?.model ?? starts?.model }
    public var effort: String? { usage?.effort ?? starts?.effort }

    /// When something was last said in it. Its file's date only for one that began here: an AI that opens an old
    /// conversation again writes in it before anyone says a word. Nil is better than that date.
    public func lastWord(fileChanged: Date?) -> Date? { usage?.lastWordAt ?? (resumed ? nil : fileChanged) }

    /// "2 shells and 1 agent still running", when Claude answered with work left running.
    public var backgroundSummary: String? {
        guard backgroundWork else { return nil }
        let parts = usage?.runningNow ?? []
        guard let last = parts.last else { return "a shell still running" }
        let list = parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
        return list + " still running"
    }

    public init(status: AgentStatus, title: String? = nil, lastPrompt: String? = nil,
                prNumber: String? = nil, prURL: String? = nil, sessionID: String? = nil) {
        self.status = status; self.title = title; self.lastPrompt = lastPrompt
        self.prNumber = prNumber; self.prURL = prURL; self.sessionID = sessionID
    }

    /// Priority: /rename > AI title > agent name > non-derived session name > terminal title.
    public static func make(record: ClaudeSessionRecord?, transcript: ClaudeTranscriptState?,
                            terminalTitle: (status: AgentStatus, title: String)?,
                            usage: ClaudeUsage? = nil, arguments: [String] = []) -> AgentSnapshot? {
        guard var status = record?.agentStatus ?? terminalTitle?.status else { return nil }
        // The session file says "shell" after a turn ended with a background shell left
        // running (older versions also while Claude ran a command). The first is an answer:
        // the shells are their own work, shown apart, and don't keep the session working.
        // Same for "busy" while only background agents run: Claude Code counts them as the
        // session working, but its turn is over and the agents report back on their own. A workflow or a
        // monitor is the same, whichever way the file puts it.
        let tasks = (usage?.running(.workflow) ?? 0) + (usage?.running(.monitor) ?? 0)
        let backgroundWork = usage?.turnEnded == true && (record?.status == "shell"
            || (record?.status == "busy" && (usage?.runningAgents ?? 0) + tasks > 0)
            || (record?.status == "idle" && tasks > 0))
        if backgroundWork { status = .idle }
        let candidates: [String?] = [transcript?.customTitle, transcript?.aiTitle, transcript?.agentName,
                                     record?.meaningfulName, terminalTitle?.title]
        let title = candidates.lazy.compactMap { $0 }.first { !$0.isEmpty && $0 != "Claude Code" }
        var snap = AgentSnapshot(status: status, title: title, lastPrompt: transcript?.lastPrompt,
                             prNumber: transcript?.prNumber, prURL: transcript?.prURL,
                             sessionID: record?.sessionId)
        if status == .waiting { snap.waitingFor = record?.waitingFor }
        snap.startedAt = record?.startDate
        snap.cwd = record?.cwd
        snap.workFolder = transcript?.folder
        snap.usage = usage
        snap.backgroundWork = backgroundWork
        snap.resumed = arguments.contains { ["--resume", "-r", "--continue", "-c"].contains($0) }
        return snap
    }
}

/// A Claude Code session that was running in a tab, persisted with the layout so
/// it can be resumed after the app restarts.
public struct AgentSessionRef: Codable, Hashable, Sendable {
    public var sessionID: String
    public var title: String?
    /// argv of the original `claude` invocation, e.g. ["claude", "--dangerously-skip-permissions"].
    public var arguments: [String]
    /// Claude's own folder. `--resume` only finds a session from its project folder,
    /// which inside tmux needn't be the tab's.
    public var cwd: String?

    /// Claude started but nothing was said yet: Claude Code keeps no conversation until the first message, so
    /// there's none to resume, and coming back starts Claude afresh, with the same flags. Not saved.
    public var empty = false

    /// Another AI's session (nil: Claude's), and the command its app starts with (with its key, if any).
    public var ai: AIProvider?
    public var launch: String?

    /// It stopped while Shannon was open: you ended it, or it couldn't go on (signed out, no connection). Offered
    /// where it was, and never started again by itself.
    public var ended: Bool?

    private enum CodingKeys: String, CodingKey { case sessionID, title, arguments, cwd, ai, launch, ended }

    /// ChatGPT, Grok or Gemini, open but with nothing said yet: it has no conversation, nor an id for one.
    public static func unsaid(_ ai: AIProvider, launch: String?, cwd: String?) -> AgentSessionRef {
        var ref = AgentSessionRef(sessionID: "", title: nil, arguments: [], cwd: cwd)
        ref.ai = ai
        ref.launch = launch
        return ref
    }

    /// No conversation to go back to: it starts anew.
    public var startsAfresh: Bool { empty || sessionID.isEmpty }

    public init(sessionID: String, title: String?, arguments: [String], cwd: String? = nil) {
        self.sessionID = sessionID; self.title = title; self.arguments = arguments; self.cwd = cwd
    }

    /// Whether Claude Code kept this conversation: `<config>/projects/<folder>/<id>.jsonl`, in whichever folder.
    public func hasTranscript(in projects: URL) -> Bool {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        return folders.contains { fm.fileExists(atPath: $0.appendingPathComponent(sessionID + ".jsonl").path) }
    }

    /// Flags that pick a session or make the run non-interactive; dropped before
    /// adding `--resume <id>`. Value-taking ones also drop their value.
    static let dropWithValue: Set<String> = ["--resume", "-r", "--session-id", "--from-pr"]
    static let dropAlone: Set<String> = ["--continue", "-c", "--fork-session"]

    /// Shell command line that resumes this session with the original flags,
    /// e.g. `claude --dangerously-skip-permissions --resume 9b4e…`.
    public var resumeCommand: String {
        if let ai, ai != .claude {
            let base = launch ?? ai.programs[0]
            guard !startsAfresh else { return base }
            let id = Self.shellQuote(sessionID)
            switch ai {
            case .openai: return "\(base) resume \(id)"
            case .grok: return "\(base) -r \(id)"
            case .antigravity: return "\(base) --conversation \(id)"
            default: return "\(base) --resume \(id)"
            }
        }
        var args = arguments.isEmpty ? ["claude"] : arguments
        let program = args.removeFirst()
        var kept: [String] = []
        var i = 0
        while i < args.count {
            let a = args[i]
            let name = a.split(separator: "=", maxSplits: 1).first.map(String.init) ?? a
            if Self.dropWithValue.contains(name) {
                // `--resume id` consumes the next arg unless it is `--resume=id` or the value is absent.
                if !a.contains("="), i + 1 < args.count, !args[i + 1].hasPrefix("-") { i += 1 }
            } else if !Self.dropAlone.contains(a) {
                kept.append(a)
            }
            i += 1
        }
        // A `claude "some prompt"` positional would start a new turn; drop plain positionals.
        kept = kept.enumerated().filter { idx, a in
            a.hasPrefix("-") || (idx > 0 && kept[idx - 1].hasPrefix("--") && !kept[idx - 1].contains("="))
        }.map(\.element)
        let base = program == "claude" || program.hasSuffix("/claude") || program.first?.isNumber == true ? "claude" : program
        return ([base] + kept + (startsAfresh ? [] : ["--resume", sessionID])).map(Self.shellQuote).joined(separator: " ")
    }

    public static func shellQuote(_ s: String) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./=:@,+%"))
        if !s.isEmpty, s.unicodeScalars.allSatisfy({ safe.contains($0) }) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// A subagent's transcript as lines for a mini terminal, in Claude Code's own style:
/// its instructions, what it says, and each tool call with the start of its result.
public struct SubagentActivity: Equatable, Sendable, TranscriptReader {
    public enum Entry: Equatable, Sendable {
        case task(String)
        case text(String)
        case tool(id: String, name: String, summary: String, result: String?, isError: Bool)
    }

    public private(set) var entries: [Entry] = []
    public private(set) var model: String?
    /// Its latest report through the savvy-progress mod's `step` tool.
    public private(set) var step: SavvyStep?
    /// Its context at its latest model call.
    public private(set) var contextTokens = 0

    public init() {}

    static let resultLines = 6

    public static let words = ["\"assistant\"", "\"user\""].map { Array($0.utf8) }

    public mutating func ingest(_ obj: [String: Any]) {
        guard let type = obj["type"] as? String, let message = obj["message"] as? [String: Any] else { return }
        let content = message["content"]
        switch type {
        case "assistant":
            if let m = message["model"] as? String, m != "<synthetic>" { model = m }
            if let usage = message["usage"] as? [String: Any] {
                let n = { (k: String) in usage[k] as? Int ?? 0 }
                let context = n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens")
                if context > 0 { contextTokens = context }
            }
            for block in content as? [[String: Any]] ?? [] {
                switch block["type"] as? String {
                case "text":
                    if let t = (block["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                        entries.append(.text(t))
                    }
                case "tool_use":
                    guard let id = block["id"] as? String, let name = block["name"] as? String else { continue }
                    if SavvyFlow.isStepTool(name) { step = SavvyStep.merge(step, block["input"] as? [String: Any] ?? [:]) }
                    entries.append(.tool(id: id, name: name, summary: Self.summary(name, block["input"] as? [String: Any] ?? [:]),
                                         result: nil, isError: false))
                default:
                    break
                }
            }
        case "user":
            if let s = content as? String {
                // The first user line is the task Claude gave the subagent.
                if entries.isEmpty { entries.append(.task(s.trimmingCharacters(in: .whitespacesAndNewlines))) }
                return
            }
            for block in content as? [[String: Any]] ?? [] where block["type"] as? String == "tool_result" {
                guard let id = block["tool_use_id"] as? String,
                      let i = entries.lastIndex(where: { if case .tool(id, _, _, _, _) = $0 { true } else { false } }),
                      case .tool(_, let name, let summary, _, _) = entries[i] else { continue }
                entries[i] = .tool(id: id, name: name, summary: summary,
                                   result: Self.firstLines(Self.text(of: block["content"])),
                                   isError: block["is_error"] as? Bool == true)
            }
        default:
            break
        }
    }

    /// What goes in the parentheses: `Bash(git status)`, `Read(Sources/App.swift)`.
    static func summary(_ tool: String, _ input: [String: Any]) -> String {
        func s(_ k: String) -> String? { (input[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        let raw: String? = switch tool {
        case "Bash": s("command")
        case "Read", "Edit", "Write", "NotebookEdit": s("file_path").map { ($0 as NSString).abbreviatingWithTildeInPath }
        case "Grep", "Glob": s("pattern")
        case "WebFetch": s("url")
        case "WebSearch": s("query")
        case "Agent", "Task": s("description")
        default: input.values.lazy.compactMap { $0 as? String }.first
        }
        let one = (raw ?? "").replacingOccurrences(of: "\n", with: " ⏎ ")
        return one.count > 160 ? String(one.prefix(160)) + "…" : one
    }

    static func text(of content: Any?) -> String {
        if let s = content as? String { return s }
        return (content as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    static func firstLines(_ s: String) -> String {
        var text = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "(no output)" }
        // By bytes, as results are long. "\r\n" is one character to Swift, which ends no line here.
        return text.withUTF8 { bytes in
            var head: [String] = [], start = 0, count = 1
            func take(to end: Int) {
                let line = String(decoding: bytes[start..<end], as: UTF8.self)
                head.append(line.count > 200 ? line.prefix(200) + "…" : line)
            }
            for i in bytes.indices where bytes[i] == UInt8(ascii: "\n") && (i == 0 || bytes[i - 1] != UInt8(ascii: "\r")) {
                if head.count < resultLines { take(to: i) }
                start = i + 1
                count += 1
            }
            if head.count < resultLines { take(to: bytes.count) }
            if count > resultLines { head.append("… +\(count - resultLines) lines") }
            return head.joined(separator: "\n")
        }
    }
}

/// Claude Code's `viewMode` setting ("default", "verbose" or "focus"): the view a session
/// starts in. Project settings win over your own, as in Claude Code.
public enum ClaudeViewMode {
    public static func startsFocused(cwd: String?, home: String = NSHomeDirectory()) -> Bool {
        var files = [home + "/.claude/settings.json"]
        if let cwd { files += [cwd + "/.claude/settings.json", cwd + "/.claude/settings.local.json"] }
        var mode: String?
        for file in files {
            guard let data = FileManager.default.contents(atPath: file),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let m = obj["viewMode"] as? String else { continue }
            mode = m
        }
        return mode == "focus"
    }
}
