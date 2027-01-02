import SwiftUI

/// Where you are in the app: the place, the chat, and what's open over them.
@MainActor @Observable
final class Way {
    enum Sheet: Identifiable, Hashable {
        case new(project: UUID?), account, schedule(UUID)
        var id: Self { self }
    }
    enum Shown: Identifiable {
        case page(Opened), video(Places.Video)
        var id: String { switch self { case .page(let page): "page" + page.id.uuidString; case .video(let video): "video" + video.id } }
        static func thing(_ thing: Places.Thing) -> Shown { .page(Opened(thing)) }
    }

    var place = Place.chats
    var path: [UUID] = []
    var sheet: Sheet?
    var shown: Shown?
    var searches = false
    /// Every chat in a list, in place of the cards.
    var showsAll = false
    /// The card you're on.
    var card: UUID?
    /// In a card's field: the bar makes room for the keyboard.
    var isWriting = false
    /// Deeper in the account's sheet.
    var showsPlugins = false

    func go(to chat: UUID) {
        (sheet, shown, searches) = (nil, nil, false)
        path = [chat]
    }

    /// Back to the cards.
    func home() { (path, sheet, shown, searches, showsAll, place) = ([], nil, nil, false, false, .chats) }

    /// The chat in front of you.
    var visible: UUID? { shown != nil || sheet != nil || searches ? nil : path.last ?? (place == .chats && !showsAll ? card : nil) }

    /// A link you pressed: a page opens here, in the app. Mail and the like are for iOS.
    func open(_ url: URL) -> OpenURLAction.Result {
        guard let page = Opened(link: url, chat: path.last) else { return .systemAction }
        shown = .page(page)
        return .handled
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
