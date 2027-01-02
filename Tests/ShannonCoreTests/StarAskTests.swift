import Foundation
import Testing
@testable import ShannonCore

struct StarAskTests {
    private let day: TimeInterval = 24 * 3600

    @Test func asksAfterTheThirdJobDoneWell() {
        var ask = StarAsk()
        let quick = ask.finished(after: 3, well: true), failed = ask.finished(after: 60, well: false)
        #expect(!quick && !failed && ask.jobs == 0)
        let asks = (1...3).map { _ in ask.finished(after: 60, well: true) }
        #expect(asks == [false, false, true])
    }

    @Test func asksOnceMoreAfterTwoWeeksThenStops() {
        var ask = StarAsk()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for _ in 1...3 { _ = ask.finished(after: 60, well: true, now: now) }
        ask.refuse(now: now)
        let early = ask.finished(after: 60, well: true, now: now + 13 * day), later = ask.finished(after: 60, well: true, now: now + 14 * day)
        #expect(!early && later)
        ask.refuse(now: now + 14 * day)
        let never = ask.finished(after: 60, well: true, now: now + 400 * day)
        #expect(!never && ask.over)
    }

    @Test func neverAfterAStar() throws {
        var ask = StarAsk()
        ask.star()
        let asks = (1...5).map { _ in ask.finished(after: 60, well: true) }
        #expect(!asks.contains(true))
        #expect(try JSONDecoder().decode(StarAsk.self, from: JSONEncoder().encode(ask)) == ask)
    }

    @Test func tellsAGoodEndFromAnError() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("star-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        let ask = #"{"type":"user","message":{"content":"Fix it"}}"#
        let answer = #"{"type":"assistant","message":{"id":"a","content":[{"type":"text","text":"Fixed."}]}}"#
        let error = #"{"type":"assistant","isApiErrorMessage":true,"message":{"id":"b","content":[{"type":"text","text":"You've reached your limit"}]}}"#
        let stop = #"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#
        func well(_ lines: String...) throws -> Bool {
            try Data(lines.joined(separator: "\n").utf8).write(to: file)
            return Conversation.endedWell(file.path)
        }
        #expect(try well(ask, answer))
        #expect(try !well(ask, answer, error))
        #expect(try !well(ask, answer, stop))
        #expect(try !well(ask))
        #expect(try well(ask, answer, error, ask, answer))
        #expect(!Conversation.endedWell(file.path + ".none"))
    }
}
