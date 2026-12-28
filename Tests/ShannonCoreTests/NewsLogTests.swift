import Foundation
import Testing
@testable import ShannonCore

struct NewsLogTests {
    @Test("the newest first, a chat once, ten at most, and what still waits stays longest") func keeps() {
        var log = NewsLog()
        let chats = (0..<12).map { _ in UUID() }, asks = chats[0], unread = chats[1]
        for (i, chat) in chats.enumerated() { log.add(chat, asking: chat == asks, at: Date(timeIntervalSince1970: Double(i)), current: [asks: true, unread: false]) }
        #expect(log.entries.count == NewsLog.most)
        #expect(log.entries.first?.chat == chats[11])
        #expect(log.entries.suffix(2).map(\.chat) == [unread, asks])
        log.add(asks, asking: false, at: nil, current: [:])
        #expect(log.entries.count == NewsLog.most && log.entries.first?.chat == asks && log.entries.first?.asking == false)
        // All of them wait: the oldest that's only done goes, then the oldest.
        let all = Dictionary(uniqueKeysWithValues: log.entries.map { ($0.chat, true) })
        let new = UUID()
        log.add(new, asking: true, at: nil, current: all.merging([unread: false, new: true]) { $1 })
        #expect(log.entries.count == NewsLog.most && !log.entries.contains { $0.chat == unread })
        log.keep { $0 == new }
        #expect(log.entries.map(\.chat) == [new])
    }

    @Test("by profile then project, what needs you first") func groups() {
        var log = NewsLog()
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        for chat in [a, b, c, d] { log.add(chat, asking: chat == a, at: nil, current: [:]) } // newest: d
        let profile = [a: "work", b: "home", c: "work", d: "home"], project = [a: "shop", b: "app", c: "site", d: "app"]
        let groups = NewsLog.grouped(log.entries, needsYou: { $0.asking }, profile: { profile[$0.chat]! }, project: { project[$0.chat]! })
        #expect(groups.map(\.id) == ["work", "home"])
        #expect(groups[0].parts.map(\.id) == ["shop", "site"])
        #expect(groups[1].parts.map { $0.entries.map(\.chat) } == [[d, b]])
    }

    @Test("the list: no card opens over it, what's new in it is noticed, and going to another window closes it") func list() {
        let home = UUID(), work = UUID()
        func item(_ window: UUID, _ asking: Bool = false) -> NewsCard.Item { .init(chat: UUID(), window: window, asking: asking) }
        var c = NewsCard()
        c.look([], front: home, at: 0)
        let one = item(work), two = item(work, true), three = item(work)
        c.look([one], front: home, at: 1)
        #expect(c.open != nil && c.fresh == [one])
        c.openList(in: home)
        #expect(c.open == nil && !c.pulses(in: home))
        c.look([one, two], front: home, at: 2)
        #expect(c.open == nil && !c.pulses(in: home) && c.fresh == [two])
        c.rest(in: home)
        #expect(c.open == nil)
        // In another app meanwhile: it's in the list when you're back.
        c.look([one, two, three], front: nil, at: 3)
        #expect(c.pulses(in: home))
        c.look([one, two, three], front: home, at: 4)
        #expect(!c.pulses(in: home) && c.open == nil && c.listing == home && c.fresh.isEmpty)
        c.closeList()
        c.look([one, two, three], front: home, at: 5)
        #expect(c.open == nil)
        c.openList(in: home)
        c.look([one, two, three], front: work, at: 6)
        #expect(c.listing == nil)
    }

    @Test("whatever happens, in whatever order: one of the card and the list, never about this window, and nothing is lost") func anyOrder() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<400 {
            let windows = [UUID(), UUID(), UUID()], chats = (0..<5).map { (UUID(), windows[$0 % 3]) }
            var card = NewsCard(), now: [NewsCard.Item] = [], front: UUID? = windows[0], time = 0.0
            card.look(now, front: front, at: time)
            for _ in 0..<60 {
                time += Double.random(in: 0...4, using: &random)
                switch Int.random(in: 0..<8, using: &random) {
                case 0, 1:
                    let (chat, window) = chats.randomElement(using: &random)!
                    let had = now.first { $0.chat == chat }
                    now.removeAll { $0.chat == chat }
                    if had == nil || Bool.random(using: &random) { now.append(.init(chat: chat, window: window, asking: had.map { !$0.asking } ?? Bool.random(using: &random))) }
                case 2: front = (windows + [nil]).randomElement(using: &random)!
                case 3: if let front { card.rest(in: front) }
                case 4: card.leave()
                case 5: if let front { card.openList(in: front) }
                case 6: card.closeList()
                default: if let item = now.randomElement(using: &random) { card.went(to: item.chat); front = item.window; now.removeAll { $0 == item } }
                }
                card.look(now, front: front, at: time)
                #expect(card.open == nil || card.listing == nil)
                #expect(card.open.map { now.contains($0.item) && $0.window != $0.item.window } ?? true)
                #expect(front == nil || card.listing == nil || card.listing == front)
                #expect(card.unseen.isSubset(of: now) && Set(card.news) == Set(now))
                if let list = card.listing, list == front { #expect(!card.pulses(in: list)) }
            }
        }
    }
}
