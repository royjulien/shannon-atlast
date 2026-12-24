import AppKit
import ShannonCore
import UserNotifications

/// macOS notifications for Claude sessions that need you, plus the Dock badge.
/// Clicking a notification jumps to its tab.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private weak var model: AppModel?
    private let center = UNUserNotificationCenter.current()

    init(model: AppModel) {
        self.model = model
        super.init()
        center.delegate = self
        // The first time, the welcome asks, with the rest of what Shannon uses (Permissions.swift).
        if UserDefaults.standard.bool(forKey: "featuresShown") { MacPermissions.shared.askNotificationsIfNew() }
    }

    enum Kind { case finished, needsInput }

    /// `headline` is what it asks, or that it's done; `place` the project it's in; `detail` what you had asked.
    func post(_ kind: Kind, tabID: UUID, headline: String, title: String, place: String?, detail: String?) {
        let content = UNMutableNotificationContent()
        content.title = headline
        content.subtitle = [place, title].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
        if let detail, !detail.isEmpty, detail != headline { content.body = String(detail.prefix(180)) }
        content.sound = kind == .needsInput ? .default : nil
        DebugLog.write("notify: \(content.title) | \(content.subtitle)")
        #if DEBUG
        if BackgroundCopy.on { return } // it's tested while you do something else
        #endif
        content.threadIdentifier = tabID.uuidString
        content.userInfo = ["tabID": tabID.uuidString]
        // One notification per tab: a newer one replaces the older.
        center.add(UNNotificationRequest(identifier: tabID.uuidString, content: content, trigger: nil)) { error in
            if let error { NSLog("Shannon: notification failed: \(error)") }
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

    func clear(tabID: UUID) {
        center.removeDeliveredNotifications(withIdentifiers: [tabID.uuidString])
    }

    func setBadge(_ count: Int) {
        let label = count > 0 ? "\(count)" : nil
        if NSApp.dockTile.badgeLabel != label { NSApp.dockTile.badgeLabel = label }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Show banners even while the app is active (we only post for tabs you can't see).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = (response.notification.request.content.userInfo["tabID"] as? String).flatMap(UUID.init)
        await MainActor.run { [weak self] in
            if let id { self?.model?.reveal(tabID: id) }
        }
    }
}
