import Foundation

/// What Shannon's circle at the top of the Mac says about your chats: a question for a few seconds as it comes, then
/// that something waits, or how many chats work. Whoever uses it tells it what there is and where you are, and looks
/// again when it says to.
public struct BarNews: Equatable, Sendable {
    /// A chat's news. Done and needing you are two: the second is news again.
    public struct Item: Hashable, Sendable {
        public let chat: UUID
        public let window: UUID
        /// The browser profile its window is in.
        public let profile: String
        public let asking: Bool
        public init(chat: UUID, window: UUID, profile: String, asking: Bool) { self.chat = chat; self.window = window; self.profile = profile; self.asking = asking }
    }

    /// Where you are.
    public struct Place: Equatable, Sendable {
        /// The window you're in; nil in another app.
        public var front: UUID?
        /// The chats on screen in front of you.
        public var visible: Set<UUID>
        /// What's under the circle is open: it has all there is.
        public var isOpen: Bool
        /// The profile whose own panel is open, from its picture: it has all there is of that one.
        public var profile: String?
        public init(front: UUID? = nil, visible: Set<UUID> = [], isOpen: Bool = false, profile: String? = nil) { self.front = front; self.visible = visible; self.isOpen = isOpen; self.profile = profile }
    }

    /// How long the words are there.
    public static let time: TimeInterval = 6

    /// What there is now, the newest first.
    public private(set) var news: [Item] = []
    /// What the last look found that wasn't there before; nothing on the first one.
    public private(set) var fresh: [Item] = []
    /// The one whose words show.
    public private(set) var telling: Item?
    /// Not looked at yet: its circle pulses.
    public private(set) var unseen: Set<Item> = []
    private var left: TimeInterval = 0
    private var untold: Set<Item> = []
    private var last: TimeInterval?

    public init() {}

    public var asking: [Item] { news.filter(\.asking) }

    /// `now`: what's done or needs you, in every window. Returns in how long to look again, if nothing changes before.
    @discardableResult
    public mutating func look(_ now: [Item], from place: Place, at time: TimeInterval) -> TimeInterval? {
        let passed = last.map { max(0, time - $0) } ?? 0
        // What was there when Shannon opened isn't news: the circle's color says it.
        let new = now.filter { !news.contains($0) }, first = last == nil
        last = time
        news = new.reversed() + news.filter(now.contains)
        fresh = first ? [] : new
        func sees(_ item: Item) -> Bool { place.isOpen || place.visible.contains(item.chat) || place.profile == item.profile }
        // In its window, the sidebar has it.
        unseen = unseen.intersection(now).union(new).filter { !sees($0) && $0.window != place.front }
        // There, only a question is worth words at the top of the Mac.
        untold = untold.intersection(now).union(fresh).filter { !sees($0) && ($0.asking || $0.window != place.front) }

        if let item = telling {
            left -= passed
            if left < 0.001 || !now.contains(item) || sees(item) { telling = nil }
        }
        // The newest question, and the others are counted. What's done waits until the question has been told.
        if let next = news.first(where: { $0.asking && untold.contains($0) }) ?? (telling == nil ? news.first(where: untold.contains) : nil) {
            telling = next
            left = Self.time
            untold = untold.filter { $0.asking != next.asking }
        }
        return telling == nil ? nil : max(left, 0.01)
    }

    /// You went to the chat.
    public mutating func went(to chat: UUID) {
        unseen = unseen.filter { $0.chat != chat }
        untold = untold.filter { $0.chat != chat }
        if telling?.chat == chat { telling = nil }
    }

    /// What's drawn.
    public struct Face: Equatable, Sendable {
        public enum Ring: Sendable { case quiet, working, needsYou, done }
        public var ring: Ring
        /// The profiles whose pictures are in the rings. None: a plain circle.
        public var profiles: [String] = []
        /// The chat whose words show beside it.
        public var telling: Item?
        /// How many chats, where there's no words.
        public var count: Int?
        public var pulses = false

        public init(ring: Ring, profiles: [String] = [], telling: Item? = nil, count: Int? = nil, pulses: Bool = false) {
            self.ring = ring; self.profiles = profiles; self.telling = telling; self.count = count; self.pulses = pulses
        }
    }

