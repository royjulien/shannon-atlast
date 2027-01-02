import Foundation

/// The chats as cards, one after the other: those that ask, those that are done, those at work, then the last ones you
/// were in. While you look at one, nothing moves under your finger.
public struct Deck: Equatable, Sendable {
    public private(set) var cards: [UUID] = []
    /// With fewer that ask, work or are done, the last ones you were in fill it up to this.
    public static let usual = 10, most = 30

    public init() {}

    /// `current`: the card you're on. Nil deals them anew: you've just come.
    public mutating func deal(_ chats: [ChatList.Chat], at current: UUID?) {
        let new = Self.order(chats)
        guard let current, cards.contains(current), chats.contains(where: { $0.id == current }) else { cards = new; return }
        let there = Set(chats.map(\.id))
        // One that was answered or read stays where it was.
        var kept = cards.filter(there.contains)
        let more = new.filter { id in !kept.contains(id) && chats.contains { $0.id == id && $0.isNews } }
        kept.insert(contentsOf: more, at: kept.firstIndex(of: current)! + 1)
        cards = kept
    }

    public static func order(_ chats: [ChatList.Chat]) -> [UUID] {
        let listed = chats.filter { $0.isUnlisted != true }
        func those(_ which: (ChatList.Chat) -> Bool) -> [ChatList.Chat] {
            // Nobody knows since when: as the Mac's sidebar has them, after the others.
            listed.filter(which).enumerated().sorted { a, b in
                let x = a.element.at ?? .distantPast, y = b.element.at ?? .distantPast
                return x == y ? a.offset < b.offset : x > y
            }.map(\.element)
        }
        let news = those { $0.state == .needsYou } + those { $0.isNews && $0.state == .done } + those { $0.isNews && $0.state == .working }
        let rest = those { !$0.isNews && !$0.scheduled }
        return Array((news + rest.prefix(max(0, usual - news.count))).prefix(most)).map(\.id)
    }
}

public extension ChatList.Chat {
    /// It asks, works or is done. A schedule's run is news only when it asks.
    var isNews: Bool { state == .needsYou || (!scheduled && (state == .done || state == .working)) }
}
