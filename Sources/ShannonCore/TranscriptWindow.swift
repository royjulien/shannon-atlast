import Foundation

/// A small window on a Claude session's transcript, however long the file is: a page of its
/// latest turns, and pages before or after it read from the file on request. Each turn's id
/// is where it starts in the file, which is how the window knows where to read next.
public struct TranscriptWindow: Equatable, Sendable {
    /// A page ends at whichever comes first; one turn can hold hundreds of steps. Only turns that show count: a
    /// night of Claude Code making room is dozens with nothing to see, and a page of them would open on nothing.
    public static let pageTurns = 10
    public static let pageSteps = 150
    /// The most kept at once, while reading back through a conversation.
    public static let maxTurns = 30
    public static let maxSteps = 500
    /// Bytes read for a page the first time, more if they don't hold a whole page.
    static let firstSpan: UInt64 = 8 * 1024 * 1024
    /// Most read per poll, so a burst of screenshots is taken in over a few polls.
    static let pollLimit: UInt64 = 16 * 1024 * 1024

    public let path: String
    public private(set) var conversation = Conversation()
    /// Where the first turn starts; 0 when nothing comes before it.
    public private(set) var start: UInt64 = 0
    /// Reading continues here: at the first turn after the window, or, while `following`,
    /// the end of what's been read.
    private var tail = LineTail()
    /// The window reaches the end of the file and takes in what's appended.
    public private(set) var following = true
    /// Which file the window was read from: another AI's is written anew each time its session starts again.
    private var file: UInt64?

    public var hasEarlier: Bool { start > 0 }

    public init(path: String) { self.path = path }

    // MARK: - Moving the window

    /// The last page of the file.
    public mutating func loadLatest() {
        let (size, file) = Self.identity(of: path)
        self.file = file
        let page = Self.pageBefore(size, path: path)
        conversation = page.conversation
        start = page.start
        tail = page.tail
        following = true
    }

    /// Adds the page before the window.
    public mutating func loadEarlier() {
        guard start > 0 else { return }
        let page = Self.pageBefore(start, path: path)
        conversation.setTurns(page.conversation.turns + conversation.turns)
        start = page.start
    }

    /// Adds the page after the window; at the end of the file, it follows the file again.
    public mutating func loadLater() {
        guard !following else { return }
        let size = Self.identity(of: path).size
        var span = Self.firstSpan
        while true {
            let to = min(size, tail.offset + span)
            var c = Conversation(), next = tail
            next.read(path, to: to) { c.ingest(line: $0, at: $1) }
            if to == size {
                conversation.setTurns(conversation.turns + c.turns)
                if let mode = c.permissionMode { conversation.setPermissionMode(mode) }
                tail = next
                following = true
                return
            }
            // The last turn read may go on past `to`, so it's only taken with another after it.
            let keep = Self.pageEnd(c.turns)
            if keep < c.turns.count {
                conversation.setTurns(conversation.turns + c.turns[..<keep])
                tail = LineTail(at: UInt64(c.turns[keep].id))
                return
            }
            span *= 4
        }
    }

    /// Takes in what was appended to the file.
    public mutating func poll() {
        guard following else { return }
        let (size, now) = Self.identity(of: path)
        // Replaced, or cut short: what was read isn't what's there. (Still empty, it's about to be written.)
        if size > 0, size < tail.offset || (file != nil && now != file) { return loadLatest() }
        tail.read(path, to: min(size, tail.offset + Self.pollLimit)) { conversation.ingest(line: $0, at: $1) }
    }

    /// Your last message is in the field again (`Conversation.takeBackLast`).
    public mutating func takeBackLast() {
        if following { conversation.takeBackLast() }
    }

    /// Lets go of the oldest turns over the limit, never the last page. Only what's over: a
    /// window cut to one page, which may not fill the view, would read the page before it
    /// again, then be cut again, back and forth for as long as you sat at the end.
    public mutating func trimToLatest(protecting near: ClosedRange<Int>? = nil) {
        guard following else { return }
        trimOldest(keeping: conversation.turns.count - Self.pageStart(conversation.turns), protecting: near)
    }

