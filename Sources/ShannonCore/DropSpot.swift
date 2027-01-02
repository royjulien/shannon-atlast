import Foundation

/// Where a chat or a group goes, in a window's sidebar or its strip of tabs.
public enum DropSpot: Hashable, Sendable {
    public enum Side: Hashable, Sendable {
        case before, after
        var offset: Int { self == .before ? 0 : 1 }
    }

    /// Next to a chat, and in its group if it has one.
    case beside(UUID, Side)
    /// The last one in a group.
    case inGroup(UUID)
    /// Next to a group, outside it.
    case besideGroup(UUID, Side)
    /// The last one in a project, in no group; nil is the chats that have no project.
    case inProject(UUID?)
    /// The very end, in no group.
    case atEnd
}

/// What can be picked up and put elsewhere, in the same window, another or one of its own.
public enum Movable: Hashable, Sendable {
    case tab(UUID)
    case group(UUID)
}

/// A line of the sidebar, or a piece of the strip: a group's name, or a chat.
public enum SidebarItem: Identifiable, Hashable, Sendable {
    case header(TabGroup, count: Int)
    case tab(TerminalTab)

    public var id: UUID {
        switch self {
        case .header(let group, _): group.id
        case .tab(let tab): tab.id
        }
    }
}
