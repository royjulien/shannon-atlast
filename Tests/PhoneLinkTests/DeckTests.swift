import Foundation
import Testing
@testable import PhoneLink

struct DeckTests {
    private func chat(_ title: String, _ state: ChatState, ago: TimeInterval? = nil, scheduled: Bool = false) -> ChatList.Chat {
        var chat = ChatList.Chat(id: UUID(), title: title, ai: "claude", profile: "work", project: nil, state: state, scheduled: scheduled)
        chat.at = ago.map { Date(timeIntervalSince1970: 1_000_000 - $0) }
        return chat
    }
    private func titles(_ ids: [UUID], _ chats: [ChatList.Chat]) -> [String] { ids.compactMap { id in chats.first { $0.id == id }?.title } }

    @Test func whatAsksComesFirstThenWhatIsDone() {
        var old = chat("old run", .done); old.isUnlisted = true
        let chats = [chat("quiet", .quiet, ago: 5), chat("works", .working, ago: 1), chat("done", .done, ago: 9), chat("asks", .needsYou, ago: 60), chat("asks now", .needsYou, ago: 2),
                     chat("run", .done, ago: 1, scheduled: true), chat("run asks", .needsYou, ago: 90, scheduled: true), chat("still runs", .background, ago: 3), old]
        #expect(titles(Deck.order(chats), chats) == ["asks now", "asks", "run asks", "done", "works", "still runs", "quiet"])
    }

    @Test func aMacThatSaysNoDatesKeepsItsOrder() {
        let chats = [chat("a", .quiet), chat("b", .working), chat("c", .quiet), chat("d", .working)]
        #expect(titles(Deck.order(chats), chats) == ["b", "d", "a", "c"])
    }

    @Test func itIsNotEveryChatThereIs() {
        let quiet = (0..<40).map { chat("q\($0)", .quiet, ago: Double($0)) }
        #expect(Deck.order(quiet).count == Deck.usual)
        #expect(Deck.order(quiet + (0..<9).map { chat("w\($0)", .working) }).count == Deck.usual)
        #expect(Deck.order((0..<50).map { chat("w\($0)", .working) }).count == Deck.most)
    }

    @Test func nothingMovesWhileYouLook() {
        var chats = [chat("asks", .needsYou, ago: 1), chat("done", .done, ago: 1), chat("works", .working, ago: 1), chat("quiet", .quiet, ago: 1)]
        var deck = Deck()
        deck.deal(chats, at: nil)
        #expect(titles(deck.cards, chats) == ["asks", "done", "works", "quiet"])
        // You answered, and another one asks: it comes right after the one you're on.
        chats[0].state = .working
        chats.append(chat("new", .needsYou, ago: 0))
        chats.append(chat("another quiet one", .quiet, ago: 0))
        deck.deal(chats, at: chats[1].id)
        #expect(titles(deck.cards, chats) == ["asks", "done", "new", "works", "quiet"])
        // Closed on the Mac: gone. Yours is gone: dealt anew.
        chats.removeAll { $0.title == "works" }
        deck.deal(chats, at: chats[1].id)
        #expect(titles(deck.cards, chats) == ["asks", "done", "new", "quiet"])
        chats.removeAll { $0.title == "done" }
        deck.deal(chats, at: UUID())
        #expect(titles(deck.cards, chats) == ["new", "asks", "another quiet one", "quiet"])
    }
}

struct NewsTests {
    private func list(_ profiles: Int, _ change: (inout ChatList.Chat) -> Void) -> (ChatList, ChatList.Chat) {
        var list = ChatList(), project = UUID()
        list.profiles = [.init(id: "w", name: "Work"), .init(id: "p", name: "Personal")].suffix(profiles).reversed()
        project = UUID()
        list.projects = [.init(id: project, name: "Shop", dark: 0, light: 0, profiles: ["w"])]
        var chat = ChatList.Chat(id: UUID(), title: "The sale", ai: "claude", profile: profiles == 1 ? "p" : "w", project: project, state: .needsYou)
        change(&chat)
        list.chats = [chat]
        return (list, chat)
    }

