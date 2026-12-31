import ActivityKit
import Foundation

/// Keeps the Dynamic Island and the Lock Screen as the chats are, while something works or needs you. iOS lets it appear
/// only from the open app; after that it follows whenever iCloud wakes the app.
@MainActor
final class IslandKeeper {
    static let shared = IslandKeeper()
    static let key = "showsIsland"
    private var shown: (state: ChatsActivity.ContentState, at: Date)?
    /// Not heard from for this long, it says so rather than something that may be over.
    private nonisolated static let lasts: TimeInterval = 20 * 60

    private var isOn: Bool { UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true }

    func look(_ link: MacLink) async {
        let state = isOn && link.pair != nil && !link.isDemo && !link.isGone ? Self.state(link, hides: Lock.shared.isOn) : .init()
        guard state.needsYou + state.working > 0 else {
            shown = nil
            await Self.end()
            return
        }
        if Activity<ChatsActivity>.activities.contains(where: { $0.activityState == .active || $0.activityState == .stale }) {
            guard shown.map({ $0.state != state || Date().timeIntervalSince($0.at) > Self.lasts / 3 }) ?? true else { return }
            shown = (state, Date())
            await Self.update(state)
        } else if link.isActive, ActivityAuthorizationInfo().areActivitiesEnabled {
            // You swiped it away: not again for the same.
            guard shown?.state != state else { return }
            shown = (state, Date())
            _ = try? Activity.request(attributes: ChatsActivity(), content: Self.content(state))
        }
    }

    private nonisolated static func content(_ state: ChatsActivity.ContentState) -> ActivityContent<ChatsActivity.ContentState> {
        ActivityContent(state: state, staleDate: Date().addingTimeInterval(lasts), relevanceScore: state.needsYou > 0 ? 100 : 50)
    }
    private nonisolated static func update(_ state: ChatsActivity.ContentState) async { for one in Activity<ChatsActivity>.activities { await one.update(content(state)) } }
    private nonisolated static func end() async { for one in Activity<ChatsActivity>.activities { await one.end(nil, dismissalPolicy: .immediate) } }

    static func state(_ link: MacLink, hides: Bool) -> ChatsActivity.ContentState {
        guard let list = link.list else { return .init() }
        let states = link.newsStates, asking = Deck.order(list.chats).compactMap { id in list.chats.first { $0.id == id && states[id] == .needsYou } }
        var state = ChatsActivity.ContentState(needsYou: asking.count, working: states.values.count { $0 == .working })
        if list.profiles.count > 1 {
            var seen: [String] = []
            for chat in asking where !seen.contains(chat.profile) { seen.append(chat.profile) }
            state.badges = seen.prefix(3).compactMap { id in list.profiles.first { $0.id == id }.map { .init(letter: String($0.name.first ?? "?").uppercased(), color: $0.color ?? 0x6B4E9B) } }
        }
        if !hides, let first = asking.first {
            let news = News(false, first, in: list)
            // Three fit side by side. More are answered in the app.
            let answers = news.answers.count <= 3 ? news.answers.map { ChatsActivity.ContentState.Answer(id: $0.id, label: $0.label.shortened(to: 24), isMain: $0.isMain) } : []
            state.ask = .init(chat: first.id, title: first.title.shortened(to: 80), place: news.place, question: first.question?.id, words: (first.question?.title ?? first.asks ?? "It needs you").shortened(to: 200), answers: answers)
        }
        return state
    }
}
