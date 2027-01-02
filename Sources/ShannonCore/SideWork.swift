import Foundation

/// Something Claude starts that runs beside the chat, and reports back when it's over.
public protocol SideJob: Identifiable, Equatable, Sendable {
    /// The call that started it: its result, and what's told about it later, name that.
    var id: String { get }
    var isRunning: Bool { get }
    var startedAt: Date? { get }
}

/// An agent of Claude's (its Agent tool).
public struct ClaudeSubagent: SideJob {
    public enum Status: String, Sendable { case running, completed, failed }

    public let id: String
    /// Its own name, by which Claude can write to it again.
    public var agentID: String?
    public var description: String
    public var type: String?
    /// Claude goes on meanwhile.
    public var background: Bool
    public var status: Status
    public var startedAt: Date?
    /// Claude wrote to it after it was done: it works again since then.
    public var resumedAt: Date?
    /// What it took, once it's done.
    public var duration: TimeInterval?
    public var toolUses: Int?
    public var totalTokens: Int?
    public var finishedAt: Date?

    public var isRunning: Bool { status == .running }

    public init(id: String, description: String, type: String? = nil, background: Bool = false, status: Status = .running, startedAt: Date? = nil) {
        (self.id, self.description, self.type) = (id, description, type)
        (self.background, self.status, self.startedAt) = (background, status, startedAt)
    }

    fileprivate mutating func finish(_ how: Status, at time: Date?, took milliseconds: Double?, tokens: Int?, tools: Int?) {
        status = how
        finishedAt = time
        if let milliseconds { duration = milliseconds / 1000 }
        else if let time, let began = resumedAt ?? startedAt { duration = time.timeIntervalSince(began) }
        (totalTokens, toolUses) = (tokens, tools)
    }
}

/// A command Claude left running: a server, a long run of tests.
public struct ClaudeShell: SideJob {
    public enum Status: String, Sendable { case running, completed, failed, stopped }

    public let id: String
    /// What Claude calls it to stop it.
    public var taskID: String?
    public var description: String
    public var command: String
    /// The file with what it prints.
    public var outputFile: String?
    public var status: Status = .running
    public var startedAt: Date?
    public var finishedAt: Date?
    /// How it ended, when that was said: "exit code 1".
    public var exit: String?

    public var isRunning: Bool { status == .running }
    public var duration: TimeInterval? { startedAt.flatMap { finishedAt?.timeIntervalSince($0) } }

    public init(id: String, description: String, command: String, startedAt: Date? = nil) {
        (self.id, self.description, self.command, self.startedAt) = (id, description, command, startedAt)
    }

    fileprivate mutating func finish(_ how: Status, at time: Date?) { (status, finishedAt) = (how, time) }
}

/// Something else it starts: a workflow (a script running agents of its own), or a monitor (a command it watches,
/// told of each thing that happens).
public struct ClaudeTask: SideJob {
    public enum Kind: String, Sendable { case workflow, monitor }

    public let id: String
    public let kind: Kind
    /// What it's called when it's stopped, and by some of what's told about it.
    public var taskID: String?
    public var isRunning = true
    public var startedAt: Date?

    public init(id: String, kind: Kind, startedAt: Date? = nil) { (self.id, self.kind, self.startedAt) = (id, kind, startedAt) }
}

/// All of it, in the order it was started, for one chat.
///
/// A job begins with Claude's call. The call's result says it's on its way, or already over. What's left running tells
/// its end in a `<task-notification>`, which can come more than once: the first counts.
public struct SideWork: Equatable, Sendable {
    public private(set) var agents: [ClaudeSubagent] = []
    public private(set) var shells: [ClaudeShell] = []
    public private(set) var tasks: [ClaudeTask] = []
    /// When this Claude started. What an earlier one left running in the same chat never reports back.
    @Notes var claudeStartedAt: Date? = nil