    /// `home`: the profile you're in, or were in last.
    public func face(working: Int, home: String?) -> Face {
        if let telling {
            return Face(ring: telling.asking ? .needsYou : .done, profiles: telling.profile == home ? [] : [telling.profile], telling: telling, pulses: unseen.contains(telling))
        }
        let asking = asking
        if !asking.isEmpty {
            var profiles: [String] = []
            for item in asking where !profiles.contains(item.profile) { profiles.append(item.profile) }
            let here = profiles == [home]
            return Face(ring: .needsYou, profiles: here ? [] : Array(profiles.prefix(3)), count: here || asking.count > 1 ? asking.count : nil,
                        pulses: asking.contains(where: unseen.contains))
        }
        return working > 0 ? Face(ring: .working, count: working) : Face(ring: .quiet)
    }

    /// The chat to go to in a window that says it needs you or is done: the newest that asks, else the newest that's done.
    public func chat(in window: UUID) -> UUID? {
        let here = news.filter { $0.window == window }
        return (here.first(where: \.asking) ?? here.first)?.chat
    }

    // MARK: The list under it

    public enum State: Int, Comparable, Sendable {
        case working, done, asking
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Chat: Equatable, Identifiable, Sendable {
        public let id: UUID
        public let window: UUID
        public let profile: String
        public let state: State
        /// Since when, if that's known.
        public let since: Date?
        public init(id: UUID, window: UUID, profile: String, state: State, since: Date?) { self.id = id; self.window = window; self.profile = profile; self.state = state; self.since = since }
    }

    /// A profile, and its chats: what asks, what works, what's done, each the newest first.
    public struct Group: Equatable, Identifiable, Sendable {
        public let id: String
        public let chats: [Chat]
        public var state: State { chats.map(\.state).max() ?? .working }
        public func chats(_ state: State) -> [Chat] { chats.filter { $0.state == state } }
    }

    /// By profile: those that ask first, then those with something done, then those at work.
    public static func grouped(_ chats: [Chat]) -> [Group] {
        var order: [String] = [], all: [String: [Chat]] = [:]
        // Nobody knows since when: older than any other.
        let sorted = chats.enumerated().sorted { a, b in
            let x = a.element.since ?? .distantPast, y = b.element.since ?? .distantPast
            return x == y ? a.offset < b.offset : x > y
        }.map(\.element)
        for chat in sorted {
            if all[chat.profile] == nil { order.append(chat.profile) }
            all[chat.profile, default: []].append(chat)
        }
        let groups = order.map { Group(id: $0, chats: all[$0]!) }
        return [State.asking, .done, .working].flatMap { state in groups.filter { $0.state == state } }
    }
}

/// What a chat answered, for a line or two: its first sentence, then the rest, without the marks it's written with.
public enum AnswerWords {
    /// All its words, a paragraph on each line.
    public static func plain(_ answer: [String]) -> String? {
        var all = lines(answer)
        // "To see it:", and what it announced isn't words.
        while all.last?.hasSuffix(":") == true { all.removeLast() }
        return all.isEmpty ? nil : all.joined(separator: "\n")
    }

    private static func lines(_ answer: [String]) -> [String] {
        var lines: [String] = []
        for block in answer.flatMap(MarkdownBlock.parse) {
            switch block {
            case .heading(_, let text), .paragraph(let text), .quote(let text): lines.append(plain(text))
            case .list(let items): lines += items.map { plain($0.text) }
            case .code, .table, .rule: break
            }
        }
        return lines.filter { !$0.isEmpty }
    }

    public static func split(_ answer: [String]) -> (title: String, rest: String?)? {
        let lines = lines(answer)
        guard let first = lines.first else { return nil }
        var title = first, rest = Array(lines.dropFirst())
        if let end = first.firstRange(of: /[.!?]["”’)]?\s+(?=[\p{Lu}\d“"])/) {
            title = first[..<end.upperBound].trimmingCharacters(in: .whitespaces)
            rest.insert(first[end.upperBound...].trimmingCharacters(in: .whitespaces), at: 0)
        }
        // A title has no period, a sentence that ends in a colon goes on under it.
        if title.hasSuffix(".") || title.hasSuffix(":") { title.removeLast() }
        return (title, rest.isEmpty ? nil : rest.joined(separator: "\n"))
    }

    private static func plain(_ text: String) -> String {
        let one = text.replacingOccurrences(of: "\n", with: " ")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return ((try? AttributedString(markdown: one, options: options)).map { String($0.characters) } ?? one).trimmingCharacters(in: .whitespaces)
    }
}
