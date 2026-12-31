import CloudKit
import SwiftUI
import UserNotifications

/// Shannon on the iPhone: the chats that run on your Mac. Nothing runs here; every tap is an order for the Mac.
@main
struct ShannonApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @State private var link = MacLink.shared
    @State private var lock = Lock.shared
    @AppStorage("look") private var look = Look.mac

    var body: some Scene {
        WindowGroup {
            Group {
                if link.pair == nil { ConnectView(link: link) } else { HomeView(link: link) }
            }
            .foregroundStyle(Ink.text)
            .tint(Ink.text)
            .preferredColorScheme(look.scheme(link.list?.look))
            .overlay { if lock.covers(phase) { LockView(lock: lock) } }
            // The code, seen with the Camera app. A link in a web page can't take you from your own Mac to another.
            // From the Dynamic Island, to the chat that asks.
            .onOpenURL { url in
                if url.host() == "chat" { if link.pair != nil { link.cameFor = .init(state: .needsYou, chat: UUID(uuidString: url.lastPathComponent)) }; return }
                if link.pair == nil || link.isGone { link.connect(to: url.absoluteString) }
            }
            .onChange(of: phase, initial: true) { _, phase in
                lock.phase(phase)
                link.isActive = phase == .active
            }
        }
    }
}

final class Delegate: NSObject, UIApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        SignInShelf.finishForgetting()
        AnswerIntent.give = { await MacLink.shared.answerFromOutside(.pick(chat: $0, question: $1, option: $2, label: $3)) }
        if MacLink.shared.pair != nil { application.registerForRemoteNotifications() }
        return true
    }

    /// iCloud says something changed.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await MacLink.shared.woke() ? .newData : .noData
    }

    /// With the app open, the chats show it already.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([]) }

    /// You opened it, or answered right there.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let content = response.notification.request.content, link = MacLink.shared
        func id(_ key: String) -> UUID? { (content.userInfo[key] as? String).flatMap(UUID.init) }
        let chat = id("chat")
        if let chat, let question = id("question") {
            var what: Order.What?
            if let written = response as? UNTextInputNotificationResponse {
                let words = written.userText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !words.isEmpty { what = .answer(chat: chat, question: question, words) }
            } else if let option = response.actionIdentifier.split(separator: " ").last.flatMap({ Int($0) }), response.actionIdentifier.hasPrefix("pick "), let label = (content.userInfo["labels"] as? [String: String])?[String(option)] {
                what = .pick(chat: chat, question: question, option: option, label: label)
            }
            if let what { Task { await link.answerFromOutside(what); done() }; return }
        }
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            link.cameFor = .init(state: CloudRoad.Kind(rawValue: content.categoryIdentifier) == .done ? .done : .needsYou, chat: chat)
        }
        done()
    }
}
