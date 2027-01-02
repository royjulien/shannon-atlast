import SwiftUI

/// Follows what asks, works or is done, and where you are, for the circle at the top: the same rules as the Mac's
/// (`BarNews`). `NewsCircle` and `NewsPanel` draw it.
@MainActor @Observable
final class NewsWatch {
    private(set) var face = BarNews.Face(ring: .quiet)
    /// Beside it, for a few seconds: what's asked, or what's done.
    private(set) var words: String?
    /// The chats that ask, work or are done.
    private(set) var chats: [BarNews.Chat] = []
    /// The profile you're in; nil when you look at all of them.
    private(set) var home: String?

    enum Page: Equatable { case all, chat(UUID) }
    /// What's under the circle.
    var page: Page?

    @ObservationIgnored private var rules = BarNews()
    @ObservationIgnored private var next: Task<Void, Never>?
    /// The rules know windows: here each profile is one, and so are all of them together.
    @ObservationIgnored private var windows: [String: UUID] = [:]
    @ObservationIgnored private var picked: String?

    /// What a look goes by: it's looked again when any of it changes.
    struct Sight: Equatable {
        var chats: [UUID: ChatState] = [:]
        var visible: UUID?
        var picked = "", isOpen = false
    }

    func look(_ link: MacLink, _ sight: Sight) {
        next?.cancel()
        guard let list = link.list else { (face, words, chats) = (.init(ring: .quiet), nil, []); rules = BarNews(); return }
        // Another profile is another place to look from: what's there already isn't news.
        if picked != sight.picked { rules = BarNews(); picked = sight.picked }
        home = list.profiles.count == 1 ? list.profiles[0].id : sight.picked.isEmpty ? nil : sight.picked
        func window(_ profile: String) -> UUID {
            let key = home == nil ? "" : profile
            if let known = windows[key] { return known }
            windows[key] = UUID()
            return windows[key]!
        }
        var items: [BarNews.Item] = [], working: [BarNews.Chat] = []
        for chat in list.chats {
            guard let state = sight.chats[chat.id] else { continue }
            if state == .working { working.append(.init(id: chat.id, window: window(chat.profile), profile: chat.profile, state: .working, since: chat.at)) }
            else { items.append(.init(chat: chat.id, window: window(chat.profile), profile: chat.profile, asking: state == .needsYou)) }
        }
        let again = rules.look(items, from: .init(front: window(home ?? ""), visible: sight.visible.map { [$0] } ?? [], isOpen: sight.isOpen), at: ProcessInfo.processInfo.systemUptime)
        let new = rules.news.map { item in BarNews.Chat(id: item.chat, window: item.window, profile: item.profile, state: item.asking ? .asking : .done, since: list.chats.first { $0.id == item.chat }?.at) } + working
        if new != chats { chats = new }
        let face = rules.face(working: working.count, home: home)
        if face != self.face {
            if let item = face.telling, item != self.face.telling { say(item, in: list) }
            self.face = face
        }
        let words = face.telling.flatMap { item in list.chats.first { $0.id == item.chat }.map { item.asking ? $0.question?.title ?? $0.asks ?? $0.title : $0.title } }?.replacingOccurrences(of: "\n", with: " ")
        if words != self.words { self.words = words }
        next = again.map { wait in
            Task { [weak self, weak link] in
                try? await Task.sleep(for: .seconds(wait))
                if !Task.isCancelled, let self, let link { look(link, sight) }
            }
        }
    }

    func chat(_ id: UUID) -> BarNews.Chat? { chats.first { $0.id == id } }

    /// Under the circle: the one that asks, when there's only one, or all of them.
    func open() {
        let asking = chats.filter { $0.state == .asking }
        page = face.telling.map { .chat($0.chat) } ?? (asking.count == 1 ? .chat(asking[0].id) : .all)
    }

    private func say(_ item: BarNews.Item, in list: ChatList) {
        guard let chat = list.chats.first(where: { $0.id == item.chat }) else { return }
        AccessibilityNotification.Announcement("\(chat.title) \(item.asking ? "needs you. \(chat.question?.title ?? chat.asks ?? "")" : "is done")").post()
    }
}

extension MacLink {
    /// At work again from the moment you answered.
    func state(of chat: ChatList.Chat) -> ChatState {
        guard chat.state == .needsYou, let question = chat.question ?? talks[chat.id]?.question, answered.contains(question.id) else { return chat.state }
        return .working
    }
    /// What it asks, until you've answered.
    func question(of chat: ChatList.Chat) -> Talk.Question? { chat.question.flatMap { answered.contains($0.id) ? nil : $0 } }
    /// What the circle is about. A schedule's run is news only when it asks.
    var newsStates: [UUID: ChatState] {
        var all: [UUID: ChatState] = [:]
        for chat in list?.chats ?? [] where chat.isUnlisted != true && chat.isNews { all[chat.id] = state(of: chat) }
        return all
    }
}

extension BarNews.Face.Ring {
    var mode: VoiceRing.Mode { switch self { case .quiet: .quiet; case .working: .working; case .needsYou: .needsYou; case .done: .done } }
}
extension BarNews.State {
    var mode: VoiceRing.Mode { switch self { case .working: .working; case .done: .done; case .asking: .needsYou } }
    var color: Color { switch self { case .working: Ink.work; case .done: Ink.done; case .asking: Ink.needsYou } }
}

extension Date {
    /// Beside a chat: "now", "12 min", "9:12", "Tue", "Dec 3".
    func short(_ now: Date) -> String {
        let passed = now.timeIntervalSince(self), calendar = Calendar.current
        if passed < 60 { return "now" }
        if passed < 3600 { return "\(Int(passed / 60)) min" }
        if calendar.isDate(self, inSameDayAs: now) { return formatted(date: .omitted, time: .shortened) }
        return passed < 6 * 24 * 3600 ? formatted(.dateTime.weekday(.abbreviated)) : formatted(.dateTime.month(.abbreviated).day())
    }
}
