import Foundation

/// When Shannon asks for a star on GitHub: once your AIs have done a few things well, once more two weeks after a
/// "Not now", and then never again. Never once you've given one.
public struct StarAsk: Codable, Equatable, Sendable {
    /// What your AIs finished without a problem, counted up to `enough`.
    public private(set) var jobs = 0
    /// How many times you said "Not now", and when last.
    public private(set) var refusals = 0
    public private(set) var refusedAt: Date?
    /// You gave one, had given one, or went to the page for it.
    public private(set) var starred = false

    public static let enough = 3
    public static let pause: TimeInterval = 14 * 24 * 3600
    /// A quick reply isn't a job.
    public static let shortest: TimeInterval = 10

    public init() {}

    /// An AI finished something. Whether that's the moment to ask.
    public mutating func finished(after time: TimeInterval, well: Bool, now: Date = Date()) -> Bool {
        guard !over, well, time >= Self.shortest else { return false }
        jobs = min(jobs + 1, Self.enough)
        return jobs == Self.enough && refusedAt.map { now.timeIntervalSince($0) >= Self.pause } ?? true
    }

    public mutating func refuse(now: Date = Date()) { refusals += 1; refusedAt = now }
    public mutating func star() { starred = true }

    /// It never asks again.
    public var over: Bool { starred || refusals >= 2 }
}

extension Conversation {
    /// Whether the last thing asked in a conversation ended as it should: not with an error from the AI's app (a limit
    /// reached, no connection), and not because you stopped it. Read from the end of its file.
    public static func endedWell(_ path: String, reading length: UInt64 = 1024 * 1024) -> Bool {
        guard let file = FileHandle(forReadingAtPath: path), let size = try? file.seekToEnd() else { return false }
        defer { try? file.close() }
        let start = size > length ? size - length : 0
        try? file.seek(toOffset: start)
        var talk = Conversation()
        for line in ((try? file.readToEnd()) ?? Data()).split(separator: UInt8(ascii: "\n")).dropFirst(start > 0 ? 1 : 0) {
            if let object = TranscriptLine.object(String(decoding: line, as: UTF8.self)) { talk.ingest(object) }
        }
        guard let last = talk.turns.last, !last.answer.isEmpty else { return false }
        return !last.notes.contains(where: \.isError) && last.steps.last != .notice(stopped)
    }
}
