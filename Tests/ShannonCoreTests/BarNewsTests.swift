import Foundation
import Testing
@testable import ShannonCore

struct BarNewsTests {
    typealias Item = BarNews.Item
    typealias Place = BarNews.Place
    private let home = UUID(), work = UUID(), cafe = UUID()
    private func item(_ window: UUID, _ asking: Bool) -> Item { Item(chat: UUID(), window: window, profile: window == home ? "P" : window == work ? "W" : "H", asking: asking) }
    private func started() -> BarNews { var n = BarNews(); n.look([], from: Place(front: home), at: 0); return n }

    @Test("a question in another profile: its picture and its words for 6 seconds, then the picture, pulsing until you look") func otherProfile() {
        var n = started()
        let it = item(work, true)
        #expect(n.look([it], from: Place(front: home), at: 10) == BarNews.time)
        #expect(n.face(working: 3, home: "P") == .init(ring: .needsYou, profiles: ["W"], telling: it, pulses: true))
        #expect(n.look([it], from: Place(front: home), at: 14) == 2)
        #expect(n.look([it], from: Place(front: home), at: 16) == nil)
        #expect(n.face(working: 3, home: "P") == .init(ring: .needsYou, profiles: ["W"], pulses: true))
        n.look([it], from: Place(front: home, isOpen: true), at: 20)
        #expect(n.face(working: 3, home: "P") == .init(ring: .needsYou, profiles: ["W"]))
        // Closed again: no words a second time.
        n.look([it], from: Place(front: home), at: 21)
        #expect(n.telling == nil && !n.face(working: 0, home: "P").pulses)
        n.look([], from: Place(front: home), at: 22)
        #expect(n.face(working: 3, home: "P") == .init(ring: .working, count: 3))
        #expect(n.face(working: 0, home: "P") == .init(ring: .quiet))
    }

    @Test("a question in your own profile: a plain yellow circle, its words, then how many") func ownProfile() {
        var n = started()
        let it = item(home, true)
        n.look([it], from: Place(front: home), at: 1)
        #expect(n.face(working: 0, home: "P") == .init(ring: .needsYou, telling: it))
        n.look([it], from: Place(front: home), at: 8)
        #expect(n.face(working: 0, home: "P") == .init(ring: .needsYou, count: 1))
    }

    @Test("the chat you're looking at says it itself") func visible() {
        var n = started()
        let it = item(home, true)
        n.look([it], from: Place(front: home, visible: [it.chat]), at: 1)
        #expect(n.telling == nil && n.face(working: 0, home: "P") == .init(ring: .needsYou, count: 1))
    }

    @Test("two profiles ask: both pictures, and how many chats") func two() {
        var n = started()
        let a = item(work, true), b = item(cafe, true), c = item(cafe, true)
        n.look([a], from: Place(front: home), at: 1)
        n.look([a, b], from: Place(front: home), at: 3)
        #expect(n.telling == b) // the newest takes over, with its own 6 seconds
        #expect(n.look([a, b], from: Place(front: home), at: 4) == 5)
        n.look([a, b, c], from: Place(front: home), at: 5)
        n.look([a, b, c], from: Place(front: home), at: 11)
        #expect(n.telling == nil)
        #expect(n.face(working: 2, home: "P") == .init(ring: .needsYou, profiles: ["H", "W"], count: 3, pulses: true))
    }

    @Test("done: words for 6 seconds, after a question's; in the window you're in, its sidebar says it") func done() {
        var n = started()
        let here = item(home, false), there = item(work, false), asks = item(cafe, true)
        n.look([here], from: Place(front: home), at: 1)
        #expect(n.telling == nil)
        n.look([here, there, asks], from: Place(front: home), at: 2)
        #expect(n.telling == asks)
        n.look([here, there, asks], from: Place(front: home), at: 8)
        #expect(n.face(working: 0, home: "P") == .init(ring: .done, profiles: ["W"], telling: there, pulses: true))
        n.look([here, there], from: Place(front: home), at: 14)
        #expect(n.face(working: 1, home: "P") == .init(ring: .working, count: 1))
        // From another app, your own profile's too.
        let later = item(home, false)
        n.look([here, there, later], from: Place(), at: 20)
        #expect(n.face(working: 0, home: "P") == .init(ring: .done, telling: later, pulses: true))
    }

