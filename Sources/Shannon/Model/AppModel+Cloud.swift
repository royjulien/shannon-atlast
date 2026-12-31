import Foundation
import AtlastKit
import ShannonCore

/// Chats in the cloud, in their tabs (`CloudChats`).
extension AppModel {
    /// The cloud chat in a pane, if it runs there and not in its terminal.
    func cloud(_ paneID: UUID) -> CloudChat? { layout.location(ofPane: paneID)?.tab.pane(paneID)?.cloud }

    /// The terminal an AI draws in: none for a chat in the cloud, whose pane has only an unused shell.
    func screen(of paneID: UUID) -> TerminalSession? { cloud(paneID) == nil ? sessions.existing(paneID) : nil }

    func pane(ofCloud chat: CloudChat) -> UUID? {
        layout.windows.lazy.flatMap(\.tabs).flatMap(\.panes).first { $0.cloud?.id == chat.id }?.id
    }

    /// Its project's folder, else its tab's.
    func cloudFolder(_ chat: CloudChat) -> String? {
        guard let pane = pane(ofCloud: chat), let tab = layout.location(ofPane: pane)?.tab else { return nil }
        return tab.pane(pane)?.cwd ?? project(ofTab: tab)?.folder
    }

    /// Nothing said in this chat yet, so it can still go to the cloud, or come back.
    func isNewChat(_ paneID: UUID) -> Bool {
        if let chat = cloud(paneID) { return CloudChats.shared.isNew(chat) }
        guard let agent = agents[paneID] else { return false }
        return agent.status == .idle && agent.lastPrompt == nil && !agent.resumed && !isHolding(paneID)
    }

    /// Where this chat runs: here or in the cloud. A new one changes in place, its app here waiting unused until
    /// the first message; else a new chat starts there.
    func run(inCloud: Bool, _ paneID: UUID) {
        guard inCloud != (cloud(paneID) != nil), let (windowID, _) = layout.location(ofPane: paneID) else { return }
        let ai = ai(ofPane: paneID) ?? .claude
        guard isNewChat(paneID) else { return inCloud ? newCloudSession(with: ai, in: windowID) : newSession(with: ai, in: windowID) }
        let session = sessions.existing(paneID)
        if inCloud {
            let chat = CloudChat(ai: ai)
            updatePane(paneID) { $0.cloud = chat }
            CloudChats.shared.publish(chat)
        } else if let agent = session?.agent {
            updatePane(paneID) { $0.cloud = nil }
            agentUpdated(paneID: paneID, agent: agent, ref: session?.agentRef)
        } else {
            // Its app here is gone: a new one, in its place.
            newSession(with: ai, in: windowID)
            closePane(paneID)
        }
    }

    func newCloudSession(with ai: AIProvider, in windowID: UUID) {
        let active = window(windowID)?.activeTab
        if let project = active.flatMap(project(ofTab:)) { newTab(inProject: project.id, windowID: windowID) } else { newTab(in: windowID) }
        guard let pane = window(windowID)?.activeTab?.focusedPaneID, pane != active?.focusedPaneID else { return }
        let chat = CloudChat(ai: ai)
        updatePane(pane) { $0.cloud = chat }
        CloudChats.shared.publish(chat)
    }

    func sendToCloud(_ text: String, _ files: [URL] = [], in chat: CloudChat, _ paneID: UUID) {
        guard !text.isEmpty || !files.isEmpty else { return }
        prompted[paneID] = Date()
        // The app that was started here isn't needed any more.
        if CloudChats.shared.isNew(chat), agents[paneID] != nil, sessions.existing(paneID)?.agent != nil {
            sessions.terminate(paneID)
            updatePane(paneID) { $0.agentSession = nil; $0.ai = chat.ai == .claude ? nil : chat.ai }
        }
        CloudChats.shared.send(text.isEmpty ? "Look at this." : text, images: files, in: chat)
    }

    func cloudDidNotTake(_ words: [String], _ chat: CloudChat) {
        guard let pane = pane(ofCloud: chat) else { return }
        bringBack(unsent: words, in: pane)
        if !isVisibleToUser(pane: pane), let agent = agents[pane] { tellNeedsYou(pane, agent) }
    }

    func cloudUpdated(_ paneID: UUID, _ agent: AgentSnapshot) {
        agentUpdated(paneID: paneID, agent: agent, ref: nil, inCloud: true)
        sessionUpdated(paneID: paneID, autoTitle: agent.title ?? "New chat", cwd: nil, inCloud: true)
    }

    /// As Shannon, or a closed window, opens again.
    func bringBackClouds() {
        for pane in layout.windows.flatMap(\.tabs).flatMap(\.panes) {
            if let chat = pane.cloud, agents[pane.id] == nil { CloudChats.shared.bringBack(chat, in: pane.id) }
        }
    }

    /// The chat's own page, kept beside it. `asked` false: it has just got one, shown only if the chat is what you
    /// see; else it comes up when you go to the chat.
    func showCloudPage(_ chat: CloudChat, asked: Bool) {
        guard let url = CloudChats.shared.page(chat), let pane = pane(ofCloud: chat), let (windowID, tab) = layout.location(ofPane: pane) else { return }
        link(tab.id, to: url)
        guard asked || isVisibleToUser(pane: pane) else { return }
        if let profile = tab.browserProfile ?? project(ofTab: tab)?.browserProfile, atlast(windowID).homeProfileID != profile {
            // Its page needs that profile's sign-ins, and a window with one of its own stays in it.
            if AtlastWindow.hasWindowPerProfile { return atlast(windowID).open(url, for: nil, profile: profile) }
            atlast(windowID).show(profile: profile)
        }
        followLink(ofChat: tab.id)
        pick(stage(windowID).pair, in: windowID)
        use(.chat, in: windowID)
    }

    /// Claude's own way to bring a cloud chat to this Mac, in a new chat in the same project.
    func continueHere(_ chat: CloudChat) {
        guard let id = CloudChats.shared.session(chat), let pane = pane(ofCloud: chat), let (windowID, tab) = layout.location(ofPane: pane) else { return }
        let command = AIAccounts.shared.command(.claude) + " --teleport " + AgentSessionRef.shellQuote(id)
        if let project = project(ofTab: tab) { newTab(inProject: project.id, windowID: windowID, command: command); return }
        newTab(in: windowID)
        if let new = window(windowID)?.activeTab?.focusedPaneID, new != pane { enter(command, in: new) }
    }
}
