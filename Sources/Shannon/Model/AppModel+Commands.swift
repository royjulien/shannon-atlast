import Foundation
import ShannonCore

/// Running a command Claude asked you to run, from its Run button in the Reader.
extension AppModel {
    static func runKey(_ command: String, claudePane: UUID) -> String { claudePane.uuidString + "\n" + command }

    /// Types the command into a terminal of Claude's tab: the one used last time, else an
    /// idle shell pane, else a new pane split below Claude (in its folder). Keeps you on
    /// Claude (or puts you in that terminal when the command will ask you something), then
    /// watches the command and tells Claude how it went, with its output, and presses Return:
    /// worked, failed (Claude is asked for a fix) or still running. Every run is logged; on
    /// success a pane Shannon opened closes again.
    func runForClaude(_ command: String, from claudePane: UUID, takeKeyboard: Bool = false) {
        guard let tab = layout.location(ofPane: claudePane)?.tab else { return }
        func idle(_ p: UUID) -> Bool {
            tab.paneIDs.contains(p) && agents[p] == nil && liveTmux[p] == nil
                && sessions.existing(p) != nil && sessions.runningCommand(of: p) == nil
        }
        var runPane = runnerPanes[claudePane].flatMap { idle($0) ? $0 : nil }
            ?? tab.paneIDs.first { $0 != claudePane && idle($0) }
        if runPane == nil, let new = splitPane(claudePane, toward: .down) {
            openedRunnerPanes.insert(new)
            _ = sessions.session(for: new, cwd: layout.location(ofPane: new)?.tab.pane(new)?.cwd)
            runPane = new
        }
        guard let runPane, sessions.existing(runPane) != nil, let script = RunScript(command) else { return }
        runnerPanes[claudePane] = runPane
        focusPane(takeKeyboard ? runPane : claudePane)
        if takeKeyboard, let session = sessions.existing(runPane) {
            DispatchQueue.main.async { session.view.window?.makeFirstResponder(session.view) }
        }
        let key = Self.runKey(command, claudePane: claudePane)
        send(script.typed, toPane: runPane, pressReturn: true)
        commandRuns[key] = CommandRun(state: .running, runPane: runPane)
        watch(key, script: script, claudePane: claudePane, runPane: runPane, began: Date())
    }