    @Test("what was there when Shannon opened is no news, and answered or read it's gone at once") func gone() {
        var n = BarNews()
        let old = item(work, true)
        n.look([old], from: Place(front: home), at: 0)
        #expect(n.telling == nil && n.fresh.isEmpty && n.face(working: 0, home: "P").ring == .needsYou)
        let new = item(cafe, true)
        n.look([old, new], from: Place(front: home), at: 1)
        #expect(n.telling == new)
        n.look([old], from: Place(front: home), at: 2)
        #expect(n.telling == nil)
        // Done after it asked is news again.
        let done = Item(chat: old.chat, window: work, profile: "W", asking: false)
        n.look([done], from: Place(front: home), at: 3)
        #expect(n.telling == done)
        n.went(to: done.chat)
        #expect(n.telling == nil && n.unseen.isEmpty)
    }

    @Test("whatever happens, the words end after 6 seconds without news, and tell what's there") func anything() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<400 {
            var n = BarNews(), time = 0.0
            let all = (0..<5).map { _ in item([home, work, cafe].randomElement(using: &random)!, .random(using: &random)) }
            var now: [Item] = [], told = 0.0
            for _ in 0..<40 {
                if Int.random(in: 0..<3, using: &random) == 0 { now = all.filter { _ in Bool.random(using: &random) } }
                let place = Place(front: [nil, home, work].randomElement(using: &random)!, isOpen: Int.random(in: 0..<8, using: &random) == 0)
                let step = Double.random(in: 0...4, using: &random), before = n.telling
                time += step
                let again = n.look(now, from: place, at: time)
                told = n.telling != nil && n.telling == before ? told + step : 0
                #expect(told < BarNews.time)
                #expect((again != nil) == (n.telling != nil))
                if let telling = n.telling { #expect(now.contains(telling) && !place.isOpen) }
                #expect(Set(n.news) == Set(now) && n.unseen.isSubset(of: Set(now)))
                if place.isOpen { #expect(n.unseen.isEmpty) }
                let face = n.face(working: 1, home: "P")
                if now.contains(where: \.asking), n.telling?.asking != false { #expect(face.ring == .needsYou) }
            }
            time += 1
            while let again = n.look(now, from: Place(), at: time) { time += again }
            #expect(n.telling == nil)
        }
    }

    @Test("the list: who asks first, then who's done, then who works, each the newest first") func groups() {
        func chat(_ p: String, _ s: BarNews.State, _ t: Double?) -> BarNews.Chat { .init(id: UUID(), window: home, profile: p, state: s, since: t.map(Date.init(timeIntervalSince1970:))) }
        let chats = [chat("P", .working, 90), chat("H", .asking, 10), chat("W", .asking, 50), chat("W", .done, 80), chat("D", .done, 1), chat("W", .asking, nil)]
        let groups = BarNews.grouped(chats)
        #expect(groups.map(\.id) == ["W", "H", "D", "P"])
        #expect(groups[0].chats(.asking).map(\.id) == [chats[2].id, chats[5].id] && groups[0].chats(.done).count == 1 && groups[0].state == .asking)
    }
}

struct AnswerWordsTests {
    @Test("an answer in two lines") func split() {
        let a = AnswerWords.split(["**The winter sale is live.** 14 prices changed, and the banner is at the [top](https://x.y) of the shop.", "- One\n- `two`"])
        #expect(a?.title == "The winter sale is live" && a?.rest == "14 prices changed, and the banner is at the top of the shop.\nOne\ntwo")
        #expect(AnswerWords.split(["Version 0.2 of it is out"])?.title == "Version 0.2 of it is out")
        #expect(AnswerWords.split(["Three flights in May, all in the morning."])?.rest == nil)
        #expect(AnswerWords.split(["```\ncode\n```"]) == nil && AnswerWords.split([]) == nil)
    }
}

struct QuietCommandsTests {
    typealias Key = QuietCommands.Key
    typealias Signs = QuietCommands.Signs
    private let key = Key(pid: 44, started: 1)
    private let still = Signs(work: [44: 10, 45: 3], printed: 0)

    @Test("half an hour without a sign of life looks stuck") func stuck() {
        var q = QuietCommands()
        for t in stride(from: 0.0, to: 1800, by: 30) { q.look([key: still], at: t); #expect(!q.looksStuck(key, at: t)) }
        q.look([key: still], at: 1800)
        #expect(q.looksStuck(key, at: 1800))
        // It printed something after all.
        q.look([key: Signs(work: [44: 10, 45: 3], printed: 7)], at: 1830)
        #expect(!q.looksStuck(key, at: 1830) && q.quiet(key, at: 1890) == 60)
    }

    @Test("a server, a connection or a set time never does") func alive() {
        var q = QuietCommands()
        let serves = Signs(work: [44: 1], printed: 0, talks: true), sleeps = Signs(work: [44: 1], printed: 0, sleeps: true), other = Key(pid: 50, started: 2)
        for t in stride(from: 0.0, through: 20_000, by: 30) { q.look([key: serves, other: sleeps], at: t) }
        #expect(!q.looksStuck(key, at: 20_000) && !q.looksStuck(other, at: 20_000))
    }

    @Test("a look around each second isn't work; a thousandth of a processor is, and so is another program") func idles() {
        var waits = QuietCommands(), works = QuietCommands(), steps = QuietCommands()
        for (n, t) in stride(from: 0.0, through: 3600, by: 30).enumerated() {
            let n = UInt64(n)
            waits.look([key: Signs(work: [44: 10, 45: n * 3_000_000], printed: 0)], at: t)
            works.look([key: Signs(work: [44: 10, 45: n * 60_000_000], printed: 0)], at: t)
            steps.look([key: Signs(work: [44: 10, Int32(100 + n): 5], printed: 0)], at: t)
        }
        #expect(waits.looksStuck(key, at: 3600) && !works.looksStuck(key, at: 3600) && !steps.looksStuck(key, at: 3600))
    }

    @Test("keep waiting: it isn't asked again; another process with the same number is another command") func kept() {
        var q = QuietCommands()
        q.look([key: still], at: 0); q.look([key: still], at: 4000)
        #expect(q.looksStuck(key, at: 4000))
        q.keepWaiting(key)
        q.look([key: still], at: 9000)
        #expect(!q.looksStuck(key, at: 9000))
        let next = Key(pid: 44, started: 9001)
        q.look([next: still], at: 9001)
        #expect(!q.looksStuck(next, at: 9100) && q.looksStuck(next, at: 9001 + 1800) && q.quiet(key, at: 99_999) == 0)
    }

    @Test func words() {
        #expect([30, 60, 1800, 3599, 3600, 7300].map(QuietCommands.words) == ["a moment", "1 minute", "30 minutes", "59 minutes", "1 hour", "2 hours"])
    }

    @Test("the command, out of the line Claude Code starts its shell with") func line() {
        let start = "source /Users/a/.claude/shell-snapshots/s.sh 2>/dev/null || true && setopt NO_X && "
        #expect(CommandLineWords.command(in: ["zsh", "-c", start + "eval 'npm test -- --watch' < /dev/null && pwd -P >| /tmp/c-1-cwd"]) == "npm test -- --watch")
        #expect(CommandLineWords.command(in: ["zsh", "-c", start + "eval 'echo '\"'\"'hi'\"'\"'' \\< /dev/null && pwd -P >| /tmp/c"]) == "echo 'hi'")
        #expect(CommandLineWords.command(in: ["zsh", "-l"]) == nil)
    }

    @Test("a helper's command, found in the helper's own conversation by its number") func helper() {
        let lines = """
            {"timestamp":"2026-12-31T01:38:00.000Z","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"rg foo","description":"Search the notes","run_in_background":true}}]}}
            {"timestamp":"2026-12-31T01:38:01.000Z","toolUseResult":{"backgroundTaskId":"b7"},"message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"Command running in background with ID: b7. Output is being written to: /tmp/x/tasks/b7.output. You will"}]}}
            """
        let found = CommandLineWords.shell("b7", in: Data(lines.utf8))
        #expect(found?.description == "Search the notes" && found?.command == "rg foo" && found?.outputFile == "/tmp/x/tasks/b7.output" && found?.taskID == "b7")
        #expect(CommandLineWords.shell("b8", in: Data(lines.utf8)) == nil)
    }

    @Test func plainWordsForACard() {
        #expect(AnswerWords.plain(["The **page** is ready.\n\n- One\n- Two\n\nTo see it:\n\n```bash\nnpm run dev\n```"]) == "The page is ready.\nOne\nTwo")
        #expect(AnswerWords.plain(["```\nls\n```"]) == nil)
    }
}

@Suite struct WhereANewsLeadsTests {
    private let here = UUID(), work = UUID()
    private func item(_ chat: UUID, _ asking: Bool, _ window: UUID) -> BarNews.Item { .init(chat: chat, window: window, profile: window == here ? "me" : "work", asking: asking) }

    /// A profile that says "needs you" leads to the chat that does, not to the one its window was left on.
    @Test func aProfileLeadsToTheChatThatAsks() {
        var news = BarNews()
        let done = UUID(), asks = UUID(), later = UUID()
        news.look([item(asks, true, work)], from: .init(front: here), at: 0)
        news.look([item(asks, true, work), item(done, false, work)], from: .init(front: here), at: 1)
        #expect(news.chat(in: work) == asks)
        news.look([item(asks, true, work), item(done, false, work), item(later, true, work)], from: .init(front: here), at: 2)
        #expect(news.chat(in: work) == later)
        news.look([item(done, false, work)], from: .init(front: here), at: 3)
        #expect(news.chat(in: work) == done)
        #expect(news.chat(in: here) == nil)
    }
}