    @Test func itSaysWhereAndWhat() {
        let (all, chat) = list(2) { $0.question = .init(id: UUID(), title: "Put it live?", code: "npm run publish", options: [.init(id: 1, label: "Yes", isMain: true), .init(id: 2, label: "No")]) }
        let news = News(false, chat, in: all)
        #expect(news.place == "Work, Shop" && news.body == "Put it live?\nnpm run publish" && news.answers.map(\.label) == ["Yes", "No"])
        #expect(News(false, list(1) { _ in }.1, in: list(1) { _ in }.0).answers.isEmpty)
    }

    @Test func oneThePhoneCantAnswerHasNoButtons() {
        let (all, chat) = list(1) { $0.asks = "Pick a plan" }
        #expect(News(false, chat, in: all).body == "Pick a plan" && News(false, chat, in: all).answers.isEmpty)
        let (more, many) = list(1) { $0.question = .init(id: UUID(), title: "Which?", options: (1...6).map { .init(id: $0, label: "\($0)") }) }
        #expect(News(false, many, in: more).answers.isEmpty) // six don't fit, and four of six would mislead
    }

    @Test func aDoneOneSaysWhatItAnswered() {
        let (all, chat) = list(1) { $0.state = .done; $0.said = "The page is ready." }
        #expect(News(true, chat, in: all).body == "The page is ready.")
    }

    /// A yes is never offered beside a command that's cut.
    @Test func noAnswersWithoutAllOfTheQuestion() {
        func news(_ code: String?, _ more: String? = nil) -> News {
            let (all, chat) = list(1) { $0.question = .init(id: UUID(), title: "Run it?", more: more, code: code, options: [.init(id: 1, label: "Yes", isMain: true), .init(id: 2, label: "No")]) }
            return News(false, chat, in: all)
        }
        #expect(news("npm test", "Runs the tests").body == "Run it?\nnpm test\nRuns the tests")
        #expect(news("npm test").answers.count == 2 && news("npm test").smallAnswers.count == 2)
        let long = String(repeating: "rm x; ", count: 80)
        #expect(news(long).answers.isEmpty && news(long).smallAnswers.isEmpty)
        #expect(news("npm test", "Runs the tests").smallAnswers.isEmpty && news("a\nb").smallAnswers.isEmpty && !news("a\nb").answers.isEmpty)
    }

    @Test func aSmallButtonSaysNoAndKeepsWhatItAgreesTo() {
        func short(_ label: String) -> String { Talk.Option(id: 1, label: label).short }
        #expect(short("No, and tell Claude what to do differently (esc)") == "No" && short("No, keep it") == "No, keep it" && short("Cancel (esc)") == "Cancel")
        // A yes that agrees to more than this once says so in full.
        #expect(short("Yes, and don’t ask again for npm run commands") == "Yes, and don’t ask again for npm run commands")
        #expect(!Talk.Option(id: 1, label: "Nothing else").isNo)
    }

    @Test func wordsAreNeverCutInHalf() {
        #expect("one two three four".shortened(to: 12) == "one two…")
        #expect("short".shortened(to: 12) == "short")
        #expect(String(repeating: "x", count: 30).shortened(to: 10) == "xxxxxxxxx…")
    }

    /// The two ends are updated apart.
    @Test func aListFromAnOlderMacIsRead() throws {
        let old = #"{"mac":"M","profiles":[{"id":"w","name":"Work"}],"projects":[],"chats":[{"id":"00000000-0000-0000-0000-000000000001","title":"T","ai":"claude","profile":"w","state":"done","scheduled":false}],"ais":[],"read":0,"outcomes":[]}"#
        let list = try JSONDecoder().decode(ChatList.self, from: Data(old.utf8))
        #expect(list.chats[0].said == nil && list.chats[0].at == nil && list.profiles[0].color == nil && list.version == nil)
    }
}
