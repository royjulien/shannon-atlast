import SwiftUI
import AtlastKit
import ShannonCore

/// An answer being written in a question's card.
struct TypedAnswer {
    let token = UUID()
    var text: String
    /// Where the words go if the question is over first.
    let chat: UUID?
    /// The question, when it's one in an AI's terminal.
    var ask: ClaudeAsk?
}

/// An AI's dialogs (a permission, /model, an update to install) are drawn in its terminal. Chat
/// shows them itself (ReaderView's DialogBox); with that off, it switches the pane to the
/// terminal while one is open, then back once the message field returns.
extension AppModel {
    /// Sends a message from Chat. A command known to open a dialog switches to the
    /// terminal right away; any other command does if a dialog shows up within a moment.
    func sendFromReader(_ text: String, attaching files: [URL], toPane paneID: UUID) {
        guard files.isEmpty, text.hasPrefix("/"), !dialogsInGodMode, cloud(paneID) == nil else {
            send(text, attaching: files, toPane: paneID)
            return
        }
        let known = SlashCommands.opensDialog(text)
        if known { showTerminal(for: paneID) }
        send(text, toPane: paneID, pressReturn: true)
        watchForDialog(in: paneID, alreadySwitched: known)
    }

    /// "Answer in Terminal" for a question Claude asks there: back to Chat once answered.
    func answerInTerminal(_ paneID: UUID) {
        showTerminal(for: paneID)
        watchForDialog(in: paneID, alreadySwitched: true, opened: true)
    }

    /// A click on a numbered option of Claude's dialog: the arrows to it, one at a time as
    /// you'd press them (Claude reads a burst as one key), then ⏎ unless it wants your words.
    ///
    /// `seen` is the question you were shown. If another one has taken its place since (Claude asks for
    /// several things in a row), or you only just answered, the click isn't for it and does nothing.
    func pickDialogOption(_ option: DialogOption, from current: Int, seen: ClaudeAsk? = nil, in paneID: UUID) {
        Task { await pick(option, from: current, seen: seen, in: paneID) }
    }

    /// Whether it was still there to pick.
    @discardableResult
    func pick(_ option: DialogOption, from current: Int, seen: ClaudeAsk?, in paneID: UUID) async -> Bool {
        guard let session = sessions.existing(paneID) else { return false }
        await session.drawn()
        guard lastPick[paneID].map({ Date().timeIntervalSince($0) > 0.6 }) ?? true else { return false }
        func options() -> [DialogOption] {
            guard let open = session.openDialog(waiting: true, now: true) else { return [] }
            return DialogOption.parse(open.text, by: open.ai).compactMap { $0 }
        }
        let now = options()
        guard now.contains(where: { $0.number == option.number && $0.label == option.label }) else { return false }
        if let seen, let open = session.openDialog(waiting: true, now: true)?.ask, !open.isSame(as: seen) { return false }
        lastPick[paneID] = Date()
        if let key = option.key { // it has its own letter: no mark to move
            typedAnswers[paneID] = nil
            session.view.send(txt: key)
            return true
        }
        let view = session.view, from = now.first(where: \.selected)?.number ?? current
        let key = option.number > from ? "\u{1B}[B" : "\u{1B}[A"
        let steps = abs(option.number - from)
        for _ in 0..<steps {
            view.send(txt: key)
            try? await Task.sleep(for: .milliseconds(45))
        }
        // ⏎ only once its mark is on the one you picked: pressed too soon, it would pick another ("Update now").
        for _ in 0..<20 where steps > 0 {
            try? await Task.sleep(for: .milliseconds(60))
            if options().first(where: \.selected)?.number == option.number { break }
        }
        await session.drawn()
        guard let on = options().first(where: \.selected), on.number == option.number else { return false }
        guard option.submits else { return true }
        guard on.label == option.label else { return false }
        typedAnswers[paneID] = nil // answered another way
        view.send(txt: "\r")
        return true
    }

    /// A key its dialog names ("esc skip"), clicked. Not once the dialog is gone: the key would do something else.
    func press(_ key: KeyHint, seen: TerminalSession.OpenDialog, in paneID: UUID) {
        guard let session = sessions.existing(paneID), let open = session.openDialog(waiting: true, now: true), open.keys.contains(key),
              open.ask?.title == seen.ask?.title, lastPick[paneID].map({ Date().timeIntervalSince($0) > 0.6 }) ?? true else { return }
        lastPick[paneID] = Date()
        if key.leaves { typedAnswers[paneID] = nil }
        session.view.send(txt: key.key)
    }

