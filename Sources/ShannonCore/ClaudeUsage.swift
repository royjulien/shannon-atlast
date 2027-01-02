import Foundation

/// How a chat with Claude goes, by its file: whose turn it is, what the answers took, how full Claude's memory is, and
/// what runs beside.
public struct ClaudeUsage: Equatable, Sendable, TranscriptReader {
    /// What answers took. The cache is what Claude has read before and needn't take in anew.
    public struct Tokens: Equatable, Sendable {
        public var input = 0, output = 0, cacheRead = 0, cacheWritten = 0

        public init() {}

        init(_ usage: Fields) {
            input = usage.whole("input_tokens") ?? 0
            output = usage.whole("output_tokens") ?? 0
            cacheRead = usage.whole("cache_read_input_tokens") ?? 0
            cacheWritten = usage.whole("cache_creation_input_tokens") ?? 0
        }

        /// Everything Claude had in front of it.
        public var context: Int { input + cacheRead + cacheWritten }
        public var total: Int { context + output }

        static func += (sum: inout Tokens, more: Tokens) {
            sum.input += more.input
            sum.output += more.output
            sum.cacheRead += more.cacheRead
            sum.cacheWritten += more.cacheWritten
        }
    }

    // MARK: What the answers took

    /// All of them, its agents' too.
    public var tokens = Tokens()
    /// An answer is written on several lines, a block on each, and every one repeats what the whole of it took.
    @Notes private var counted: Set<String> = []
    public var model: String?
    /// The effort Claude last answered at ("low"…"max"), as each reply records it.
    public var effort: String?

    // MARK: Its memory

    /// What it holds now, and the most it ever did.
    public var contextTokens = 0
    public var peakContextTokens = 0
    /// What it held before anything was said (Claude Code's own instructions, tools, skills), guessed from the first
    /// answer less what you'd written.
    public var baseContextTokens: Int?
    @Notes private var writtenBeforeFirstAnswer = 0
    /// The latest `/context` output in the transcript, and when it came.
    public var contextReport: ContextReport?
    public var contextReportAt: Date?
    /// How much it can hold, as `/context` or `/model` last said.
    public var declaredWindow: Int?
    /// `/model` named a model and not its size.
    public var declaredWindowIsGuess = false
    /// The same from outside the chat: Claude Code's list of models, and what the folder was last used with.
    public var catalogWindow: Int?
    public var lastUsedWindow: Int?

    // MARK: Turns

    /// Messages you wrote.
    public var prompts = 0
    public var lastPromptAt: Date?
    public var lastReplyAt: Date?
    /// When you or the AI last said something. The conversation's file says less: a chat that's only opened again writes in it too.
    public var lastWordAt: Date? { [lastPromptAt, lastReplyAt].compactMap { $0 }.max() }
    /// Something beside the chat reported back, and Claude took it up by itself.
    public var lastWakeAt: Date?
    /// When it goes on by itself (a /loop between two rounds), as it last said.
    public var wakesAt: Date?
    /// Claude Code notes when a turn is over, and how long it was.
    public var lastTurnEndAt: Date?
    public var lastTurnDuration: TimeInterval?
    /// How the last answer ended: "end_turn", or "tool_use" when it goes on.
    public var lastStopReason: String?
    /// Claude's last reply was "login expired": your message went unanswered. False once it answers again.
    public var signedOut = false
    /// Claude Code's focus view (/focus), as its last toggle in the transcript said; nil if never toggled.
    public var focusView: Bool?
    /// The savvy-progress mod's flow, from Claude's `progress` calls; nil without one.
    public var savvyFlow: SavvyFlow?

    /// Its agents, the commands it left running, and the rest.
    public var side: SideWork

    public init(processStart: Date? = nil) { side = SideWork(claudeStartedAt: processStart) }

    // MARK: - What it comes to