    /// Calls that are about a job, not a new one, until their result.
    private enum Pending { case stop(String), message }
    @Notes private var pending: [String: Pending] = [:]
    /// How many messages of yours there were when the last agent, and the last shell, was started.
    @Notes private var askedAtAgent = 0
    @Notes private var askedAtShell = 0

    init(claudeStartedAt: Date? = nil) { self.claudeStartedAt = claudeStartedAt }

    // MARK: How much there is

    public func isStale(_ job: some SideJob) -> Bool {
        guard job.isRunning, let claudeStartedAt, let started = job.startedAt else { return false }
        return started < claudeStartedAt
    }

    private func isLive(_ job: some SideJob) -> Bool { job.isRunning && !isStale(job) }

    public var runningAgents: Int { agents.count(where: isLive) }
    public var runningShells: Int { shells.count(where: isLive) }
    public func running(_ kind: ClaudeTask.Kind) -> Int { tasks.count { $0.kind == kind && isLive($0) } }

    /// In words, a kind at a time: "1 shell", "2 agents".
    public var runningNow: [String] {
        let kinds = [("shell", runningShells), ("agent", runningAgents), ("workflow", running(.workflow)), ("monitor", running(.monitor))]
        return kinds.filter { $0.1 > 0 }.map { "\($0.1) \($0.0)" + ($0.1 > 1 ? "s" : "") }
    }

    // MARK: What the chat's file says

    /// Claude called a tool. `asked`: how many messages you've written by now.
    mutating func called(_ tool: String, id: String, with input: Fields, at time: Date?, asked: Int) {
        switch tool {
        case "Agent", "Task":
            guard !agents.contains(where: { $0.id == id }) else { return }
            // The first since your last message starts the list anew, unless one there still runs or went wrong.
            if asked > askedAtAgent, agents.allSatisfy({ $0.status == .completed || isStale($0) }) { agents = [] }
            askedAtAgent = asked
            agents.append(ClaudeSubagent(id: id, description: input.text("description") ?? "Subagent", type: input.text("subagent_type"),
                                         background: input.isOn("run_in_background"), startedAt: time))
        case "Bash" where input.isOn("run_in_background"):
            guard !shells.contains(where: { $0.id == id }) else { return }
            if asked > askedAtShell { shells = shells.filter(isLive) }
            askedAtShell = asked
            let command = input.text("command") ?? ""
            shells.append(ClaudeShell(id: id, description: input.words("description") ?? command, command: command, startedAt: time))
        case "Workflow", "Monitor":
            guard !tasks.contains(where: { $0.id == id }) else { return }
            tasks.append(ClaudeTask(id: id, kind: tool == "Monitor" ? .monitor : .workflow, startedAt: time))
        case "TaskStop", "KillShell", "KillBash":
            if let task = input.text("task_id") ?? input.text("shell_id") { pending[id] = .stop(task) }
        case "SendMessage":
            pending[id] = .message
        default:
            break
        }
    }

    /// A call's result: the block in Claude's words, and `details`, what Claude Code noted of it.
    mutating func ended(_ result: Fields, _ details: Fields, at time: Date?) {
        guard result.text("type") == "tool_result", let call = result.text("tool_use_id") else { return }
        let failed = result.isOn("is_error")
        if let i = shells.firstIndex(where: { $0.id == call }) {
            // Without a task it never went to the background.
            guard let task = details.text("backgroundTaskId") else { return shells[i].finish(failed ? .failed : .completed, at: time) }
            shells[i].taskID = task
            shells[i].outputFile = Self.outputFile(in: result.all["content"])
            // Only now does it start: a reply's calls can wait a good while for their turn.
            shells[i].startedAt = time ?? shells[i].startedAt
        } else if let i = tasks.firstIndex(where: { $0.id == call }) {
            guard !failed, let task = details.text("taskId") else { return tasks[i].isRunning = false }
            tasks[i].taskID = task
            tasks[i].startedAt = time ?? tasks[i].startedAt
        } else if let about = pending.removeValue(forKey: call) {
            switch about {
            case .stop(let task): if !failed { stopped(task, at: time) }
            case .message: if let agent = details.text("resumedAgentId") ?? details.text("revivedAgentId") { wokeUp(agent, at: time) }
            }
        } else if let i = agents.firstIndex(where: { $0.id == call }) {
            agents[i].agentID = details.text("agentId") ?? agents[i].agentID
            let status = details.text("status")
            if status == "async_launched" { return agents[i].background = true }
            agents[i].finish(failed || status ?? "completed" != "completed" ? .failed : .completed, at: time,
                             took: details.number("totalDurationMs"), tokens: details.whole("totalTokens"), tools: details.whole("totalToolUseCount"))
        }
    }

