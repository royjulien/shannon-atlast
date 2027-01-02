import Foundation

/// Whether Shannon keeps the Mac from going to sleep by itself, so a long task goes on through the night, on
/// battery too. Only idle sleep: closing the lid or an empty battery still puts it to sleep.
public struct StayAwake: Equatable, Sendable {
    public enum Choice: String, CaseIterable, Sendable {
        /// While an AI works, or what it started runs.
        case working
        /// As long as Shannon is open: scheduled tasks run on time.
        case always
        case never
    }

    /// Kept a little longer once nothing works: the next turn, or a message that waits, often follows at once.
    static let grace: TimeInterval = 120

    public private(set) var holds = false
    private var lastWorked: Date?

    public init() {}

    public mutating func note(working: Bool, choice: Choice, at now: Date = Date()) {
        if working { lastWorked = now }
        holds = switch choice {
        case .always: true
        case .never: false
        case .working: working || (lastWorked.map { now.timeIntervalSince($0) < Self.grace } ?? false)
        }
    }
}

extension AgentSnapshot {
    /// The Mac going to sleep would stop something: it's answering, what it started still runs, or it goes on
    /// by itself at a set time (a loop). Not one that waits for you.
    /// - Parameter onlyServes: the shells it left running are all servers (a site being previewed) or look stuck
    ///   (`QuietCommands`), which would keep the Mac awake for good.
    public func works(onlyServes: Bool = false, at now: Date = Date()) -> Bool {
        if status == .busy { return true }
        if let next = usage?.wakesAt, next > now { return true }
        let beside = (usage?.side.runningAgents ?? 0) + (usage?.side.running(.workflow) ?? 0) + (usage?.side.running(.monitor) ?? 0)
        if status == .waiting { return (usage?.side.runningAgents ?? 0) + (usage?.side.running(.workflow) ?? 0) > 0 }
        return backgroundWork && (beside > 0 || !onlyServes)
    }

    /// Only shells run beside the chat: whether they're servers decides.
    public var hasOnlyShells: Bool { status == .idle && backgroundWork && works() && !works(onlyServes: true) }
}
