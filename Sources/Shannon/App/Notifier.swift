import AppKit
import ShannonCore
import UserNotifications

/// Tells you of chats that need you or are done when Shannon's circle at the top of the Mac is out of sight (an app in full
/// screen, no room for it): a notification. And how many there are, on the Dock icon.
@MainActor
final class Notifier: NSObject {
    /// Goes to a chat, by its tab.
    private let open: (UUID) -> Void
    private let mac = UNUserNotificationCenter.current()

    init(open: @escaping (UUID) -> Void) {
        self.open = open
        super.init()
        mac.delegate = self
        // The first time, the welcome asks, with the rest of what Shannon uses (Permissions.swift).
        if UserDefaults.standard.bool(forKey: "featuresShown") { MacPermissions.shared.askNotificationsIfNew() }
    }

    struct News {
        enum Kind { case finished, needsInput }
        let kind: Kind
        /// What it asks, or that it's done.
        let headline: String
        let chat: String
        /// Its project.
        let place: String?
        /// What you had asked.
        let asked: String?
    }

    /// A chat has one at a time: this takes the place of its last.
    func post(_ news: News, tab: UUID) {
        let note = UNMutableNotificationContent()
        note.title = news.headline
        note.subtitle = [news.place, news.chat].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        if let asked = news.asked, asked != news.headline { note.body = String(asked.prefix(180)) }
        note.threadIdentifier = tab.uuidString
        let rings = NewsSound.isOn
        // A question always makes a sound: yours when it's on, else the Mac's.
        if rings { note.sound = UNNotificationSound(named: .init(NewsSound.picked.file)) } else if news.kind == .needsInput { note.sound = .default }
        DebugLog.write("notify: \(note.title) | \(note.subtitle)")
        #if DEBUG
        if BackgroundCopy.on { return } // it's tested while you do something else
        #endif
        Task {
            // Not allowed to notify: the sound still comes.
            if rings, await mac.notificationSettings().authorizationStatus != .authorized { NewsSound.play() }
        }
        Task {
            do { try await mac.add(UNNotificationRequest(identifier: tab.uuidString, content: note, trigger: nil)) }
            catch { NSLog("Shannon: couldn't notify: \(error)") }
        }
    }

    /// What one looks like, from the first steps.
    static func sendTest() {
        let content = UNMutableNotificationContent()
        content.title = "Your answer is ready"
        content.body = "This is how Shannon tells you, wherever you are on your Mac."
        content.sound = .default
        #if DEBUG
        if BackgroundCopy.on { return }
        #endif
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test", content: content, trigger: nil))
    }

    /// You've seen the chat: what was said of it goes.
    func clear(tab: UUID) { mac.removeDeliveredNotifications(withIdentifiers: [tab.uuidString]) }

    private func go(to tab: UUID) { open(tab) }

    /// How many chats need you, on the Dock icon.
    var badge = 0 {
        didSet { if badge != oldValue { NSApp.dockTile.badgeLabel = badge == 0 ? nil : String(badge) } }
    }
}

extension Notifier: UNUserNotificationCenterDelegate {
    /// macOS shows none of the app you're in, unless told to. Nothing is said of a chat you have in front of you.
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// You clicked one: its identifier is its chat's.
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive clicked: UNNotificationResponse) async {
        if let tab = UUID(uuidString: clicked.notification.request.identifier) { await go(to: tab) }
    }
}