    /// Claude has answered, and nothing has happened since.
    public var turnEnded: Bool {
        let begun = [lastPromptAt, lastWakeAt].compactMap { $0 }.max() ?? .distantPast
        if let lastTurnEndAt, lastTurnEndAt >= max(begun, lastReplyAt ?? .distantPast) { return true }
        // The end of a turn that left commands running is only noted once those are done. Its last answer says it before.
        return lastStopReason == "end_turn" && lastReplyAt.map { $0 >= begun } == true
    }

    public enum WindowSource: Sendable { case declared, observed, catalog, lastUsed, assumed }

    static let usualWindow = 200_000, longWindow = 1_000_000

    /// How much it can hold, and how that's known. Answers name the model without saying which size of it they came from.
    public var contextWindow: (tokens: Int, source: WindowSource) {
        if let declaredWindow, !declaredWindowIsGuess || catalogWindow == nil { return (declaredWindow, .declared) }
        if declaredWindow == nil {
            // More than fits in the usual one.
            if peakContextTokens > Self.usualWindow { return (Self.longWindow, .observed) }
            if let lastUsedWindow, lastUsedWindow > catalogWindow ?? 0 { return (lastUsedWindow, .lastUsed) }
        }
        return catalogWindow.map { ($0, .catalog) } ?? (Self.usualWindow, .assumed)
    }

    /// The one that answered; Claude Code writes some answers itself, and calls that "<synthetic>".
    static func model(of message: Fields) -> String? { message.text("model").flatMap { $0 == "<synthetic>" ? nil : $0 } }

    // MARK: - Reading

    public static let words = ["assistant", "user", "turn_duration", "local_command", "compact_boundary", "queue-operation", "queued_command"]
        .map { Array("\"\($0)\"".utf8) }

    public mutating func ingest(_ line: [String: Any]) {
        let entry = Fields(line)
        // An agent's own lines, in older versions of Claude Code.
        let isAgents = entry.isOn("isSidechain")
        switch entry.text("type") {
        case "assistant":
            let message = entry["message"], took = message.has("usage") ? Tokens(message["usage"]) : nil
            if let took, counted.insert(message.text("id") ?? UUID().uuidString).inserted { tokens += took }
            guard !isAgents else { return }
            noteWhoAnswered(entry, message)
            if let took { answered(message, took: took, at: entry.time) }
        case "user" where !isAgents: written(entry)
        case "system" where !isAgents: noted(entry)
        // What a job tells while Claude is busy waits in a queue: it's written when it comes, and again when Claude gets it.
        case "queue-operation":
            if entry.text("operation") == "enqueue", let text = entry.text("content") { side.told(text, at: entry.time) }
        case "attachment":
            let given = entry["attachment"]
            if given.text("type") == "queued_command", given.text("commandMode") == "task-notification", let text = given.text("prompt") {
                side.told(text, at: entry.time)
            }
        default: break
        }
    }

    private mutating func noteWhoAnswered(_ entry: Fields, _ message: Fields) {
        signedOut = ClaudeAccountStatus.isSignedOutError(entry.all)
        if signedOut { lastReplyAt = entry.time ?? lastReplyAt }
        if let level = entry.text("effort") { effort = level }
        // Another model that says none: not the last one's.
        else if let now = Self.model(of: message), now != model { effort = nil }
    }

    private mutating func answered(_ message: Fields, took: Tokens, at time: Date?) {
        for call in message.list("content") where call.text("type") == "tool_use" {
            guard let id = call.text("id") else { continue }
            let tool = call.text("name") ?? "", input = call["input"]
            side.called(tool, id: id, with: input, at: time, asked: prompts)
            if SavvyFlow.isProgressTool(tool) { savvyFlow = SavvyFlow.merge(savvyFlow, input.all) }
            if ["Agent", "Task"].contains(tool), SavvyFlow.isWorker(input.text("subagent_type")) { savvyFlow = SavvyFlow.workerStarted(savvyFlow) }
            if tool == "ScheduleWakeup" { wakesLater(input, from: time) }
        }
        model = Self.model(of: message) ?? model
        if took.context > 0 {
            contextTokens = took.context
            peakContextTokens = max(peakContextTokens, contextTokens)
            // Four characters to a token, about.
            baseContextTokens = baseContextTokens ?? max(0, contextTokens - writtenBeforeFirstAnswer / 4)
        }
        lastReplyAt = time ?? lastReplyAt
        lastStopReason = message.text("stop_reason")
    }

