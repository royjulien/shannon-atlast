import Foundation

/// The AI in a pane: how it's doing, and what's known of its chat.
public struct AgentSnapshot: Equatable, Sendable {
    public var status: AgentStatus
    /// What it waits for, when it does.
    public var waitingFor: String?
    public var title: String?
    /// As its file has it: what came from a linked chat says so on its first line.
    public var lastPrompt: String?
    /// The same, to show you.
    public var asked: String? { lastPrompt.map { ChatLink.read($0).text } }
    public var prNumber: String?
    public var prURL: String?
    public var sessionID: String?
    /// When its app was started.
    public var startedAt: Date?
    /// It was started in a conversation there was already.
    public var resumed = false
    public var usage: ClaudeUsage?
    /// What it answers with, as its app says when it starts: for what no answer has said yet.
    public var starts: ModelInUse?
    /// The chat's file. What its agents did is in a folder beside it, `<name>/subagents/`.
    public var transcriptPath: String?
    /// The folder it was started in.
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
        let parts = usage?.side.runningNow ?? []
        guard let last = parts.last else { return "a shell still running" }
        let list = parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
        return list + " still running"
    }

    public init(status: AgentStatus, title: String? = nil, lastPrompt: String? = nil, sessionID: String? = nil) {
        self.status = status
        self.title = title
        self.lastPrompt = lastPrompt
        self.sessionID = sessionID
    }

    /// A Claude, by what its session's file, its chat's and its terminal's title say; nil when none says how it's doing.
    public init?(record: ClaudeSessionRecord?, transcript: ClaudeTranscriptState?, terminal: ClaudeTitle?,
                 usage: ClaudeUsage? = nil, arguments: [String] = []) {
        guard let said = record?.status ?? terminal?.status else { return nil }
        // Claude Code calls itself at work as long as anything it started is. Once it has answered, that's work beside
        // the chat: you can go on.
        let leftBehind = usage?.turnEnded == true && Self.isOnlyBeside(record?.state, usage?.side ?? SideWork())
        // "Claude Code" is what a chat is called before it has a name.
        let names = (transcript?.titles ?? []) + [record?.givenName, terminal?.name].compactMap { $0 }
        self.init(status: leftBehind ? .idle : said, title: names.first { !["", "Claude Code"].contains($0) },
                  lastPrompt: transcript?.lastPrompt, sessionID: record?.id)
        backgroundWork = leftBehind
        waitingFor = status == .waiting ? record?.waitingFor : nil
        (prNumber, prURL) = (transcript?.prNumber, transcript?.prURL)
        (cwd, workFolder) = (record?.folder, transcript?.folder)
        startedAt = record?.startedAt
        resumed = !Set(arguments).isDisjoint(with: ["-c", "-r", "--continue", "--resume"])
        self.usage = usage
    }

    /// What the session's file says once a turn is over, with this left running: "shell" for a command, "busy" for
    /// agents, and either that or "idle" for a workflow or a monitor.
    private static func isOnlyBeside(_ state: String?, _ side: SideWork) -> Bool {
        let watching = side.running(.workflow) + side.running(.monitor) > 0
        return switch state {
        case "shell": true
        case "busy": watching || side.runningAgents > 0
        case "idle": watching
        default: false
        }
    }
}
