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
    /// The same, as the card says it: what it needs, the rest of its words, and what you do, step by step.
    public let words: AskedWords
    public let detail: String?
    public let choices: [Choice]
    /// It gives access to something: only a click on a choice answers it, never a key or words.
    public let permission: Bool
    /// The pages it's about, the first one first: one "Show the page", or a button per site when it names
    /// several.
    public let pages: [(id: UUID, site: String)]
    /// The profile its page is in.
    public let profile: String?
    private let session: Session
    private let answers: [String]

    init?(_ session: Session) {
        guard let question = session.question else { return nil }
        id = question.id
        chat = session.chat?.id
        title = session.title
        text = question.text
        words = AskedWords(question.text, steps: question.steps)
        detail = question.detail
        choices = question.choices.enumerated().map { i, title in
            Choice(id: i, title: title, profile: question.profiles.indices.contains(i) ? question.profiles[i].id : nil)
        }
        answers = question.choices.enumerated().map { i, title in question.profiles.indices.contains(i) ? question.profiles[i].id : title }
        permission = question.permission
        let tabs = Self.pages(for: question, in: session)
        pages = tabs.map { ($0.id, Self.site($0)) }
        profile = tabs.first?.profile?.home.id
        self.session = session
    }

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
        let named = mentioned(in: ([question.text, question.detail ?? ""] + question.steps).joined(separator: " "), among: candidates)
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
            let bare = host.withoutWWW
            let title = tab.displayTitle.lowercased()
            let at = text.range(of: bare)?.lowerBound
                ?? text.range(of: bare.site).map(\.lowerBound)
                ?? (title.count >= 6 ? text.range(of: title)?.lowerBound : nil)
            guard let at, !found.contains(where: { $0.site == bare }) else { continue }
            found.append((at, tab, bare))
        }
        return found.sorted { $0.at < $1.at }.map(\.tab)
    }

    static func site(_ tab: BrowserTab) -> String { tab.address?.host()?.withoutWWW ?? tab.displayTitle }
    /// Its own way to say no, if it gave one: it takes the place of "Not now".
    public var no: Choice? { permission ? nil : choices.first { ["not now", "later", "skip", "cancel"].contains($0.title.lowercased()) } }
    /// Its one other answer ("Done"), if there's just one.
    public var yes: Choice? {
        let rest = choices.filter { $0 != no }
        return rest.count == 1 && !permission && rest[0].profile == nil ? rest[0] : nil
    }
    /// You go to that page: from here on it's yours, until you answer.
    func hold(_ tab: UUID) { if asking, !permission { session.held.insert(tab) } }
    /// Only if it's still the one being asked: a late click never answers the next question.
    private var asking: Bool { session.question?.id == id }
    public func answer(_ choice: Choice) { if asking, answers.indices.contains(choice.id) { session.answer(answers[choice.id]) } }
    public func reply(_ words: String) { if asking, !permission { session.answer(words) } }
    public func dismiss() { if asking { session.answer("The user dismissed the question without answering.") } }
}

/// A question's words, set out to be read at a glance.
public struct AskedWords: Equatable, Sendable {
    public let title: String
    public let rest: String?
    public let steps: [String]

    /// Steps it gave, or wrote as a list ("1. Click Verify"). Without them, a long question's first sentence is the
    /// title and the others go under it, as they are.
    init(_ text: String, steps given: [String] = []) {
        var steps = given.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let listed = lines.compactMap { $0.wholeMatch(of: /(?:\d{1,2}[.)]|[-•])\s+(.+)/).map { String($0.1) } }
        if steps.isEmpty, listed.count > 1, listed.count < lines.count {
            steps = listed
            lines.removeAll { $0.wholeMatch(of: /(?:\d{1,2}[.)]|[-•])\s+(.+)/) != nil }
        }
        let words = lines.joined(separator: " ")
        var first = words.endIndex
        if words.count > 80 {
            words.enumerateSubstrings(in: words.startIndex..., options: [.bySentences, .substringNotRequired]) { _, range, _, stop in
                first = range.upperBound
                stop = true
            }
        }
        title = words[..<first].trimmingCharacters(in: .whitespaces)
        let after = words[first...].trimmingCharacters(in: .whitespaces)
        rest = after.isEmpty ? nil : after
        self.steps = steps
    }
}

/// A Claude busy in one of its tabs.
public struct BrowserWork: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let chat: UUID?
    public let title: String
    public let doing: String
    let tab: UUID
}
