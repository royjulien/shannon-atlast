import SwiftUI

/// Where you are in the app: the place, the chat, and what's open over them.
@MainActor @Observable
final class Way {
    enum Sheet: Identifiable, Hashable {
        case new(project: UUID?), account, schedule(UUID)
        var id: Self { self }
    }
    enum Shown: Identifiable {
        case thing(Places.Thing), video(Places.Video)
        var id: String { switch self { case .thing(let thing): "thing" + thing.id; case .video(let video): "video" + video.id } }
    }

    var place = Place.chats
    var path: [UUID] = []
    var sheet: Sheet?
    var shown: Shown?
    var searches = false
    /// Deeper in the account's sheet.
    var showsPlugins = false

    func go(to chat: UUID) {
        (sheet, shown, searches) = (nil, nil, false)
        path = [chat]
    }

    /// What the Mac should look at again for you.
    var looksAt: Place {
        if showsPlugins { return .plugins }
        if case .account = sheet { return .account }
        if !path.isEmpty { return .chats }
        return searches ? .library : place
    }
}

extension Place {
    /// The ones in the bar.
    static let bar: [Place] = [.chats, .library, .videos, .design, .scheduled]

    var name: String {
        switch self { case .chats: "Chats"; case .library: "Library"; case .videos: "Videos"; case .design: "Design"; case .scheduled: "Scheduled"; case .account: "Account"; case .plugins: "Plugins" }
    }

    /// The Mac's sidebar has the same.
    var symbol: String {
        switch self { case .chats: "bubble.left"; case .library: "books.vertical"; case .videos: "film"; case .design: "pencil"; case .scheduled: "clock"; case .account: "person"; case .plugins: "powerplug" }
    }
}
