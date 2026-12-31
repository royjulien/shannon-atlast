import CloudKit
import UserNotifications

/// iCloud's notification only says that a chat needs you. As it comes, and before it shows, this puts in what the chat is
/// called, what it asks and the answers, from the sealed page the Mac left beside it. Without it, it stays as it was.
final class NewsService: UNNotificationServiceExtension {
    private var work: Task<Void, Never>?
    private var show: (@Sendable () -> Void)?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler done: @escaping (UNNotificationContent) -> Void) {
        nonisolated(unsafe) let content = request.content.mutableCopy() as! UNMutableNotificationContent
        let info = request.content.userInfo, note = CloudRoad.note(of: info), played = info["news"] as? String, hides = info["hides"] != nil
        nonisolated(unsafe) let done = done
        show = { done(content) }
        work = Task {
            if let (news, hides) = await Self.read(note, played: played, hides: hides) { await Self.put(news, in: content, hides: hides) }
            if !Task.isCancelled { done(content) }
        }
    }

    /// iOS waits half a minute at most.
    override func serviceExtensionTimeWillExpire() {
        work?.cancel()
        show?()
    }

    private static func read(_ note: (pair: UUID, name: String)?, played: String?, hides: Bool) async -> (News, hides: Bool)? {
        #if DEBUG
        // Played in the Simulator, which iCloud doesn't notify.
        if let played { return (try? JSONDecoder().decode(News.self, from: Data(played.utf8))).map { ($0, hides) } }
        #endif
        guard let note, let key = NewsKey.load(), note.pair == key.pair.id, let parcel = try? await CloudRoad(pair: note.pair).note(note.name),
              let news = try? key.pair.open(News.self, parcel, from: .mac) else { return nil }
        return (news, key.hides)
    }

    private static func put(_ news: News, in content: UNMutableNotificationContent, hides: Bool) async {
        content.userInfo["chat"] = news.chat.uuidString
        content.threadIdentifier = news.chat.uuidString
        // One that's done waits in the list: it lights no screen and makes no sound.
        if news.isDone { content.interruptionLevel = .passive; content.sound = nil }
        guard !hides else { return }
        (content.title, content.subtitle, content.body) = (news.title, news.place, news.body)
        guard let question = news.question, !question.onMac, !news.answers.isEmpty || (question.options.isEmpty && question.takesWords) else { return }

        content.userInfo["question"] = question.id.uuidString
        content.userInfo["labels"] = Dictionary(uniqueKeysWithValues: news.answers.map { (String($0.id), $0.label) })
        // Only to who can unlock the iPhone.
        var actions = news.answers.map { UNNotificationAction(identifier: "pick \($0.id)", title: $0.label, options: .authenticationRequired) }
        if question.takesWords {
            actions.append(UNTextInputNotificationAction(identifier: "answer", title: news.answers.isEmpty ? "Answer" : "Something else", options: .authenticationRequired, textInputButtonTitle: "Send", textInputPlaceholder: "Your answer"))
        }
        let category = UNNotificationCategory(identifier: "ask " + question.id.uuidString, actions: actions, intentIdentifiers: [])
        let center = UNUserNotificationCenter.current()
        // Each question has its own answers: those of notifications that are gone go too.
        let there = Set(await center.deliveredNotifications().map(\.request.content.categoryIdentifier))
        center.setNotificationCategories(await center.notificationCategories().filter { there.contains($0.identifier) }.union([category]))
        _ = await center.notificationCategories() // it has them by now
        content.categoryIdentifier = category.identifier
    }
}