    private mutating func wakesLater(_ input: Fields, from time: Date?) {
        if input.isOn("stop") { wakesAt = nil }
        else if let time, let delay = (input.all["delaySeconds"] as? NSNumber)?.doubleValue { wakesAt = time + min(3600, max(60, delay)) }
    }

    /// A line on your side of the chat, which has more than what you write: tools' results, jobs' notices, commands.
    private mutating func written(_ entry: Fields) {
        let content = entry["message"].all["content"], time = entry.time
        if let text = Fields.text(in: content), text.contains(SideWork.notice) {
            side.told(text, at: time)
            lastWakeAt = time ?? lastWakeAt
        } else {
            for block in Fields.list(content) { side.ended(block, entry["toolUseResult"], at: time) }
        }
        if entry["origin"].text("kind") == "peer" { lastWakeAt = time ?? lastWakeAt }
        if baseContextTokens == nil { writtenBeforeFirstAnswer += Self.length(of: content) }
        guard entry.all["toolUseResult"] == nil, !entry.isOn("isMeta"), entry.has("message"),
              Conversation.isTyped(entry.all) || Self.isYours(content) else { return }
        prompts += 1
        lastPromptAt = time ?? lastPromptAt
    }

    /// Claude Code's own notes.
    private mutating func noted(_ entry: Fields) {
        switch entry.text("subtype") {
        case "turn_duration":
            lastTurnDuration = entry.number("durationMs").map { $0 / 1000 } ?? lastTurnDuration
            lastTurnEndAt = entry.time ?? lastTurnEndAt
        case "local_command":
            guard let text = entry.text("content") else { return }
            if let window = Self.window(inCommandOutput: text) {
                declaredWindow = window
                declaredWindowIsGuess = window == Self.usualWindow && text.contains("Set model to")
            }
            if let report = ContextReport.parse(text) { (contextReport, contextReportAt) = (report, entry.time) }
            if text.contains("Focus view enabled") { focusView = true }
            if text.contains("Focus view disabled") { focusView = false }
        case "compact_boundary":
            // Its memory was summed up, and the next answer would be the first to show it. The most it held stays:
            // that's how its size is known.
            if let left = entry["compactMetadata"].whole("postTokens"), left > 0 { contextTokens = left }
        default: break
        }
    }

    /// What a command's output says of the size of the model's memory, `/context`'s or `/model`'s; nil when nothing.
    static func window(inCommandOutput text: String) -> Int? {
        if ["(1M context)", "[1m]"].contains(where: text.contains) { return longWindow }
        if let window = ContextReport.parse(text)?.window, window > 0 { return window }
        return ["Set model to", "Context Usage"].contains(where: text.contains) ? usualWindow : nil
    }

    /// In characters; an image counts for about 1,500 tokens.
    private static func length(of content: Any?) -> Int {
        if let text = content as? String { return text.count }
        return Fields.list(content).map { $0.text("text")?.count ?? ($0.text("type") == "image" ? 6000 : 0) }.reduce(0, +)
    }

    /// You wrote it: a command's and its output's are in tags.
    private static func isYours(_ content: Any?) -> Bool {
        func bare(_ text: String) -> String { Conversation.unwrapPastes(text).trimmingCharacters(in: .whitespacesAndNewlines) }
        if let text = (content as? String).map(bare) { return !text.isEmpty && !text.hasPrefix("<") }
        let blocks = Fields.list(content)
        return !blocks.contains { $0.text("type") == "tool_result" }
            && blocks.contains { $0.text("type") == "text" && $0.text("text").map { !bare($0).hasPrefix("<") } == true }
    }
}
