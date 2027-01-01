import Foundation

public extension ChatList {
    /// How the Mac's sidebar and chats look now, for the phone's to look the same.
    struct Look: Codable, Equatable, Sendable {
        public var isLight: Bool
        /// Smaller rows.
        public var isCompact: Bool
        /// How big the sidebar is drawn, and a chat's words. 1 is the usual size.
        public var scale: Double, chatScale: Double
        public init(isLight: Bool, isCompact: Bool, scale: Double, chatScale: Double) { self.isLight = isLight; self.isCompact = isCompact; self.scale = scale; self.chatScale = chatScale }
    }

    /// Chats kept together under a colored name.
    struct Group: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID, name: String
        /// Its color, and its name's on it: 0xRRGGBB, on a dark page and on a light one.
        public var dark: UInt32, light: UInt32, inkDark: UInt32, inkLight: UInt32
        public var isFolded: Bool
        public init(id: UUID, name: String, dark: UInt32, light: UInt32, inkDark: UInt32, inkLight: UInt32, isFolded: Bool) {
            self.id = id; self.name = name; self.dark = dark; self.light = light; self.inkDark = inkDark; self.inkLight = inkLight; self.isFolded = isFolded
        }
    }

    /// The AI new chats start with. Only another one has its mark in the circle: on every row it would say nothing.
    var usualAI: String? { usual ?? ais.first?.id }

    /// Where a chat is among its linked ones.
    enum Place: Equatable, Sendable {
        case lead(helpers: [Chat])
        /// Under the chat it helps; the last one there ends the line.
        case helper(of: UUID, isLast: Bool)
    }

    /// The chats linked under each of these, and each of them once: one whose lead isn't here is a chat like any other.
    static func linked(in chats: [Chat]) -> [(lead: Chat, helpers: [Chat])] {
        let alone = Set(chats.filter { $0.helps == nil }.map(\.id))
        func lead(_ chat: Chat) -> UUID? { chat.helps.flatMap { alone.contains($0) ? $0 : nil } }
        let under = Dictionary(grouping: chats.filter { lead($0) != nil }) { lead($0)! }
        return chats.filter { lead($0) == nil }.map { ($0, under[$0.id] ?? []) }
    }

    /// The rows for these chats, each helper right under the chat it helps.
    static func rows(of chats: [Chat], isFolded: (Chat) -> Bool) -> [(chat: Chat, place: Place?)] {
        linked(in: chats).flatMap { lead, helpers -> [(chat: Chat, place: Place?)] in
            guard !helpers.isEmpty else { return [(lead, nil)] }
            return [(lead, .lead(helpers: helpers))] + (isFolded(lead) ? [] : helpers.map { ($0, .helper(of: lead.id, isLast: $0.id == helpers.last?.id)) })
        }
    }

    /// A group with its chats, or one chat and those linked under it: the pinned ones first, the rest as they come.
    struct Block: Equatable, Sendable, Identifiable {
        public var id: UUID, group: Group?, chats: [Chat]
        public init(id: UUID, group: Group? = nil, chats: [Chat]) { self.id = id; self.group = group; self.chats = chats }
    }

    func blocks(of chats: [Chat]) -> [Block] {
        var all: [Block] = []
        for (chat, helpers) in Self.linked(in: chats) {
            let its = [chat] + helpers
            guard let group = chat.group.flatMap({ id in groups?.first { $0.id == id } }) else { all.append(Block(id: chat.id, chats: its)); continue }
            if let i = all.firstIndex(where: { $0.group?.id == group.id }) { all[i].chats += its } else { all.append(Block(id: group.id, group: group, chats: its)) }
        }
        func isPinned(_ block: Block) -> Bool { block.group == nil && block.chats.first?.isPinned == true }
        return all.filter(isPinned) + all.filter { !isPinned($0) }
    }
}

public extension ChatState {
    /// One circle for several chats: one that needs you, then one at work, and done only once none is.
    static func together(_ all: [ChatState]) -> ChatState {
        [.needsYou, .working, .done, .background].first(where: all.contains) ?? .quiet
    }
}

/// What's folded on the phone: as on the Mac, until you fold or open it here. What you do on the Mac after that counts again.
public struct Folds: Codable, Equatable, Sendable {
    private struct Mine: Codable, Equatable { var isFolded: Bool, mac: Bool }
    private var mine: [String: Mine] = [:]
    public init() {}

    public func isFolded(_ key: String, onMac mac: Bool) -> Bool { mine[key].flatMap { $0.mac == mac ? $0.isFolded : nil } ?? mac }

    public mutating func toggle(_ key: String, onMac mac: Bool) {
        let new = !isFolded(key, onMac: mac)
        mine[key] = new == mac ? nil : Mine(isFolded: new, mac: mac)
    }

    /// The Mac's list came: what changed there wins, also when it changes back later.
    public mutating func hear(_ macs: [String: Bool]) { mine = mine.filter { macs[$0.key] == $0.value.mac } }
}

public extension ChatList {
    /// What can be folded, and how the Mac has it.
    var folds: [String: Bool] {
        var all = [Self.scheduledKey(nil): isScheduledFolded ?? false]
        for project in projects { all[project.id.uuidString] = project.isFolded ?? false; all[Self.scheduledKey(project.id)] = project.isScheduledFolded ?? false }
        for group in groups ?? [] { all[group.id.uuidString] = group.isFolded }
        for chat in chats { if let helps = chat.helps { all[helps.uuidString] = false } }
        for chat in chats where all[chat.id.uuidString] != nil { all[chat.id.uuidString] = chat.foldsHelpers ?? false }
        return all
    }
    static func scheduledKey(_ project: UUID?) -> String { "scheduled " + (project?.uuidString ?? "") }
}
