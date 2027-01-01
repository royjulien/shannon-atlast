import SwiftUI
import AtlastKit
import ShannonCore

/// What a chat needs from you, whoever asks it (the AI in its terminal, a page, Shannon about a stuck command), so you
/// can answer it away from the chat.
@MainActor
struct ChatAsk: Identifiable {
    struct Answer: Identifiable {
        let id: Int
        let title: String
        var detail: String?
        /// A profile to pick: its picture.
        var profile: String?
        /// The one that goes on with it. A choice between equals has none.
        var isMain = false
        /// What the card says once it's picked; nil: it went to the chat, and the card goes.
        var after: Said? = .sent
        let pick: @MainActor () async -> Bool
    }
    enum Said { case sent, stopped, kept, notStarted }

    /// Another question has another one.
    let id: String
    let pane: UUID
    let title: String
    /// What it means.
    var about: String?
    /// What it wants to run or change, as it is: nobody says yes to what they can't see.
    var code: String?
    var steps: [String] = []
    var answers: [Answer] = []
    /// Your own words, where it takes them.
    var words: Binding<String>?
    var send: @MainActor () -> Void = {}
    /// The only way to answer it is in the chat.
    var onlyInChat: Bool { answers.isEmpty && words == nil }
}

extension AppModel {
    /// What a chat asks now; nil while it isn't on its screen yet.
    func chatAsk(in tab: TerminalTab) -> ChatAsk? {
        let pane = pane(of: tab, .needsYou)
        if let page = AtlastHost.questions.first(where: { $0.chat == pane }) { return chatAsk(page, pane) }
        if let ask = ask(in: pane) { return chatAsk(ask, pane) }
        if let stuck = CommandWatch.shared.stuck[pane] {
            return ChatAsk(id: "stuck \(stuck.id.pid)", pane: pane, title: CommandWatch.Stuck.question, about: stuck.why, answers: [
                .init(id: 0, title: "Stop it", isMain: true, after: .stopped) { CommandWatch.shared.stop(stuck); return true },
                .init(id: 1, title: "Keep waiting", after: .kept) { CommandWatch.shared.keepWaiting(for: stuck); return true },
            ])
        }
        return question(ofPane: pane).map { ChatAsk(id: $0, pane: pane, title: $0) }
    }

    /// One that isn't in words Shannon can read: a login, a dialog it doesn't know.
    func unreadAsk(in tab: TerminalTab) -> ChatAsk {
        let pane = pane(of: tab, .needsYou)
        return ChatAsk(id: "unread", pane: pane, title: "\((agents[pane]?.ai ?? .claude).name) is asking you something")
    }

    private func chatAsk(_ question: BrowserQuestion, _ pane: UUID) -> ChatAsk {
        var ask = ChatAsk(id: question.id.uuidString, pane: pane, title: question.words.title, about: [question.words.rest, question.detail].compactMap { $0 }.joined(separator: "\n").nonBlank,
                          steps: question.words.steps)
        // What you do on a page starts there.
        let page = question.pages.first
        if let page {
            ask.answers.append(.init(id: -2, title: question.pages.count > 1 ? "Show \(page.site)" : "Show the page", isMain: true, after: nil) { [weak self] in
                guard let self, let window = layout.location(ofPane: pane)?.windowID else { return false }
                go(toWindow: window)
                atlast(window).showPage(of: question, at: 0)
                return true
            })
        }
        ask.answers += question.choices.filter { $0 != question.no }.map { choice in
            .init(id: choice.id, title: choice.title, profile: choice.profile, isMain: page == nil && choice == question.yes) { question.answer(choice); return true }
        }
        ask.answers.append(.init(id: -1, title: question.no?.title ?? "Not now") { if let no = question.no { question.answer(no) } else { question.dismiss() }; return true })
        if !question.permission {
            ask.words = typedAnswer(to: question)
            ask.send = { [weak self] in self?.sendTypedAnswer(to: question) }
        }
        return ask
    }

    private func chatAsk(_ ask: ClaudeAsk, _ pane: UUID) -> ChatAsk {
        let isClaude = agents[pane]?.ai == nil
        func answer(_ option: DialogOption, _ title: String? = nil, isMain: Bool = false) -> ChatAsk.Answer {
            .init(id: option.number, title: title ?? option.label, detail: ask.details[option.number], isMain: isMain) { [weak self] in
                await self?.pick(option, from: ask.current, seen: ask, in: pane) == true
            }
        }
        let key = ask.title + (ask.subject ?? "") + ask.options.map(\.label).joined()
        if ask.isPermission, ask.isPlain || isClaude, let allow = ask.allow, let refuse = ask.refuse {
            // A plan, a tool of another app: what it's about is over the question, in the chat.
            guard let subject = ask.subject else { return ChatAsk(id: key, pane: pane, title: ask.title) }
            return ChatAsk(id: key, pane: pane, title: ask.question, about: ask.about?.replacingOccurrences(of: "\n\n", with: " "),
                           code: ask.isPlain || subject.contains("/") ? subject : nil, answers: [answer(allow, ask.yes, isMain: true), answer(refuse, "Not now")])
        }
        if ask.title == AntigravityTrust.asks, let yes = ask.options.first(where: { $0.label.hasPrefix("Yes") }) {
            return ChatAsk(id: key, pane: pane, title: ask.title, about: ask.note, answers: [
                answer(yes, AntigravityTrust.yesWords),
                .init(id: -1, title: AntigravityTrust.noWords, after: .notStarted) { [weak self] in self?.putOff[pane] = ask.title; return true },
            ])
        }
        // Several to tick, and Gemini's sign-in: the card for its key is in the chat.
        guard ask.isSimple, !ask.picksSeveral, ask.title != GeminiSignIn.asks else { return ChatAsk(id: key, pane: pane, title: ask.title) }
        // To chat about it, you open the chat.
        var mine = ChatAsk(id: key, pane: pane, title: ask.title, about: ask.note, answers: ask.options.filter { $0.submits && $0.label != "Chat about this" }.map { answer($0) })
        if ask.ownWords != nil || ask.wordsOnly {
            mine.words = typedAnswer(to: ask, in: pane)
            mine.send = { [weak self] in self?.sendTypedAnswer(to: ask, in: pane) }
        }
        return mine
    }
}

private extension String {
    var nonBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