    private mutating func stopped(_ task: String, at time: Date?) {
        if let i = tasks.firstIndex(where: { $0.taskID == task }) { tasks[i].isRunning = false }
        if let i = shells.firstIndex(where: { $0.taskID == task }), shells[i].isRunning { shells[i].finish(.stopped, at: time) }
    }

    /// Written to after it was done, an agent goes on, and tells its end under the call that first started it.
    private mutating func wokeUp(_ agent: String, at time: Date?) {
        guard let i = agents.firstIndex(where: { $0.agentID == agent }), !agents[i].isRunning else { return }
        agents[i].status = .running
        (agents[i].resumedAt, agents[i].finishedAt) = (time, nil)
    }

    static let notice = "<task-notification>"

    /// What jobs told, several at once at times.
    mutating func told(_ text: String, at time: Date?) {
        for notice in text.components(separatedBy: Self.notice).dropFirst() {
            func said(_ tag: String) -> String? { Self.inside(tag, of: notice) }
            let call = said("tool-use-id"), task = said("task-id"), status = said("status")
            if let i = tasks.firstIndex(where: { $0.id == call }) ?? tasks.firstIndex(where: { task != nil && $0.taskID == task }) {
                // A monitor tells each thing it sees; only its end has a status. Stopped, it's named by its task alone.
                if status != nil { tasks[i].isRunning = false }
            } else if let i = shells.firstIndex(where: { $0.id == call }) {
                guard shells[i].isRunning else { continue }
                let ends: [String: ClaudeShell.Status] = ["completed": .completed, "killed": .stopped, "stopped": .stopped]
                shells[i].finish(status.flatMap { ends[$0] } ?? .failed, at: time)
                shells[i].outputFile = said("output-file") ?? shells[i].outputFile
                shells[i].exit = said("summary")?.firstMatch(of: /exit code -?\d+/).map { String($0.0) } ?? shells[i].exit
            } else if let i = agents.firstIndex(where: { $0.id == call }), agents[i].isRunning {
                // Its own time, when it tells it: the notice can have waited a while.
                agents[i].finish(status == "completed" ? .completed : .failed, at: time, took: said("duration_ms").flatMap(Double.init),
                                 tokens: said("subagent_tokens").flatMap { Int($0) }, tools: said("tool_uses").flatMap { Int($0) })
            }
        }
    }

    private static func inside(_ tag: String, of text: String) -> String? {
        guard let start = text.range(of: "<\(tag)>")?.upperBound,
              let end = text.range(of: "</\(tag)>", range: start..<text.endIndex)?.lowerBound else { return nil }
        return text[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "… Output is being written to: /tmp/…/b1.output. …": the path can have spaces, and a period follows it.
    static func outputFile(in content: Any?) -> String? {
        guard let text = Fields.text(in: content, between: ""), let start = text.range(of: "Output is being written to: ")?.upperBound else { return nil }
        let rest = text[start...]
        return String(rest[..<(rest.range(of: ".output")?.upperBound ?? rest.firstIndex(where: \.isWhitespace) ?? rest.endIndex)])
    }
}
