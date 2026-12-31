import Foundation
import PhoneLink
import ShannonCore

/// What each chat last said and what it does now, for its card on the phone. Read from its conversation, one at a time
/// and only when that changed: the ones that ask or are done always, the others while a phone looks on.
@MainActor
final class PhoneGlance {
    private struct Seen {
        var path: String? = nil, changed: Date? = nil
        /// Read as it was in this state, at this change.
        var read: (changed: Date, state: ChatState)? = nil
        var said: String? = nil, doing: String? = nil
        var state: ChatState, since: Date? = nil
    }
    private var seen: [UUID: Seen] = [:]
    private var reading = false
    private var dated = Date.distantPast
    /// The ones read besides those that ask, are done or work.
    private static let most = 10
    static let mostWords = 320

    func fill(_ list: inout ChatList, _ model: AppModel, watched: Bool) {
        let now = Date(), looks = now.timeIntervalSince(dated) > (watched ? 2 : 10)
        if looks { dated = now }
        let there = Set(list.chats.map(\.id))
        seen = seen.filter { there.contains($0.key) }
        var pictures: [UUID: String] = [:]
        for thing in PhonePlaces.shared.places(model, fresh: watched).things {
            if let chat = thing.open, let picture = thing.picture, pictures[chat] == nil, PhonePlaces.shared.isOfLastAnswer(thing, chat, model) { pictures[chat] = picture }
        }

        for i in list.chats.indices {
            let chat = list.chats[i], path = model.agents[chat.id]?.transcriptPath
            var its = seen[chat.id] ?? Seen(state: chat.state)
            let isNew = seen[chat.id] == nil
            if its.path != path { (its.path, its.changed, its.read) = (path, nil, nil) }
            if looks || its.changed == nil, let path { its.changed = Self.changed(path) }
            let last = model.agents[chat.id]?.lastWord(fileChanged: its.changed)
            // It was so when Shannon opened: since its last message, most likely.
            if isNew { its.since = last } else if its.state != chat.state { (its.state, its.since) = (chat.state, now) }
            // One that's over goes by its last message. When Shannon opens again, every chat changes its state and its file.
            if chat.state != .working, chat.state != .needsYou, last != nil || chat.state == .quiet { its.since = last }
            if chat.state != .working { its.doing = nil }
            seen[chat.id] = its
            (list.chats[i].said, list.chats[i].doing, list.chats[i].at, list.chats[i].picture) = (its.said, its.doing, its.since, pictures[chat.id])
        }
        readOne(list, watched: watched)
    }

    /// What it says is what it said last. One with no conversation to read has nothing more to wait for.
    func hasRead(_ chat: UUID) -> Bool { seen[chat].map { $0.path == nil || $0.read?.state == $0.state } ?? true }

    private static func changed(_ path: String) -> Date? { (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date }

    private func readOne(_ list: ChatList, watched: Bool) {
        guard !reading else { return }
        let news = list.chats.filter { $0.isUnlisted != true && ($0.state == .needsYou || $0.state == .done || (watched && $0.state == .working)) }
        let cards = Set(news.map(\.id)), others = watched ? Deck.order(list.chats).filter { !cards.contains($0) }.prefix(Self.most) : []
        guard let id = (news.map(\.id) + others).first(where: { id in
            guard let its = seen[id], let changed = its.changed else { return false }
            return its.read.map { $0.changed != changed || $0.state != its.state } ?? true
        }), let its = seen[id], let path = its.path, let changed = its.changed else { return }
        reading = true
        Task { [weak self] in
            let feed = ConversationFeed(path: path)
            await feed.open()
            defer { self?.reading = false }
            guard let self, seen[id]?.path == path else { return }
            let turns = feed.conversation.turns
            let words = its.state == .needsYou ? turns.last?.saidLast : nil
            let answer = words.flatMap { $0.isEmpty ? nil : $0 } ?? turns.last(where: { !$0.answer.isEmpty })?.answer ?? []
            seen[id]?.read = (changed, its.state)
            seen[id]?.said = AnswerWords.plain(answer).map { $0.shortened(to: Self.mostWords) }
            if seen[id]?.state == .working, let doing = turns.last?.doingNow { seen[id]?.doing = doing }
        }
    }
}
