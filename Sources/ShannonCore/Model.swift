import Foundation

/// The nine Chrome tab-group colors.
public enum GroupColor: String, Codable, CaseIterable, Sendable {
    case grey, blue, red, yellow, green, pink, purple, cyan, orange
    // Deep shades, with white text on them.
    case crimson, rust, forest, teal, navy, indigo, plum, brown, slate

    public var displayName: String { rawValue.capitalized }

    /// The pickers' two rows: the light shades, then the deep ones.
    public static let light: [GroupColor] = [.grey, .blue, .red, .yellow, .green, .pink, .purple, .cyan, .orange]
    public static let deep: [GroupColor] = [.slate, .navy, .crimson, .rust, .forest, .plum, .indigo, .teal, .brown]
    public var isDeep: Bool { Self.deep.contains(self) }
}

public struct TabGroup: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var color: GroupColor
    public var isCollapsed: Bool

    public init(id: UUID = UUID(), name: String = "", color: GroupColor, isCollapsed: Bool = false) {
        self.id = id
        self.name = name
        self.color = color
        self.isCollapsed = isCollapsed
    }
}

/// A project: a folder you work in, the commands that start work there (launchers), and
/// the tabs and groups that belong to it. Shown as a section of the left sidebar.
public struct Project: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var folder: String
    public var launchers: [Launcher]
    public var isCollapsed: Bool
    /// Its card's letter tile and its tile in the rail; nil: one picked from its place in the list.
    public var color: GroupColor?
    /// The browser profile its Claudes open tabs in (nil: asked the first time one needs the browser),
    /// and the others you let them use.
    public var browserProfile: String?
    public var otherBrowserProfiles: [String]?
    /// The AI its new sessions start with ("openai"); nil: the one Settings › AI starts with.
    public var ai: String?

    public init(id: UUID = UUID(), name: String, folder: String, launchers: [Launcher] = [], isCollapsed: Bool = false,
                color: GroupColor? = nil) {
        self.id = id
        self.name = name
        self.folder = folder
        self.launchers = launchers
        self.isCollapsed = isCollapsed
        self.color = color
    }
}

/// A start button: opens a tab in its project's folder and starts an AI there, after the commands it runs
/// first (`nvm use 20`), if any. With no AI, it runs its command and that's all (`npm run dev`).
public struct Launcher: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    /// What it runs first, a line each, when it starts an AI; the whole of it when it doesn't.
    public var command: String
    /// The AI it starts ("claude", "openai"…); nil: only the command.
    public var ai: String?

    public init(id: UUID = UUID(), name: String, command: String, ai: String? = nil) {
        self.id = id
        self.name = name
        self.command = command
        self.ai = ai
    }

    private enum CodingKeys: String, CodingKey { case id, name, command, ai }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        let command = try c.decode(String.self, forKey: .command)
        if c.contains(.ai) {
            self.command = command
            ai = try c.decodeIfPresent(String.self, forKey: .ai)
        } else {
            // Saved when a button was only a command: one that ends by starting an AI, plainly, is that AI
            // now, with what came before it as what it runs first.
            (self.command, ai) = Self.split(command)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(command, forKey: .command)
        try c.encode(ai, forKey: .ai) // null too: tells a button that is only a command from an old one
    }

    /// `npm install && claude` is Claude after `npm install`; `claude --resume` stays a command, so its
    /// words aren't lost.
    public static func split(_ command: String) -> (first: String, ai: String?) {
        let parts = command.components(separatedBy: "&&").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let last = parts.last, let ai = AIProvider.allCases.first(where: { $0.programs.contains(last) }) else { return (command, nil) }
        return (parts.dropLast().filter { !$0.isEmpty }.joined(separator: "\n"), ai.rawValue)
    }

    /// The line typed in the new tab: what runs first, then `start` (the AI's own command), each only if
    /// the one before worked.
    public static func chain(_ first: String, then start: String) -> String {
        let lines = first.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (lines + [start]).joined(separator: " && ")
    }
}