    // MARK: Words written in a question's own card

    /// `by`: its chat, or the question itself when it's asked in the browser. Once what it asks is over without
    /// them (answered in the terminal, or the AI went on), they're back in the chat's message field: never lost.
    func writeAnswer(_ text: String, by id: UUID, chat: UUID?, while asked: @escaping @MainActor (AppModel) -> Bool) {
        if typedAnswers[id] != nil { typedAnswers[id]?.text = text; return }
        guard !text.isEmpty else { return }
        let typed = TypedAnswer(text: text, chat: chat)
        typedAnswers[id] = typed
        Task { @MainActor [weak self] in
            // Its screen can be without the question for a moment, while it's drawn again.
            var gone = 0
            while let self, let left = self.typedAnswers[id], left.token == typed.token {
                gone = asked(self) ? 0 : gone + 1
                if gone == 4 {
                    self.typedAnswers[id] = nil
                    return self.late(left)
                }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    private func late(_ answer: TypedAnswer) {
        guard let chat = answer.chat, !answer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        lateAnswers.insert(chat)
        giveBack(answer.text, to: chat)
    }

    /// The words written for a question an AI asks in its terminal.
    func typedAnswer(to ask: ClaudeAsk, in paneID: UUID) -> Binding<String> {
        Binding { self.typedAnswers[paneID].flatMap { $0.ask?.isSame(as: ask) == true ? $0.text : nil } ?? "" } set: { text in
            // The words for the question before it, not seen to be over yet.
            if let old = self.typedAnswers[paneID], old.ask?.isSame(as: ask) != true { self.typedAnswers[paneID] = nil; self.late(old) }
            self.writeAnswer(text, by: paneID, chat: paneID) { model in
                model.sessions.existing(paneID)?.openDialog(waiting: true)?.ask?.isSame(as: ask) == true
            }
            self.typedAnswers[paneID]?.ask = ask
        }
    }

    /// Return in the card, or its arrow.
    func sendTypedAnswer(to ask: ClaudeAsk, in paneID: UUID) {
        guard let typed = typedAnswers[paneID], typed.ask?.isSame(as: ask) == true,
              case let words = typed.text.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { return }
        typedAnswers[paneID] = nil
        reply(words, to: ask, in: paneID)
    }

    /// The same for one asked in the browser.
    func typedAnswer(to question: BrowserQuestion) -> Binding<String> {
        Binding { self.typedAnswers[question.id]?.text ?? "" } set: { text in
            self.writeAnswer(text, by: question.id, chat: question.chat) { _ in AtlastHost.questions.contains { $0.id == question.id } }
        }
    }

    func sendTypedAnswer(to question: BrowserQuestion) {
        guard let words = typedAnswers[question.id]?.text.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { return }
        typedAnswers[question.id] = nil
        question.reply(words)
    }

    /// Your own words for a question Claude asks: its "type something else", then the words, then ⏎.
    func answerInWords(_ text: String, to ask: ClaudeAsk, in paneID: UUID) {
        guard ask.ownWords != nil || ask.wordsOnly else { return }
        Task { @MainActor in
            if let option = ask.ownWords {
                guard await pick(option, from: ask.current, seen: ask, in: paneID) else { return giveBack(text, to: paneID) }
            } else {
                guard self.ask(in: paneID)?.isSame(as: ask) == true else { return giveBack(text, to: paneID) }
            }
            try? await Task.sleep(for: .milliseconds(60))
            send(text, toPane: paneID, pressReturn: true, focus: false, answering: true)
        }
    }

    /// What you typed, back in the message field: there was nothing to answer with it any more, or the AI it
    /// waited for is gone.
    func giveBack(_ text: String, _ files: [URL] = [], to paneID: UUID) {
        var draft = readerDrafts[paneID] ?? ReaderDraft()
        draft.pending.removeAll { $0.text == text || text.hasPrefix($0.text + "\n\nAttached files:") }
        draft.text = draft.text.isEmpty ? text : text + "\n\n" + draft.text
        draft.files = files + draft.files
        readerDrafts[paneID] = draft
        draftsGivenBack += 1
    }

    /// What you typed while Claude waits for an answer: your own words for its question, or instead of what it
    /// wants to do, which isn't allowed then. Never just typed at the box, where ⏎ would pick "Yes".
    func reply(_ text: String, attaching files: [URL] = [], to ask: ClaudeAsk, in paneID: UUID) {
        if ask.ownWords != nil || ask.wordsOnly {
            answerInWords(([text] + files.map(\.path)).filter { !$0.isEmpty }.joined(separator: " "), to: ask, in: paneID)
        } else if let refuse = ask.refuse {
            Task { @MainActor in
                guard await pick(refuse, from: ask.current, seen: ask, in: paneID) else { return giveBack(text, files, to: paneID) }
                try? await Task.sleep(for: .milliseconds(400))
                // Waits by itself if Claude asks something else first.
                send(text, attaching: files, toPane: paneID, focus: false)
            }
        }
    }

    /// What an AI's open dialog asks in a pane, if it waits for an answer.
    func ask(in paneID: UUID) -> ClaudeAsk? {
        guard agents[paneID]?.status == .waiting else { return nil }
        return sessions.existing(paneID)?.openDialog(waiting: true)?.ask
    }

    /// What a session waits for you to answer, in a line; nil while its question isn't on its screen yet.
    func question(in tab: TerminalTab) -> String? {
        for pane in tab.paneIDs { if let asked = question(ofPane: pane) { return asked } }
        return nil
    }

    func question(ofPane pane: UUID) -> String? {
        if let asked = AtlastHost.questions.first(where: { $0.chat == pane }) { return asked.text }
        if let ask = ask(in: pane) { return ask.question }
        if unsent[pane] != nil { return "\((agents[pane]?.ai ?? .claude).name) didn’t get your message" }
        if pagesWaiting[pane] != nil { return "Has a page waiting for you" }
        if CommandWatch.shared.stuck[pane] != nil { return CommandWatch.Stuck.question }
        if let tab = layout.location(ofPane: pane)?.tab, rang(pane, in: tab) { return "Rang for you" }
        return nil
    }

    private func showTerminal(for paneID: UUID) {
        guard isReading(paneID) else { return }
        toggleReader(paneID)
        dialogPanes.insert(paneID)
        if let view = sessions.existing(paneID)?.view {
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }

    /// Polls Claude's screen: waits up to 3 s for a dialog to open, then for it to close.
    /// Stops if you switch the pane yourself.
    private func watchForDialog(in paneID: UUID, alreadySwitched: Bool, opened: Bool = false) {
        Task { @MainActor [weak self] in
            var opened = opened
            let start = Date()
            while let self, let session = self.sessions.existing(paneID), self.agents[paneID] != nil {
                try? await Task.sleep(for: .milliseconds(250))
                let dialog = !session.showsField
                if !opened {
                    if dialog {
                        opened = true
                        if !alreadySwitched { self.showTerminal(for: paneID) }
                    } else if Date().timeIntervalSince(start) > 3 {
                        break // answered in the conversation, no dialog
                    }
                    continue
                }
                guard self.dialogPanes.contains(paneID), !self.isReading(paneID) else { return } // you switched
                if !dialog { break }
            }
            guard let self, self.dialogPanes.remove(paneID) != nil, !self.isReading(paneID) else { return }
            self.toggleReader(paneID)
        }
    }
}

/// Focus: only Claude's final answers. Chat does it by itself, folding the work lines; in the terminal
/// it's Claude Code's own view (/focus). Shannon types nothing into a session on its own.
extension AppModel {
    func isFocused(_ paneID: UUID) -> Bool {
        if isReading(paneID) { return chatFocus[paneID] ?? startInGodMode }
        return focusRequests[paneID] ?? agents[paneID]?.usage?.focusView
            ?? ClaudeViewMode.startsFocused(cwd: agents[paneID]?.cwd)
    }

    /// A Claude that just started in a pane shows in Chat.
    func claudeStarted(_ paneID: UUID) {
        if startInGodMode, !readerPanes.contains(paneID) { toggleReader(paneID) }
    }

    func toggleFocus(_ paneID: UUID) {
        if isReading(paneID) { chatFocus[paneID] = !isFocused(paneID); return }
        focusRequests[paneID] = !isFocused(paneID)
        send("/focus", toPane: paneID, pressReturn: true)
    }
}
