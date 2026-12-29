import Foundation

/// The latest news of your chats, read or not, for the list a notification opens. A chat is in it once, with its
/// latest news.
public struct NewsLog: Codable, Equatable, Sendable {
    public struct Entry: Codable, Hashable, Identifiable, Sendable {
        public let chat: UUID
        /// It needed you; else it was done.
        public let asking: Bool
        /// Nil: from before Shannon opened, and nobody knows when.
        public let at: Date?
        public var id: UUID { chat }
    }

    /// It keeps this many, and shows this many before you scroll.
    public static let most = 10, shown = 5

    /// The newest first.
    public private(set) var entries: [Entry] = []

    public init() {}

    /// `current`: the chats that are done or need you now (true). Those stay longest.
    public mutating func add(_ chat: UUID, asking: Bool, at: Date?, current: [UUID: Bool]) {
        entries.removeAll { $0.chat == chat }
        entries.insert(Entry(chat: chat, asking: asking, at: at), at: 0)
        while entries.count > Self.most {
            let older = entries.dropFirst()
            let gone = older.lastIndex { current[$0.chat] == nil } ?? older.lastIndex { current[$0.chat] == false } ?? entries.count - 1
            entries.remove(at: gone)
        }
    }

    public mutating func keep(where there: (UUID) -> Bool) { entries.removeAll { !there($0.chat) } }

    /// What's under one heading, and what's in it under another.
    public struct Group<Outer: Hashable, Inner: Hashable>: Identifiable {
        public let id: Outer
        public var parts: [Part]
        public struct Part: Identifiable {
            public let id: Inner
            public var entries: [Entry]
        }
    }

    /// By profile, and in each by project: first what has a chat that needs you now, then what has the newest.
    public static func grouped<P: Hashable, Q: Hashable>(_ entries: [Entry], needsYou: (Entry) -> Bool, profile: (Entry) -> P, project: (Entry) -> Q) -> [Group<P, Q>] {
        var groups: [Group<P, Q>] = []
        for entry in entries.filter(needsYou) + entries.filter({ !needsYou($0) }) {
            let outer = profile(entry), inner = project(entry)
            let g = groups.firstIndex { $0.id == outer } ?? groups.endIndex
            if g == groups.endIndex { groups.append(Group(id: outer, parts: [])) }
            if let q = groups[g].parts.firstIndex(where: { $0.id == inner }) { groups[g].parts[q].entries.append(entry) }
            else { groups[g].parts.append(.init(id: inner, entries: [entry])) }
        }
        return groups
    }
}