public struct TerminalTab: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    /// Set by the user; wins over `autoTitle` when non-empty.
    public var customTitle: String?
    /// Fed by the shell (OSC title) or derived from cwd.
    public var autoTitle: String
    /// Last known working directory; used to respawn the shell on restore.
    public var cwd: String?
    public var groupID: UUID?
    /// The project the tab belongs to (nil: none). A group's tabs share one.
    public var projectID: UUID?
    /// Claude Code session running here when last seen; survives quit/crash so it can be resumed.
    public var agentSession: AgentSessionRef?
    /// tmux session the tab was attached to when last seen; re-attached or recreated after a restart.
    public var tmuxSession: TmuxSessionRef?
    /// A file the tab's own pane shows in an editor (see `TerminalPane.filePath`).
    /// The AI Shannon started in the tab's own pane, when it isn't Claude.
    public var ai: AIProvider?
    /// Its chat runs in the cloud (see `TerminalPane.cloud`).
    public var cloud: CloudChat?
    public var filePath: String?
    /// Its chat has something you haven't looked at (see `TerminalPane.unread`).
    public var unread: Bool?
    /// Split panes; nil while the tab is one terminal. The fields above belong to the tab's own pane.
    public var split: PaneSplit?
    /// Marked important: listed at the top of the sidebar, above the projects.
    public var important: Bool?
    /// This tab's own browser profile for its Claude, instead of its project's.
    public var browserProfile: String?
    /// A page kept beside this chat: picking the chat shows the page, picking the page shows the chat.
    public var linkedPage: String?
    /// The routine (Scheduled) this session is a run of: listed under its project's Scheduled, not with
    /// the sessions you started.
    public var routineID: UUID?
    /// When that run started: runs of one routine share its name, and this tells them apart.
    public var ranAt: Date?
    /// The routine's runs before this one, oldest first: read above it in its chat, one session for them all.
    public var earlierRuns: [EarlierRun]?
    /// The chat it helps (linked chats): it's listed under that one. Set with `WindowLayout.link`.
    public var helps: UUID?
    /// The chats that help this one are folded away under it.
    public var foldsHelpers: Bool?

    public init(id: UUID = UUID(), customTitle: String? = nil, autoTitle: String = "Terminal",
                cwd: String? = nil, groupID: UUID? = nil, agentSession: AgentSessionRef? = nil,
                tmuxSession: TmuxSessionRef? = nil, split: PaneSplit? = nil) {
        self.id = id
        self.customTitle = customTitle
        self.autoTitle = autoTitle
        self.cwd = cwd
        self.groupID = groupID
        self.agentSession = agentSession
        self.tmuxSession = tmuxSession
        self.split = split
    }

    public var displayTitle: String {
        if let customTitle, !customTitle.trimmingCharacters(in: .whitespaces).isEmpty {
            return customTitle
        }
        return autoTitle
    }
}

/// A plain rect so Core stays free of AppKit/CoreGraphics.
public struct WindowFrame: Codable, Hashable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

/// Where a dragged tab or group should land in a window's strip.
public enum DropTarget: Hashable, Sendable {
    /// Immediately before this tab; joins that tab's group (or none).
    case beforeTab(UUID)
    /// Immediately after this tab; joins that tab's group (or none).
    case afterTab(UUID)
    /// Appended to the end of this group.
    case intoGroup(UUID)
    /// Ungrouped, right before this group's first tab.
    case beforeGroup(UUID)
    /// Ungrouped, right after this group's last tab.
    case afterGroup(UUID)
    /// Ungrouped, at the end of the strip.
    case end
    /// Ungrouped, after the last tab of this project (nil: of the tabs in no project), and in it.
    case intoProject(UUID?)
}

/// One renderable element of the tab strip, in order.
public enum StripItem: Identifiable, Hashable, Sendable {
    case chip(TabGroup, tabCount: Int)
    case tab(TerminalTab)

    public var id: UUID {
        switch self {
        case .chip(let g, _): g.id
        case .tab(let t): t.id
        }
    }
}

extension Project {
    /// The project a folder is in: the one with the deepest folder around it.
    public static func holding(folder: String, in projects: [Project]) -> Project? {
        let path = folder.hasSuffix("/") ? folder : folder + "/"
        return projects.filter { !$0.folder.isEmpty && path.hasPrefix($0.folder.hasSuffix("/") ? $0.folder : $0.folder + "/") }
            .max { $0.folder.count < $1.folder.count }
    }
}