    /// Polls the run: done when its exit code is written, however long that takes; one
    /// stopped before its end (^C, the shell closed) wrote no exit code. One that never
    /// ends (a server, a watcher) is reported when you press "Tell Claude now".
    private func watch(_ key: String, script: RunScript, claudePane: UUID, runPane: UUID,
                       began: Date, sawRunning: Bool = false, lastSeen: Date? = nil) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            let elapsed = Date().timeIntervalSince(began)
            @MainActor func end(_ outcome: RunOutcome, _ output: String) {
                finish(key, script: script, claudePane: claudePane, runPane: runPane, outcome: outcome, output: output, elapsed: elapsed)
            }
            guard let session = sessions.existing(runPane) else { return end(.stopped, "") }
            // Read only once it's over: a long one's whole terminal, each half second, is a lot.
            @MainActor func output() -> String { Self.output(session.bufferLines(), after: script.marker) }
            let running = session.runningCommand != nil
            if let code = script.exitCode() { return end(code == 0 ? .worked : .failed(code), Self.droppingPrompt(output())) }
            // It started an AI, which waits for you to write: that's a chat, not a command that will end.
            if openedRunnerPanes.contains(runPane), agents[runPane] != nil, session.showsField {
                return openOnItsOwn(key, script: script, claudePane: claudePane, runPane: runPane)
            }
            // Back at the prompt with no exit code: give the shell a moment to write it.
            let idleSince = running ? nil : (lastSeen ?? Date())
            if !running, sawRunning || elapsed > 3, let idleSince, Date().timeIntervalSince(idleSince) > 3 {
                return end(.stopped, Self.droppingPrompt(output()))
            }
            if commandRuns[key]?.reportNow == true { return end(.stillRunning, output()) }
            watch(key, script: script, claudePane: claudePane, runPane: runPane,
                  began: began, sawRunning: sawRunning || running, lastSeen: idleSince)
        }
    }

    /// The pane below the chat closes, and what runs in it goes on as a chat of its own, next to this one. You go
    /// along if you were typing in it.
    private func openOnItsOwn(_ key: String, script: RunScript, claudePane: UUID, runPane: UUID) {
        guard let (wid, tab) = layout.location(ofPane: runPane), tab.isSplit, runPane != tab.id, let pane = tab.pane(runPane) else { return }
        // Its pane's id is the tab's: everything kept by pane stays where it is.
        var own = TerminalTab(id: runPane, autoTitle: paneTitles[runPane] ?? tab.autoTitle, cwd: pane.cwd, agentSession: pane.agentSession, tmuxSession: pane.tmuxSession)
        own.ai = pane.ai
        own.unread = pane.unread
        own.projectID = tab.projectID
        own.browserProfile = tab.browserProfile
        let along = tab.focusedPaneID == runPane && window(wid)?.activeTabID == tab.id
        openedRunnerPanes.remove(runPane)
        runnerPanes[claudePane] = nil
        commandRuns[key]?.state = .opened
        update(wid) {
            $0.updateTab(tab.id) { _ = $0.closePane(runPane) }
            $0.insert(own, at: .beside(tab.id, .after), select: along)
        }
        refreshTabTitle(tab.id)
        refreshTabTitle(runPane)
        tidyUp(script, in: runPane)
    }

    /// The shell may still read the script while what it started runs.
    private func tidyUp(_ script: RunScript, in pane: UUID) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self, sessions.existing(pane)?.runningCommand != nil, script.exitCode() == nil else { return script.remove() }
            tidyUp(script, in: pane)
        }
    }

    /// "Tell Claude now" on a run still going: what it printed so far goes to Claude.
    func reportRunNow(_ command: String, claudePane: UUID) {
        commandRuns[Self.runKey(command, claudePane: claudePane)]?.reportNow = true
    }

    enum RunOutcome: Equatable { case worked, failed(Int32), stillRunning, stopped }

    private func finish(_ key: String, script: RunScript, claudePane: UUID, runPane: UUID,
                        outcome: RunOutcome, output: String, elapsed: TimeInterval) {
        let log = RunScript.log(command: script.command, outcome: outcome, output: output, elapsed: elapsed)
        switch outcome {
        case .worked:
            commandRuns[key]?.state = .succeeded
            closeRunnerIfOpened(runPane, for: claudePane)
        case .stillRunning:
            commandRuns[key]?.state = ShellCommand.looksFailed(output) ? .failed : .stillRunning
        case .failed, .stopped:
            commandRuns[key]?.state = .failed
        }
        script.remove()
        report(command: script.command, outcome: outcome, output: output, elapsed: elapsed, log: log, to: claudePane)
    }

    /// A pane Shannon opened for a run that worked closes again; one you had stays.
    private func closeRunnerIfOpened(_ runPane: UUID, for claudePane: UUID) {
        guard openedRunnerPanes.contains(runPane) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, sessions.runningCommand(of: runPane) == nil else { return }
            openedRunnerPanes.remove(runPane)
            runnerPanes[claudePane] = nil
            closePane(runPane)
        }
    }

    /// What the run printed: the lines after the script's marker line (the screen's empty
    /// rows after it dropped).
    private static func output(_ lines: [String], after marker: String) -> String {
        guard let start = lines.lastIndex(where: { $0.contains(marker) }) else { return "" }
        var out = Array(lines[(start + 1)...])
        while let last = out.last, last.trimmingCharacters(in: .whitespaces).isEmpty { out.removeLast() }
        return out.joined(separator: "\n")
    }

    /// Without the shell's new prompt, its last line once the run is over.
    private static func droppingPrompt(_ output: String) -> String {
        var lines = output.components(separatedBy: "\n")
        if !lines.isEmpty { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// Tells Claude how the run went: the command, the outcome, the last 40 lines of output
    /// and where the full log is; then presses Return for you.
    private func report(command: String, outcome: RunOutcome, output: String, elapsed: TimeInterval,
                        log: URL?, to claudePane: UUID) {
        let fence = "```"
        let took = elapsed < 60 ? "\(Int(elapsed.rounded())) s" : "\(Int(elapsed / 60)) min \(Int(elapsed) % 60) s"
        let lines = output.components(separatedBy: "\n")
        let tail = lines.suffix(40).joined(separator: "\n")
        let headline: String
        var ask: String?
        switch outcome {
        case .worked:
            headline = "I ran this in a terminal and it worked (exit code 0, \(took)):"
        case .failed(let code):
            headline = "I ran this in a terminal and it failed (exit code \(code), \(took)):"
            ask = "Please fix it and give me the corrected command to run."
        case .stillRunning:
            let errors = ShellCommand.looksFailed(output)
            headline = "I ran this in a terminal and it's still running after \(took)"
                + (errors ? ", but it printed errors:" : ":")
            if errors { ask = "Please look at the errors and tell me what to do." }
        case .stopped:
            headline = "I ran this in a terminal but it stopped before finishing (no exit code, \(took)):"
            ask = "Please tell me how to proceed."
        }
        var parts = [headline, "", fence, command, fence, ""]
        if tail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("It printed nothing.")
        } else {
            parts += [lines.count > 40 ? "Its last 40 lines of output:" : "Its output:", "", fence, tail, fence]
        }
        if let log { parts += ["", "Full log: " + log.path] }
        if let ask { parts += ["", ask] }
        send(parts.joined(separator: "\n"), toPane: claudePane, pressReturn: true)
    }
}
