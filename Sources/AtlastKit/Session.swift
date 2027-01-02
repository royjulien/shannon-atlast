import AppKit
import Observation

/// One connected Claude (a Claude Code session, Claude desktop, Shannon…). It works only in its own tabs.
@MainActor @Observable
final class Session: Identifiable {
    enum State { case idle, working, needsYou, ended }

    struct Question: Identifiable {
        let id: UUID
        let text: String
        /// A line under the question.
        var detail: String?
        /// What you do there, one thing after the other (request_user's `steps`).
        var steps: [String] = []
        let choices: [String]
        /// Set when the choices are profiles, in the same order; the answer is then the profile's id.
        var profiles: [Profile] = []
        /// It gives Claude access to something: answered with a click on a choice, never by a shortcut or in words.
        var permission = false
        /// The tab Claude named as the one you act in (request_user's `tab`).
        var tab: UUID?
        let continuation: CheckedContinuation<String, Never>
    }

    let id = UUID()
    var name = "Claude session"
    var client = ""
    /// The Claude on the other end, once it has said.
    var caller: ClaudeCaller?
    /// You paused this one; the others go on.
    var paused = false
    /// The profile Claude switched to, and those you allowed, for this connection only (see ClaudeProfiles).
    var switchedProfile: String?
    var approvedProfiles: Set<String> = []
    @ObservationIgnored var choosing: Task<Profile, Error>?
    /// Tabs you began to sign in on while a question waits (TabHands).
    @ObservationIgnored var held: Set<UUID> = []
    /// Files outside its project you let it open.
    @ObservationIgnored var allowedFiles: Set<String> = []
    var tabs: [BrowserTab] = []
    var activeTabID: BrowserTab.ID? { didSet { activeTabSince = .now } }
    /// When Claude last went to a tab of its own.
    @ObservationIgnored private(set) var activeTabSince = Date.distantPast
    var state: State = .idle
    /// When Claude last used the browser.
    @ObservationIgnored var lastCall = Date.now
    /// What it's having done right now: several at once, sometimes; and since when there has been something.
    @ObservationIgnored var calls = 0 { didSet { if oldValue == 0, calls > 0 { busySince = .now } } }
    @ObservationIgnored private(set) var busySince = Date.distantPast
    var status = "Connected"
    var question: Question?
    var log: [String] = []
    @ObservationIgnored private var nextRef = 1

    /// The chat it runs in, as Shannon's sidebar names it.
    var chat: ClaudeChat? { caller.flatMap { AppState.shared.profileKeeper?.chat(of: $0) } }
    /// What to call it: the chat's title, else the folder it works in.
    var title: String { chat?.title ?? name }
    func showChat() { if let chat { AppState.shared.profileKeeper?.show(chat) } }

    var activeTab: BrowserTab? { tabs.first { $0.id == activeTabID } ?? tabs.last }

    func add(_ tab: BrowserTab) {
        tab.claudeRef = "t\(nextRef)"
        nextRef += 1
        tabs.append(tab)
        activeTabID = tab.id
    }

    /// What Claude does now, in words; and in which tab, unless it isn't about one.
    func record(_ line: String, inTab: Bool = true) {
        status = line
        if inTab { activeTab?.claude(did: line) }
        let time = Date.now.formatted(date: .omitted, time: .shortened)
        log.append("\(time)  \(line)")
        if log.count > 200 { log.removeFirst() }
    }

    /// Shows the question to the user and waits for the answer (10 minutes at most).
    /// One question at a time: the next waits for the answer to this one.
    func ask(_ text: String, detail: String? = nil, steps: [String] = [], choices: [String], profiles: [Profile] = [], permission: Bool = false,
             tab: UUID? = nil) async -> String {
        while question != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        guard state != .ended else { return "The session ended." }
        guard !Task.isCancelled else { return Self.withdrawn }
        NSApp?.requestUserAttention(.informationalRequest) // none in a test
        state = .needsYou
        record("Needs you: \(text)", inTab: false)
        let asked = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                question = Question(id: asked, text: text, detail: detail, steps: steps, choices: choices, profiles: profiles, permission: permission, tab: tab,
                                    continuation: continuation)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(600))
                    if self?.question?.id == asked { self?.answer("The user did not answer within 10 minutes.") }
                }
                if let tab, !permission { watchPage(tab, answering: asked) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in if self?.question?.id == asked { self?.answer(Self.withdrawn) } }
        }
    }

    /// What asked was stopped (Esc in the chat, or its program is over): nobody waits for the answer.
    private static let withdrawn = "The question was withdrawn."

    /// A question about a page (a code to enter, a sign-in): once you've been in that page and it moves on
    /// (the code went through, you're signed in), that's the answer; nobody has to come back and say so. A page that
    /// asks for the next thing (the password after the email, then a code) isn't the end: the tab stays yours.
    private func watchPage(_ tabID: UUID, answering asked: UUID) {
        Task { @MainActor [weak self] in
            var start: URL?
            var touched = false, calm = 0
            while let self, self.question?.id == asked {
                try? await Task.sleep(for: .milliseconds(400))
                guard self.question?.id == asked else { return }
                guard let tab = self.tabs.first(where: { $0.id == tabID }) else { return }
                let page = tab.webView
                let here = Self.page(page.url)
                if start == nil { start = here; continue }
                if let window = page.window, let responder = window.firstResponder as? NSView,
                   responder === page || responder.isDescendant(of: page) { touched = true }
                guard touched, !page.isLoading, let here, here != start else { calm = 0; continue }
                // A sign-in page draws its fields a moment after it's loaded.
                calm += 1
                guard calm > 3, (page as? PageView)?.isInUse(within: 1.5) != true, await !Autofill.shared.asksForMore(page),
                      self.question?.id == asked, !page.isLoading, Self.page(page.url) == here else { continue }
                self.answer("Done: the user acted in the page and it moved on, to \(here.absoluteString). Check it before going on.")
                return
            }
        }
    }

    /// An address without its #fragment: a page that only scrolled hasn't moved on.
    private static func page(_ url: URL?) -> URL? {
        guard let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.fragment = nil
        return parts.url
    }

    func answer(_ reply: String) {
        guard let question else { return }
        // First, while the tab is still yours: what you filled in there is taken out again.
        Autofill.shared.claudeGoesOn(self)
        self.question = nil
        held = []
        // What asked can be over by now (a program whose time was up): then it works on nothing.
        if state == .needsYou { state = calls > 0 ? .working : .idle }
        record(reply == Self.withdrawn ? reply : "You answered: \(question.profiles.first { $0.id == reply }?.name ?? reply)", inTab: false)
        question.continuation.resume(returning: reply)
    }

    func end() {
        answer("The session ended.")
        state = .ended
        status = "Ended"
        // Its tabs stay, as done, until you close or keep them.
        if tabs.isEmpty { AppState.shared.sessions.removeAll { $0.id == id } }
    }
}
