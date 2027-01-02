import Foundation

/// Whether an AI works, waits for you to ask it something, or can't go on until you answer.
public enum AgentStatus: String, Codable, Sendable {
    case busy, idle, waiting
}

/// The title Claude Code gives its terminal: a sign for how it's doing, then the chat's name. It can't tell a Claude
/// that waits for an answer from one that's done: both have the same star.
public struct ClaudeTitle: Equatable, Sendable {
    public let status: AgentStatus
    public let name: String

    /// A turning circle now; dots and flowers in other versions.
    private static let working = "◐◓◑◒" + "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏" + "·✢✶✻✽"
    private static let still = "✳"

    public init(status: AgentStatus, name: String) {
        self.status = status
        self.name = name
    }

    /// Nil when it's some other program's.
    public init?(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard let sign = title.first, (Self.working + Self.still).contains(sign) else { return nil }
        self.init(status: Self.still.contains(sign) ? .idle : .busy, name: title.dropFirst().trimmingCharacters(in: .whitespaces))
    }
}

/// What a running Claude Code says of itself, in `~/.claude/sessions/<its process>.json`.
public struct ClaudeSessionRecord: Decodable, Equatable, Sendable {
    public let pid: Int32
    /// Its conversation's, which names the file that has it.
    public let id: String
    public var folder: String?
    /// "busy", "idle", "waiting", or "shell": a command of its own runs, in the middle of a turn or left behind after it.
    public var state: String?
    /// What it waits for: "input needed", "dialog open".
    public var waitingFor: String?
    public var name: String?
    public var nameSource: String?
    /// In milliseconds since 1970.
    public var started: Double?

    enum CodingKeys: String, CodingKey {
        case pid, id = "sessionId", folder = "cwd", state = "status", waitingFor, name, nameSource, started = "startedAt"
    }

    public init(pid: Int32, id: String, state: String? = nil, folder: String? = nil) {
        (self.pid, self.id, self.state, self.folder) = (pid, id, state, folder)
    }

    public var startedAt: Date? { started.map { Date(timeIntervalSince1970: $0 / 1000) } }

    /// Whether "shell" is work is for the conversation to say (`AgentSnapshot`).
    public var status: AgentStatus? { state == "shell" ? .busy : state.flatMap(AgentStatus.init) }

    /// Its name, unless Claude made it out of the folder's ("shannon-92").
    public var givenName: String? {
        nameSource == "derived" || name?.isEmpty != false ? nil : name?.trimmingCharacters(in: .whitespaces.union(["\""]))
    }
}
