import Foundation
import ShannonCore

/// Sessions with any of your AIs (AIAccounts).
extension AppModel {
    /// A new session with this AI, in the project of the tab you're in (or that tab's folder), with a model
    /// and effort if picked. Claude with nothing picked starts the project's own way.
    func newSession(with ai: AIProvider, model: String? = nil, effort: String? = nil, in windowID: UUID,
                    project projectID: UUID? = nil, message: String? = nil, first: String = "") {
        let first = first.trimmingCharacters(in: .whitespacesAndNewlines)
        if ai == .claude, model == nil, effort == nil, first.isEmpty {
            if let projectID { newSession(inProject: projectID, windowID: windowID, message: message, anyAI: false) }
            else { newSession(in: windowID, message: message, anyAI: false) }
            return
        }
        PluginShelf.shared.changedSince = false
        var command = AIAccounts.shared.command(ai, model: model, effort: effort)
        // Gemini takes a first message with -i (alone, it would answer it and quit).
        if ai == .google, message?.isEmpty == false { command += " -i" }
        command = Self.start(command, with: message)
        // A start button's own commands go first (`nvm use 20`); the AI starts once they've worked.
        if !first.isEmpty { command = Launcher.chain(first, then: command) }
        let active = window(windowID)?.activeTab
        var pane: UUID?
        if let project = projectID ?? active.flatMap(project(ofTab:))?.id {
            pane = newTab(inProject: project, windowID: windowID, command: command)
        } else {
            newTab(in: windowID)
            if let tab = window(windowID)?.activeTab, tab.id != active?.id {
                pane = tab.focusedPaneID
                enter(command, in: tab.focusedPaneID)
            }
        }
        guard let pane else { return }
        if message?.isEmpty == false { askedAtStart.insert(pane) }
        if ai != .claude { updatePane(pane) { $0.ai = ai } }
    }

    /// The key you gave in Gemini's own sign-in: kept as in Settings, and its app starts again with it, in the same
    /// chat (nothing was said in it yet).
    func useGeminiKey(_ key: String, in paneID: UUID) {
        AIAccounts.shared.setKey(key, for: .google)
        guard AIAccounts.shared.hasKey(.google), let session = sessions.existing(paneID) else { return }
        startsAgain[paneID] = (AIAccounts.shared.command(.google), Date())
        Task {
            // ⌃C twice leaves it, from any of its screens.
            for _ in 0..<2 {
                session.view.send(txt: "\u{3}")
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// Which AI a pane runs: Claude when Claude Code is there, else the one Shannon started in it.
    func ai(ofPane paneID: UUID) -> AIProvider? {
        if let ai = layout.location(ofPane: paneID)?.tab.pane(paneID)?.ai { return ai }
        if let agent = agents[paneID] { return agent.ai ?? .claude }
        return nil
    }

    /// Who answers what you ask from a new tab, a page or the search: Claude, or your own AI when Claude isn't here.
    var askedAI: AIProvider {
        let accounts = AIAccounts.shared, yours = accounts.defaultAI
        return accounts.ready(.claude) || !accounts.status(yours).ready ? .claude : yours
    }

    /// The AIs ready to start a session with, for menus: "New Session with Grok".
    var readyAIs: [AIProvider] { AIAccounts.shared.added.filter { AIAccounts.shared.ready($0) } }

    func ai(ofTab tab: TerminalTab) -> AIProvider? {
        tab.paneIDs.lazy.compactMap { self.ai(ofPane: $0) }.first
    }
}
