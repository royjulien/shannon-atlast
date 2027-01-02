import Foundation

/// Something you did on the phone, for the Mac to do. It goes over the Wi-Fi, through iCloud, or both, so it can
/// arrive twice, late, or after another: `OrderBook` sees that each is done once at most.
public struct Order: Codable, Equatable, Sendable, Identifiable {
    public enum What: Codable, Equatable, Sendable {
        case say(chat: UUID, String, photos: [Data])
        /// An option of a question, and what it said, so a click never answers another one.
        case pick(chat: UUID, question: UUID, option: Int, label: String)
        case answer(chat: UUID, question: UUID, String)
        case stop(chat: UUID)
        case start(project: UUID?, profile: String?, ai: String?, String, photos: [Data])
        case run(chat: UUID, command: String)
        case sendAgain(chat: UUID, String)
        /// A new chat with Claude, to draw something.
        case design(project: UUID?, profile: String?, String, photos: [Data])
        case schedule(UUID, Change)
        case plugin(String, isOn: Bool)
        /// You disconnected the Mac on the phone.
        case leave

        public var isNewChat: Bool { switch self { case .start, .design: true; default: false } }
    }

    /// What can be done with a schedule.
    public enum Change: Codable, Equatable, Sendable { case run, pause, resume, hide, show, delete, move(Places.When) }

    public var id: UUID
    /// Goes up with each one the phone gives.
    public var number: Int
    public var at: Date
    public var what: What

    public init(id: UUID = UUID(), number: Int, at: Date = Date(), _ what: What) { self.id = id; self.number = number; self.at = at; self.what = what }

    /// How long it still means what it did. A message waits for a Mac that's asleep; "stop" is for what runs now.
    public var lasts: TimeInterval {
        switch what {
        case .say, .start, .design, .sendAgain, .plugin, .leave: 24 * 3600
        case .pick, .answer: 12 * 3600
        case .run, .schedule(_, .run): 3600
        case .schedule: 24 * 3600
        case .stop: 60
        }
    }

    public var chat: UUID? {
        switch what {
        case .say(let chat, _, _), .pick(let chat, _, _, _), .answer(let chat, _, _), .stop(let chat), .run(let chat, _), .sendAgain(let chat, _): chat
        case .start, .design, .schedule, .plugin, .leave: nil
        }
    }

    /// Where what went wrong with it is said: its chat, its schedule, or nowhere of its own.
    public var about: UUID? { if case .schedule(let id, _) = what { id } else { chat } }
}

/// The Mac's side: which orders were done, kept over a restart. An order is written down before it's done, so one
/// is never done twice, whatever road it comes by and however often.
public struct OrderBook: Codable, Equatable, Sendable {
    public private(set) var outcomes: [Outcome] = []
    /// The number of the last one taken. One from before it lay in iCloud too long: the phone has gone on without it.
    private var last: Int?
    static let most = 200

    public init() {}

    public enum Verdict: Equatable, Sendable { case new, known, tooOld }

    /// Before the order is done: it's taken, and never again.
    public mutating func take(_ order: Order, _ outcome: Outcome) {
        last = max(last ?? 0, order.number)
        note(outcome)
    }

    /// One this Shannon doesn't know, from a newer phone: it's over too, or the ones after it would wait for ever.
    public mutating func refuse(_ id: UUID, number: Int, _ why: String) {
        guard !outcomes.contains(where: { $0.id == id }), number > last ?? 0 else { return }
        last = number
        note(Outcome(id: id, problem: why))
    }

    public func verdict(_ order: Order, now: Date = Date()) -> Verdict {
        // One from before the last isn't noted either: enough of them would push out what the phone waits to hear.
        if outcomes.contains(where: { $0.id == order.id }) || order.number <= last ?? 0 { return .known }
        return now.timeIntervalSince(order.at) > order.lasts ? .tooOld : .new
    }

    public mutating func note(_ outcome: Outcome) {
        if let i = outcomes.firstIndex(where: { $0.id == outcome.id }) { outcomes[i] = outcome; return }
        outcomes.append(outcome)
        if outcomes.count > Self.most { outcomes.removeFirst(outcomes.count - Self.most) }
    }

    /// What the phone is told: the latest, since it asks about one at a time.
    public var latest: [Outcome] { Array(outcomes.suffix(20)) }
}

/// The phone's side: orders go one at a time, each only once the Mac has the one before, so they're done in the order
/// you gave them though the roads are not equally fast.
public struct OrderQueue: Codable, Equatable, Sendable {
    public private(set) var waiting: [Order] = []
    private var next = 0

    public init() {}

    /// The one on its way.
    public var first: Order? { waiting.first }

    @discardableResult
    public mutating func add(_ what: Order.What, at: Date = Date()) -> Order {
        // The time, so they go up even when the phone has lost its count.
        next = max(next + 1, Int(at.timeIntervalSince1970 * 1000))
        let order = Order(number: next, at: at, what)
        waiting.append(order)
        return order
    }

    /// The Mac says what it did. Returns what's over by it.
    public mutating func heard(_ outcomes: [Outcome]) -> [(order: Order, outcome: Outcome)] {
        var over: [(Order, Outcome)] = []
        for order in waiting { if let outcome = outcomes.first(where: { $0.id == order.id }) { over.append((order, outcome)) } }
        waiting.removeAll { order in over.contains { $0.0.id == order.id } }
        return over
    }

    /// Orders that mean nothing any more, the Mac having been away: taken off, to say so.
    public mutating func expire(now: Date = Date()) -> [Order] {
        let old = waiting.filter { now.timeIntervalSince($0.at) > $0.lasts }
        waiting.removeAll { order in old.contains { $0.id == order.id } }
        return old
    }

    /// You took it back before it left for good.
    public mutating func remove(_ id: UUID) { waiting.removeAll { $0.id == id } }
}

/// Pages come by two roads: only one newer than what's shown counts.
public struct Newest: Codable, Equatable, Sendable {
    private var seen: [String: Int64] = [:]
    public init() {}
    public mutating func takes(_ page: String, _ number: Int64) -> Bool {
        guard number > seen[page] ?? 0 else { return false }
        seen[page] = number
        return true
    }
}

/// Numbers that only go up, over restarts too: the time in milliseconds, or one more than the last.
public struct Numbering: Sendable {
    private var last: Int64 = 0
    public init() {}
    public mutating func next(now: Date = Date()) -> Int64 {
        last = max(last + 1, Int64(now.timeIntervalSince1970 * 1000))
        return last
    }
}
