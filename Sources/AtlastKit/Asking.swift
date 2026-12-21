import SwiftUI

// What Claude needs from you in the browser, for the line above the message field.

/// A question one of the Claudes asks: to sign in, to choose, to allow a profile.
@MainActor
public struct BrowserQuestion: Identifiable {
    public struct Choice: Identifiable, Hashable { public let id: Int; public let title: String; public let profile: String? }

    nonisolated public let id: UUID
    /// The chat it's from; nil for a Claude outside Shannon.
    public let chat: UUID?
    public let title: String
    public let text: String
    public let detail: String?
    public let choices: [Choice]
    /// It gives access to something: only a click on a choice answers it, never a key or words.
    public let permission: Bool
    /// The pages it's about, the first one first: one "Show the page", or a button per site when it names
    /// several.
    public let pages: [(id: UUID, site: String)]
    var tab: UUID? { pages.first?.id }
    private let session: Session
    private let answers: [String]

    init?(_ session: Session) {
        guard let question = session.question else { return nil }
        id = question.id
        chat = session.chat?.id
        title = session.title
        text = question.text
        detail = question.detail
        choices = question.choices.enumerated().map { i, title in
            Choice(id: i, title: title, profile: question.profiles.indices.contains(i) ? question.profiles[i].id : nil)
        }
        answers = question.choices.enumerated().map { i, title in question.profiles.indices.contains(i) ? question.profiles[i].id : title }
        permission = question.permission
        pages = Self.pages(for: question, in: session).map { ($0.id, Self.site($0)) }
        self.session = session
    }

    public var hasPage: Bool { !pages.isEmpty }

    /// The page each task is in. The tab Claude named, if it did. Otherwise the pages the question names, by
    /// address or title ("sign in at dash.reviews.io"), in the order it names them: with several tasks open at
    /// once, whatever tab Claude touched last is often another task's. Failing that, a page the chat just
    /// opened for you, if it came after Claude's own last tab, else Claude's tab.
    static func pages(for question: Session.Question, in session: Session) -> [BrowserTab] {
        let browser = AppState.shared.windows.lazy.compactMap(\.browser).first
        var opened: [BrowserTab] = []
        if let chat = session.chat?.id {
            let shown: [Profile] = AppState.shared.openBrowsers.map(\.currentProfile)
            let all: [BrowserTab] = (shown + AppState.shared.profiles).flatMap(\.tabs)
            opened = all.filter { $0.opener?.chat.id == chat }
        }
        let candidates = session.tabs + opened.filter { page in !session.tabs.contains { $0.id == page.id } }
        if let id = question.tab, let named = candidates.first(where: { $0.id == id }) { return [named] }
        let named = mentioned(in: question.text + " " + (question.detail ?? ""), among: candidates)
        if !named.isEmpty { return named }
        let newest = session.chat.flatMap { browser?.newestPage(openedFor: $0.id) }
        if let newest, newest.opener!.at > session.activeTabSince { return [newest] }
        return session.activeTab.map { [$0] } ?? []
    }

    /// The tabs a text names, in the order it names them, one per site (the latest used of a site's tabs).
    static func mentioned(in text: String, among tabs: [BrowserTab]) -> [BrowserTab] {
        let text = text.lowercased()
        var found: [(at: String.Index, tab: BrowserTab, site: String)] = []
        for tab in tabs.reversed() {
            guard let host = tab.address?.host()?.lowercased() else { continue }
            let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            let title = tab.displayTitle.lowercased()
            let at = text.range(of: bare)?.lowerBound
                ?? text.range(of: registrable(bare)).map(\.lowerBound)
                ?? (title.count >= 6 ? text.range(of: title)?.lowerBound : nil)
            guard let at, !found.contains(where: { $0.site == bare }) else { continue }
            found.append((at, tab, bare))
        }
        return found.sorted { $0.at < $1.at }.map(\.tab)
    }

    /// "dash.reviews.io" → "reviews.io"; "shop.example.co.uk" → "example.co.uk".
    static func registrable(_ host: String) -> String {
        let labels = host.split(separator: ".")
        guard labels.count > 2 else { return host }
        let short = labels[labels.count - 1].count == 2 && labels[labels.count - 2].count <= 3
        return labels.suffix(short ? 3 : 2).joined(separator: ".")
    }

    static func site(_ tab: BrowserTab) -> String {
        guard let host = tab.address?.host() else { return tab.displayTitle }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
    /// Only if it's still the one being asked: a late click never answers the next question.
    private var asking: Bool { session.question?.id == id }
    public func answer(_ choice: Choice) { if asking, answers.indices.contains(choice.id) { session.answer(answers[choice.id]) } }
    public func reply(_ words: String) { if asking, !permission { session.answer(words) } }
    public func dismiss() { if asking { session.answer("The user dismissed the question without answering.") } }
}

/// A Claude busy in one of its tabs.
public struct BrowserWork: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let chat: UUID?
    public let title: String
    public let doing: String
    let tab: UUID
}
