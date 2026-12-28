import Foundation

/// A chat in another window that's done or needs you, told as a notification would: a card opens from that profile's
/// circle in the window you're in, folds back after a few seconds, and the circle pulses until you've noticed it, by
/// resting the pointer on it or clicking. Whoever uses it tells it what's new, where you are and what the pointer
/// does, and looks again when it says to. A click on it opens the list of the latest news instead (`NewsLog`), and while
/// that's open nothing else opens: what's new comes up in it.
public struct NewsCard: Equatable, Sendable {
    /// A chat's news. Done and needing you are two: the second is news again.
    public struct Item: Hashable, Sendable {
        public let chat: UUID
        /// The window it's in, whose own sidebar already tells it there.
        public let window: UUID
        public let asking: Bool
        public init(chat: UUID, window: UUID, asking: Bool) { self.chat = chat; self.window = window; self.asking = asking }
    }

    public struct Open: Equatable, Sendable {
        /// Where it's drawn.
        public let window: UUID
        public fileprivate(set) var item: Item
        /// The pointer is on it, or on the circle: it stays.
        public fileprivate(set) var held: Bool
        fileprivate(set) var left: TimeInterval
    }

    /// How long it's there, counted while you're in its window.
    public static let time: TimeInterval = 6
    /// How long it stays once the pointer has gone.
    public static let after: TimeInterval = 1.2

    public private(set) var open: Open?
    /// The window whose list is open.
    public private(set) var listing: UUID?
    /// What the last look found that wasn't there before; nothing on the first one.
    public private(set) var fresh: [Item] = []
    /// What there is now, the newest first.
    public private(set) var news: [Item] = []
    /// Not noticed yet: its circle pulses.
    public private(set) var unseen: Set<Item> = []
    /// Not told yet: you were in another app, or the pointer was on another card.
    private var untold: Set<Item> = []
    private var last: TimeInterval?

    public init() {}

    /// What's new in the windows other than this one, what needs you first.
    public func elsewhere(than window: UUID) -> [Item] {
        let others = news.filter { $0.window != window }
        return others.filter(\.asking) + others.filter { !$0.asking }
    }

    public func pulses(in window: UUID) -> Bool { unseen.contains { $0.window != window } }

    /// `now`: what's done or needs you, in every window. `front`: the window you're in, nil while you're in another
    /// app. Returns in how long to look again, if nothing changes before.
    @discardableResult
    public mutating func look(_ now: [Item], front: UUID?, at time: TimeInterval) -> TimeInterval? {
        let passed = last.map { max(0, time - $0) } ?? 0
        // What was there when Shannon opened isn't news: its circle says it.
        let new = now.filter { !news.contains($0) }, first = last == nil
        last = time
        news = new.reversed() + news.filter(now.contains)
        unseen = unseen.intersection(now).union(new)
        untold = untold.intersection(now)
        fresh = first ? [] : new
        untold.formUnion(fresh)

        if let front, let list = listing {
            if list == front { noticed(now) } else { listing = nil } // you went to another window
        }

        if var card = open {
            if !card.held, card.window == front { card.left -= passed }
            let gone = !now.contains(card.item) || (front != nil && front != card.window) || (!card.held && card.left < 0.001)
            open = gone ? nil : card
        }
        if let front, listing == nil, open?.held != true {
            // What you can see in this window's own sidebar.
            untold = untold.filter { $0.window != front }
            // The most pressing one, and the rest are counted on the same card. Not in the place of one that needs you.
            if let next = elsewhere(than: front).first(where: untold.contains), next.asking || open?.item.asking != true {
                open = Open(window: front, item: next, held: false, left: Self.time)
                untold = untold.filter { $0.asking && !next.asking }
            }
        }
        guard let open, !open.held, open.window == front else { return nil }
        return max(open.left, 0.01)
    }

    /// The pointer came on the circle or the card, in a window. The circle opens the card again.
    public mutating func rest(in window: UUID) {
        let here = elsewhere(than: window)
        unseen.subtract(here)
        guard listing != window else { return }
        if open?.window == window { open?.held = true; return }
        guard let item = here.first else { return }
        untold.subtract(here)
        open = Open(window: window, item: item, held: true, left: Self.after)
    }

    /// The pointer went away.
    public mutating func leave() {
        guard open?.held == true else { return }
        open?.held = false
        open?.left = Self.after
    }

    /// The list opened, in the place of the card: it has all there is.
    public mutating func openList(in window: UUID) {
        listing = window
        open = nil
        noticed(news)
    }

    public mutating func closeList() { listing = nil }

    private mutating func noticed(_ items: [Item]) {
        unseen.subtract(items)
        untold.subtract(items)
    }

    /// You went to the chat.
    public mutating func went(to chat: UUID) {
        listing = nil
        unseen = unseen.filter { $0.chat != chat }
        untold = untold.filter { $0.chat != chat }
        if open?.item.chat == chat { open = nil }
    }
}
