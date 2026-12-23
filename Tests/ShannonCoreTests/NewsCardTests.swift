import Foundation
import Testing
@testable import ShannonCore

struct NewsCardTests {
    typealias Item = NewsCard.Item
    private let home = UUID(), work = UUID(), third = UUID()
    private func done(_ window: UUID) -> Item { Item(chat: UUID(), window: window, asking: false) }
    private func asks(_ window: UUID) -> Item { Item(chat: UUID(), window: window, asking: true) }
    private func started() -> NewsCard { var c = NewsCard(); c.look([], front: home, at: 0); return c }

    @Test("it opens where you are, folds back after a few seconds, and the circle pulses until the pointer rests on it") func opens() {
        var c = started()
        let it = done(work)
        #expect(c.look([it], front: home, at: 10) == NewsCard.time)
        #expect(c.open?.item == it && c.open?.window == home)
        #expect(c.pulses(in: home) && !c.pulses(in: work))
        #expect(c.look([it], front: home, at: 14) == 2)
        #expect(c.look([it], front: home, at: 16) == nil)
        #expect(c.open == nil && c.pulses(in: home))
        c.look([it], front: home, at: 100)
        #expect(c.open == nil && c.pulses(in: home))
        // On the circle: it opens again and stays, and the circle rests for good.
        c.rest(in: home)
        #expect(c.open?.item == it && !c.pulses(in: home))
        #expect(c.look([it], front: home, at: 160) == nil && c.open != nil)
        c.leave()
        #expect(c.look([it], front: home, at: 160) == NewsCard.after)
        c.look([it], front: home, at: 162)
        #expect(c.open == nil && !c.pulses(in: home))
    }

    @Test("the pointer on the card keeps it") func held() {
        var c = started()
        let it = asks(work)
        c.look([it], front: home, at: 1)
        c.rest(in: home)
        c.look([it], front: home, at: 60)
        #expect(c.open?.item == it)
        // Something else in the meantime waits: nothing moves under the pointer.
        let other = asks(third)
        c.look([it, other], front: home, at: 61)
        #expect(c.open?.item == it)
        c.leave()
        c.look([it, other], front: home, at: 61)
        #expect(c.open?.item == other && c.open?.held == false)
    }

    @Test("while you're in another app it waits for you") func away() {
        var c = started()
        let one = done(work), two = asks(work), three = done(third)
        c.look([one], front: nil, at: 5)
        c.look([one, two, three], front: nil, at: 500)
        #expect(c.open == nil && c.pulses(in: home))
        // Back: one card, for the one that needs you, not three in a row.
        c.look([one, two, three], front: home, at: 900)
        #expect(c.open?.item == two && c.elsewhere(than: home).count == 3)
        // Left again in the middle: the rest of its time is for when you're back.
        c.look([one, two, three], front: home, at: 903)
        c.look([one, two, three], front: nil, at: 903)
        c.look([one, two, three], front: nil, at: 2000)
        #expect(c.look([one, two, three], front: home, at: 2000) == 3)
        c.look([one, two, three], front: home, at: 2004)
        #expect(c.open == nil)
    }

    @Test("back in the window it's in, its own sidebar tells it") func itsOwnWindow() {
        var c = started()
        let it = done(work)
        c.look([it], front: nil, at: 5)
        c.look([it], front: work, at: 6)
        #expect(c.open == nil && !c.pulses(in: work))
        c.look([it], front: home, at: 7)
        #expect(c.open == nil && c.pulses(in: home))
    }

    @Test("one that needs you isn't pushed aside by one that's done, which comes after it") func order() {
        var c = started()
        let first = asks(work), second = done(third)
        c.look([first], front: home, at: 1)
        c.look([first, second], front: home, at: 2)
        #expect(c.open?.item == first)
        c.look([first, second], front: home, at: 7)
        #expect(c.open?.item == second)
        // The other way round it takes its place at once.
        let third = asks(work)
        c.look([first, second, third], front: home, at: 8)
        #expect(c.open?.item == third)
    }

    @Test("read or answered, it goes; done after it asked is news again") func gone() {
        var c = started()
        let chat = UUID(), question = Item(chat: chat, window: work, asking: true), answer = Item(chat: chat, window: work, asking: false)
        c.look([question], front: home, at: 1)
        c.look([], front: home, at: 2)
        #expect(c.open == nil && !c.pulses(in: home))
        c.look([answer], front: home, at: 3)
        #expect(c.open?.item == answer)
        c.went(to: chat)
        #expect(c.open == nil && !c.pulses(in: home))
        c.look([answer], front: home, at: 4)
        #expect(c.open == nil && !c.pulses(in: home))
    }

    @Test("what was there when Shannon opened only pulses") func atStart() {
        var c = NewsCard()
        let it = done(work)
        c.look([it], front: home, at: 0)
        #expect(c.open == nil && c.pulses(in: home))
    }

    @Test("whatever happens, in any order", arguments: 0..<40) func anyOrder(_ seed: UInt64) {
        var random = Seeded(state: seed &* 7919 &+ 1)
        let windows = [home, work, third], chats = (0..<4).map { _ in UUID() }
        var c = NewsCard(), now: [Item] = [], front: UUID? = home, time = 0.0, pointer = false
        // Told to you as a card, or noticed: each item that's still there, sooner or later.
        c.look([], front: front, at: 0)
        for _ in 0..<600 {
            let before = c
            var looked = true
            switch Int.random(in: 0..<9, using: &random) {
            case 0, 1:
                let i = Int.random(in: 0..<4, using: &random), was = now.first { $0.chat == chats[i] }
                now.removeAll { $0.chat == chats[i] }
                if was == nil || Bool.random(using: &random) { now.append(Item(chat: chats[i], window: windows[i % 3], asking: was?.asking != true && Bool.random(using: &random))) }
            case 2: if !now.isEmpty { now.remove(at: Int.random(in: 0..<now.count, using: &random)) }
            case 3: front = ([nil] + windows).randomElement(using: &random)!
            case 4: if let front { c.rest(in: front); pointer = true }; looked = false
            case 5: c.leave(); pointer = false; looked = false
            case 6: if let card = c.open { c.went(to: card.item.chat); now.removeAll { $0.chat == card.item.chat }; pointer = false }
            default: time += Double.random(in: 0...4, using: &random)
            }
            if looked {
                let again = c.look(now, front: front, at: time)
                #expect((again != nil) == (c.open != nil && c.open?.held == false && c.open?.window == front))
            }
            if let card = c.open {
                // Never about something that's gone, nor in the window it's about; only where you are, or last were.
                #expect(looked == false || now.contains(card.item))
                #expect(card.item.window != card.window)
                #expect(front == nil || card.window == front || !looked)
                #expect(!card.held || pointer)
            }
            #expect(c.unseen.isSubset(of: c.news))
            // It starts pulsing only for something new.
            #expect(c.unseen.subtracting(before.unseen).isDisjoint(with: before.news))
            #expect(Set(c.elsewhere(than: home)) == Set(c.news.filter { $0.window != home }))
        }
        // Left alone in one window, it always folds, and nothing's left to tell.
        c.leave()
        for _ in 0..<12 { time += NewsCard.time; c.look(now, front: home, at: time) }
        #expect(c.open == nil)
        let last = done(work)
        c.look(now + [last], front: home, at: time)
        #expect(c.open?.item == last)
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
