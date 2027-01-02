import Foundation

/// A session in the sidebar: a chat, or a plain terminal. Saved under these names.
public struct TerminalTab: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID

    // MARK: Its name

    /// The name you gave it.
    public var customTitle: String?
    /// The one it goes by until then: its chat's, what runs in it, or its folder.
    public var autoTitle: String
    public var displayTitle: String {
        customTitle.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 } ?? autoTitle
    }

    // MARK: Where it is

    /// Both change by moving it (`WindowLayout`). A group's chats are all in one project; nil: in none.
    public internal(set) var groupID: UUID?
    public var projectID: UUID?
    /// Marked important: listed at the top of the sidebar, above the projects.
    public var important: Bool?

    // MARK: Its own pane, which has its id (the others are in `split`; each field is told in `TerminalPane`)

    /// The folder its shell was in, to start there again.
    public var cwd: String?
    /// The chat to go back to when Shannon opens again, even after a crash.
    public var agentSession: AgentSessionRef?
    /// The tmux session to go back to.
    public var tmuxSession: TmuxSessionRef?
    public var ai: AIProvider?
    public var cloud: CloudChat?
    public var filePath: String?
    public var unread: Bool?

    /// Split panes; nil while it's one terminal.
    public var split: PaneSplit?

    // MARK: Its page

    /// This tab's own browser profile for its Claude, instead of its project's.
    public var browserProfile: String?
    /// A page kept beside this chat: picking the chat shows the page, picking the page shows the chat.
    public var linkedPage: String?

    // MARK: Linked chats (`WindowLayout.link`)

    /// The chat it helps: it's listed under that one.
    public internal(set) var helps: UUID?
    /// The chats that help this one are folded away under it.
    public internal(set) var foldsHelpers: Bool?

    // MARK: A routine's run

    /// The routine (Scheduled) this session is a run of: listed under its project's Scheduled, not with
    /// the sessions you started.
    public var routineID: UUID?
    /// When that run started: runs of one routine share its name, and this tells them apart.
    public var ranAt: Date?
    /// The routine's runs before this one, oldest first: read above it in its chat, one session for them all.
    public var earlierRuns: [EarlierRun]?

    public init(id: UUID = UUID(), name: String? = nil, autoTitle: String = "Terminal", cwd: String? = nil,
                agentSession: AgentSessionRef? = nil, tmuxSession: TmuxSessionRef? = nil) {
        self.id = id
        customTitle = name
        self.autoTitle = autoTitle
        self.cwd = cwd
        (self.agentSession, self.tmuxSession) = (agentSession, tmuxSession)
    }
}

/// Where a window was on the screen, in AppKit's coordinates.
public struct WindowFrame: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        (self.x, self.y) = (x, y)
        (self.width, self.height) = (width, height)
    }
}
