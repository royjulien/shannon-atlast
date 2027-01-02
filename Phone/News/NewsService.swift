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
            if let (news, hides) = await Self.read(note, played: played, hides: hides) { await news.put(in: content, hides: hides) }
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
}