    /// Lets go of the newest turns over the limit, never the `kept` oldest (the page just read), nor
    /// the turns `near` (by id) what's on screen: letting go of the turn you are reading, one longer
    /// than the limit, made the list read it again at once, then let the page before it go, for ever.
    public mutating func trimNewest(keeping kept: Int, protecting near: ClosedRange<Int>? = nil) {
        let turns = conversation.turns
        let floor = near.flatMap { r in turns.lastIndex { $0.id <= r.upperBound }.map { $0 + 1 } } ?? 0
        var count = turns.count
        while count > max(kept, 1, floor), Self.isOver(turns[..<count]) { count -= 1 }
        let cut = Self.sameLineStart(turns, count)
        guard cut < turns.count, cut > 0, cut >= floor else { return }
        tail = LineTail(at: UInt64(turns[cut].id))
        following = false
        conversation.setTurns(Array(turns[..<cut]))
    }

    /// Lets go of the oldest turns over the limit, never the `kept` newest (the page just read), nor
    /// the turns `near` (by id) what's on screen.
    public mutating func trimOldest(keeping kept: Int, protecting near: ClosedRange<Int>? = nil) {
        let turns = conversation.turns
        let ceiling = near.flatMap { r in turns.firstIndex { $0.id >= r.lowerBound } } ?? turns.count
        var first = 0
        while first < ceiling, turns.count - first > max(kept, 1), Self.isOver(turns[first...]) { first += 1 }
        let cut = Self.sameLineStart(turns, first)
        guard cut > 0 else { return }
        start = UInt64(turns[cut].id)
        conversation.setTurns(Array(turns[cut...]))
    }

    // MARK: - Reading

    /// The page of turns that ends right before `limit`, the start of a line. Reads further
    /// back until it holds a whole page, or the start of the file.
    private static func pageBefore(_ limit: UInt64, path: String) -> (conversation: Conversation, start: UInt64, tail: LineTail) {
        var span = firstSpan
        while true {
            let from = limit > span ? limit - span : 0
            var c = Conversation(), tail = LineTail(at: from)
            tail.read(path, to: limit, skipFirst: from > 0) { c.ingest(line: $0, at: $1) }
            var turns = c.turns
            // Started in the middle of a turn: its start is in the bytes before.
            if from > 0, turns.first?.kind == .notice(Conversation.earlier) { turns.removeFirst() }
            if from == 0 || isWholePage(turns) {
                let cut = pageStart(turns)
                c.setTurns(Array(turns[cut...]))
                let start = from == 0 && cut == 0 ? 0 : UInt64(turns[cut].id)
                return (c, start, tail)
            }
            span *= 4
        }
    }

    private static func identity(of path: String) -> (size: UInt64, file: UInt64?) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return ((attributes?[.size] as? NSNumber)?.uint64Value ?? 0, (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value)
    }

    // MARK: - Measuring

    private static func steps(_ turns: some Collection<Conversation.Turn>) -> Int { turns.reduce(0) { $0 + $1.steps.count } }

    private static func isOver(_ turns: some Collection<Conversation.Turn>) -> Bool {
        QuietChat.shown(turns) > maxTurns || steps(turns) > maxSteps
    }

    private static func isWholePage(_ turns: [Conversation.Turn]) -> Bool {
        QuietChat.shown(turns) >= pageTurns || steps(turns) >= pageSteps
    }

    /// Where the last page of `turns` starts.
    private static func pageStart(_ turns: [Conversation.Turn]) -> Int {
        var i = turns.count, steps = 0
        while i > 0 {
            i -= 1
            steps += turns[i].steps.count
            if QuietChat.shown(turns[i...]) >= pageTurns || steps >= pageSteps { break }
        }
        return sameLineStart(turns, i)
    }

    /// How many turns the first page of `turns` holds.
    private static func pageEnd(_ turns: [Conversation.Turn]) -> Int {
        var i = 0, steps = 0
        while i < turns.count {
            steps += turns[i].steps.count
            i += 1
            if QuietChat.shown(turns[..<i]) >= pageTurns || steps >= pageSteps { break }
        }
        return sameLineStart(turns, i)
    }

    /// One line can start several turns (notices of background tasks), numbered one apart:
    /// reading has to start at the line, so a cut never falls between them.
    private static func sameLineStart(_ turns: [Conversation.Turn], _ index: Int) -> Int {
        var i = index
        while i > 0, i < turns.count, turns[i].id == turns[i - 1].id + 1 { i -= 1 }
        return i
    }
}
