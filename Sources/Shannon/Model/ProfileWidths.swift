import Foundation
import Observation

/// How wide the sidebar, the right panel and the chat beside a page are, kept per browser profile.
@MainActor @Observable final class ProfileWidths {
    /// The left sidebar.
    var sidebar: Double { didSet { save() } }
    /// The right panel.
    var panel: Double { didSet { save() } }
    /// The chat beside a page, as a share of the two (StagePanes.usualShare until you drag between them).
    var chat: Double { didSet { save() } }

    @ObservationIgnored private let profile: String

    private static let key = "widthsByProfile"
    private static var made: [String: ProfileWidths] = [:]

    static func of(_ profile: String) -> ProfileWidths {
        if let own = made[profile] { return own }
        let own = ProfileWidths(profile)
        made[profile] = own
        return own
    }

    private static var saved: [String: [String: Double]] { UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Double]] ?? [:] }

    /// What a profile that never touched one starts with: how it was left when all of them shared it.
    private init(_ profile: String) {
        self.profile = profile
        let own = Self.saved[profile] ?? [:], shared = UserDefaults.standard
        sidebar = own["sidebar"] ?? shared.object(forKey: "tabSidebarWidth") as? Double ?? WindowContentView.usualSidebar
        panel = own["panel"] ?? shared.object(forKey: "sidebarWidth") as? Double ?? SidebarPanel.usual
        chat = own["chat"] ?? shared.object(forKey: "chatShare") as? Double ?? StagePanes.usualShare
    }

    private func save() {
        var all = Self.saved
        all[profile] = ["sidebar": sidebar, "panel": panel, "chat": chat]
        UserDefaults.standard.set(all, forKey: Self.key)
    }
}
