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
            .onOpenURL { if link.pair == nil || link.isGone { link.connect(to: $0.absoluteString) } }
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
        if MacLink.shared.pair != nil { application.registerForRemoteNotifications() }
        return true
    }

    /// iCloud says something changed.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await MacLink.shared.woke() ? .newData : .noData
    }

    /// With the app open, the chats show it already.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([]) }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        MacLink.shared.cameFor = .init(state: CloudRoad.Kind(rawValue: response.notification.request.content.categoryIdentifier) == .done ? .done : .needsYou, chat: nil)
        done()
    }
}
