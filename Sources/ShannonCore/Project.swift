import Foundation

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

extension Project {
    /// The project a folder is in: the one with the deepest folder around it.
    public static func holding(folder: String, in projects: [Project]) -> Project? {
        let path = folder.hasSuffix("/") ? folder : folder + "/"
        return projects.filter { !$0.folder.isEmpty && path.hasPrefix($0.folder.hasSuffix("/") ? $0.folder : $0.folder + "/") }
            .max { $0.folder.count < $1.folder.count }
    }
}
