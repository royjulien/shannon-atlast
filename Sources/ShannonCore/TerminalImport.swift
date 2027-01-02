import Foundation

/// A tab open in macOS's Terminal, that can come over.
public struct TerminalAppTab: Identifiable, Hashable, Sendable {
    public enum Content: Hashable, Sendable {
        /// Goes on here: stopped there, resumed here.
        case claude(AgentSessionRef, pid: Int32, working: Bool)
        /// Goes on here: attached here, let go there.
        case tmux(session: String)
        /// A new shell here, in its folder. What runs in it (`npm run dev`) can't move.
        case shell(running: String?)
    }

    public let tty: String
    /// Its place in Terminal, for AppleScript: the window's id, and which tab of it.
    public let window: Int
    public let index: Int
    public let folder: String?
    /// What Terminal calls it: your name for it, or a program's.
    public let title: String?
    public let content: Content

    public var id: String { tty }

    public init(tty: String, window: Int, index: Int, folder: String?, title: String? = nil, content: Content) {
        (self.tty, self.window, self.index) = (tty, window, index)
        (self.folder, self.title, self.content) = (folder, title, content)
    }

    /// The group it goes in.
    public var folderName: String {
        switch folder {
        case nil, "": "Imported"
        case NSHomeDirectory(): "~"
        case let folder?: URL(filePath: folder).lastPathComponent
        }
    }

    /// The name it keeps here; nil when it's better named by what's in it.
    public var name: String? {
        switch content {
        case .claude: return nil
        case .tmux(let session): return session
        case .shell:
            let title = title?.trimmingCharacters(in: .whitespaces) ?? ""
            // A prompt's `ana@mac:~`, or what a Claude left behind: not yours.
            return title.isEmpty || title.contains("@") || ClaudeTitle(title) != nil ? nil : title
        }
    }

    /// Picked unless you say otherwise. Not a Claude at work, which would be stopped in the middle of it.
    public var comesByDefault: Bool {
        if case .claude(_, _, working: true) = content { false } else { true }
    }

    /// By the folder they're in, in the order those first come.
    public static func byFolder(_ tabs: [TerminalAppTab]) -> [(name: String, tabs: [TerminalAppTab])] {
        tabs.reduce(into: []) { groups, tab in
            if let i = groups.firstIndex(where: { $0.name == tab.folderName }) { groups[i].tabs.append(tab) } else { groups.append((tab.folderName, [tab])) }
        }
    }
}
