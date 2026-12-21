import Foundation
import ShannonCore

/// Claude Code's dialogs (/permissions, /model, /btw…) are drawn in the terminal. Chat
/// shows them itself (ReaderView's DialogCard); with that off, it switches the pane to the
/// terminal while one is open, then back once Claude's message box returns.
extension AppModel {
    /// Sends a message from Chat. A command known to open a dialog switches to the
    /// terminal right away; any other command does if a dialog shows up within a moment.
    func sendFromReader(_ text: String, attaching files: [URL], toPane paneID: UUID) {
        guard files.isEmpty, text.hasPrefix("/"), !dialogsInGodMode else {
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

    @discardableResult
    private func pick(_ option: DialogOption, from current: Int, seen: ClaudeAsk?, in paneID: UUID) async -> Bool {
        guard let session = sessions.existing(paneID), lastPick[paneID].map({ Date().timeIntervalSince($0) > 0.6 }) ?? true else { return false }
        let rows = session.claudeDialog(waiting: true)?.map { String($0.characters) } ?? []
        let now = DialogOption.parse(rows).compactMap { $0 }
        guard now.contains(where: { $0.number == option.number && $0.label == option.label }) else { return false }
        if let seen, let open = ClaudeAsk(rows: rows), !open.isSame(as: seen) { return false }
        lastPick[paneID] = Date()
        let view = session.view, from = now.first(where: \.selected)?.number ?? current
        let key = option.number > from ? "\u{1B}[B" : "\u{1B}[A"
        let steps = abs(option.number - from)
        for _ in 0..<steps {
            view.send(txt: key)
            try? await Task.sleep(for: .milliseconds(45))
        }
        if steps > 0 { try? await Task.sleep(for: .milliseconds(60)) }
        if option.submits { view.send(txt: "\r") }
        return true
    }

    /// Your own words for a question Claude asks: its "type something else", then the words, then ⏎.
    func answerInWords(_ text: String, to ask: ClaudeAsk, in paneID: UUID) {
        guard let option = ask.ownWords else { return }
        Task { @MainActor in
            guard await pick(option, from: ask.current, seen: ask, in: paneID) else { return giveBack(text, to: paneID) }
            try? await Task.sleep(for: .milliseconds(60))
            send(text, toPane: paneID, pressReturn: true, focus: false, answering: true)
        }
    }

    /// What you typed, back in the message field: there was nothing to answer with it any more.
    private func giveBack(_ text: String, _ files: [URL] = [], to paneID: UUID) {
        guard readerDrafts[paneID]?.text.isEmpty ?? true else { return }
        readerDrafts[paneID, default: ReaderDraft()].text = text
        readerDrafts[paneID, default: ReaderDraft()].files = files
        draftsGivenBack += 1
    }

    /// What you typed while Claude waits for an answer: your own words for its question, or instead of what it
    /// wants to do, which isn't allowed then. Never just typed at the box, where ⏎ would pick "Yes".
    func reply(_ text: String, attaching files: [URL] = [], to ask: ClaudeAsk, in paneID: UUID) {
        if ask.ownWords != nil {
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

    /// What Claude's open dialog asks in a pane, if it waits for an answer.
    func ask(in paneID: UUID) -> ClaudeAsk? {
        guard agents[paneID]?.status == .waiting else { return nil }
        return sessions.existing(paneID)?.claudeDialog(waiting: true).flatMap { ClaudeAsk(rows: $0.map { String($0.characters) }) }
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
                let dialog = !session.showsClaudePrompt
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
