import Foundation

/// The savvy-progress mod's flow (github.com/johnnyvizz/claude-kit): what Claude reported
/// with its `progress` tool, read back from the transcript, where every call is logged with
/// its input. The mod draws it above Claude Code's prompt; Chat has no such prompt, so
/// Shannon draws it from this. Merged the way the mod merges: fields left out keep their
/// value, and a new title (or a call after the flow finished) starts a new flow.
public struct SavvyFlow: Equatable, Sendable {
    public enum Phase: String, Sendable, CaseIterable { case plan, design, delegate, review, close }

    public struct Task: Equatable, Sendable {
        public var title: String
        public var tier: String
        /// Numbers (from 1) of the tasks this one waits for.
        public var after: [Int]
    }

    public var title = "savvy-flow"
    public var total = 0
    public var done = 0
    public var phase = Phase.plan
    public var isFinished = false
    public var tasks: [Task] = []

    public init() {}

    static let tiers = ["fable", "heavy", "careful", "medium", "light"]
    static let maxTasks = 200
    static let maxTitle = 120

    /// `mcp__savvy-progress__progress`, as a mod's tools are named.
    public static func isProgressTool(_ name: String) -> Bool { name.hasSuffix("savvy-progress__progress") }
    public static func isStepTool(_ name: String) -> Bool { name.hasSuffix("savvy-progress__step") }
    /// savvy-flow's workers: `savvy-careful`, or `savvy-flow:savvy-careful` when installed as a plugin.
    public static func isWorker(_ type: String?) -> Bool {
        guard let type else { return false }
        return type.hasPrefix("savvy-") || type.contains(":savvy-")
    }

    /// The flow after a `progress` call with `input`.
    public static func merge(_ prev: SavvyFlow?, _ input: [String: Any]) -> SavvyFlow {
        let title = (input["title"] as? String).map { clip($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let isNew = prev == nil || prev!.isFinished || (title != nil && title != prev!.title)
        var f = isNew ? SavvyFlow() : prev!
        let rawTasks = input["tasks"] as? [[String: Any]]
        if let rawTasks {
            f.tasks = rawTasks.compactMap { t -> Task? in
                guard let title = (t["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
                let tier = ((t["tier"] as? String) ?? "").replacingOccurrences(of: "savvy-", with: "").lowercased()
                let after = (t["after"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }.filter { $0 > 0 }
                return Task(title: title, tier: tiers.contains(tier) ? tier : "", after: Array(after.prefix(20)))
            }.prefix(maxTasks).map { $0 }
        }
        let total = (input["total"] as? NSNumber)?.intValue ?? (rawTasks != nil ? f.tasks.count : f.total)
        f.total = min(maxTasks, max(0, total))
        let done = max(0, (input["done"] as? NSNumber)?.intValue ?? f.done)
        f.done = f.total > 0 ? min(f.total, done) : done
        if let p = (input["phase"] as? String).flatMap(Phase.init(rawValue:)) { f.phase = p }
        if let title, !title.isEmpty { f.title = title }
        f.isFinished = input["finished"] as? Bool == true
        if f.isFinished { f.phase = .close }
        return f
    }

    /// A savvy worker started: there is a flow, past planning.
    public static func workerStarted(_ prev: SavvyFlow?) -> SavvyFlow {
        var f = prev.flatMap { $0.isFinished ? nil : $0 } ?? SavvyFlow()
        if f.phase == .plan { f.phase = .delegate }
        return f
    }

    /// "Plan", "Tasks 3/8", "Review 7/8", "2 running", "Done".
    public func label(running: Int) -> String {
        if isFinished { return "Done" }
        switch phase {
        case .plan: return "Plan"
        case .design: return "Design"
        default:
            let count = total > 0 ? "\(done)/\(total)" : "\(running) running"
            return (phase == .review ? "Review " : "Tasks ") + count
        }
    }

    public var ratio: Double { isFinished ? 1 : total > 0 ? Double(done) / Double(total) : 0 }

    /// Planned tasks no run has taken yet: the run's description is the task's title.
    public func planned(started descriptions: [String]) -> [(number: Int, task: Task)] {
        let taken = Set(descriptions.map(Self.norm))
        return tasks.enumerated().filter { !taken.contains(Self.norm($0.element.title)) }.map { ($0.offset + 1, $0.element) }
    }

    static func norm(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).lowercased() }

    private static func clip(_ s: String) -> String { s.count > maxTitle ? String(s.prefix(maxTitle - 1)) + "…" : s }
}

/// A worker's own report through the mod's `step` tool.
public struct SavvyStep: Equatable, Sendable {
    public var done: Int
    public var total: Int
    public var note: String?

    /// The step after a call with `input`; fields left out keep their value.
    public static func merge(_ prev: SavvyStep?, _ input: [String: Any]) -> SavvyStep {
        let total = max(0, (input["total"] as? NSNumber)?.intValue ?? prev?.total ?? 0)
        let done = max(0, (input["done"] as? NSNumber)?.intValue ?? prev?.done ?? 0)
        let note = (input["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return SavvyStep(done: total > 0 ? min(total, done) : done, total: total, note: note?.isEmpty == false ? note : nil)
    }
}
