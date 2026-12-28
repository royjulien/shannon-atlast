import AppKit
import AtlastKit
import ShannonCore

/// The conversations your AIs keep on this Mac, for Search: looked up when it opens.
@MainActor @Observable
final class PastChats {
    static let shared = PastChats()
    private(set) var all: [PastChat] = []
    @ObservationIgnored private var index = PastChatIndex()
    @ObservationIgnored private var looking = false

    func look(folders: [String]) {
        guard !looking else { return }
        looking = true
        let index = index, titles = ClaudeLibrary.shared.sessionTitles, home = OtherAIWatcher.home, claude = ClaudeLibrary.chats
        Task {
            let (found, read) = await Task.detached(priority: .userInitiated) {
                var index = index
                let found = index.refresh(home: home, claude: claude, folders: folders, titles: titles)
                return (found, index)
            }.value
            self.index = read
            looking = false
            if found != all { all = found }
        }
    }
}

extension AppModel {
    // MARK: Conversations from before

    /// Those no chat shows now, the last used first.
    var pastChats: [PastChat] {
        let open = Set(agents.values.compactMap(\.sessionID) + layout.windows.flatMap(\.tabs).flatMap(\.panes).compactMap { $0.agentSession?.sessionID })
        return PastChats.shared.all.filter { !open.contains($0.session) }
    }

    func lookForPastChats() {
        PastChats.shared.look(folders: foldersInUse)
    }

    var foldersInUse: [String] { Array(Set(projects.map(\.folder) + layout.windows.flatMap(\.tabs).compactMap(\.cwd))) }

    func projectName(ofFolder folder: String) -> String { Project.holding(folder: folder, in: projects)?.name ?? Folder.short(folder) }

    /// Search with a project's name in it: its sessions, open and earlier.
    func showEarlier(of project: Project, in windowID: UUID) {
        searchStart = project.name
        searching = windowID
    }

    func openPast(_ chat: PastChat, in windowID: UUID) {
        guard chat.ai == .claude || AIAccounts.shared.status(chat.ai) != .notInstalled else {
            Task { await Dialogs.shared.tell("\(chat.ai.name) isn’t on this Mac any more", "Add it in Settings › AI, then open this again.", in: nsWindow(windowID)) }
            return
        }
        openChat(chat.reference(launch: chat.ai == .claude ? nil : AIAccounts.shared.command(chat.ai)), in: windowID)
    }

    // MARK: Messages not sent yet

    private var draftsURL: URL { supportFolder.appending(path: "drafts.json") }

    /// Also those of closed windows, which can be opened again.
    private var allPanes: [UUID] { (layout.windows + layout.closedWindows).flatMap(\.tabs).flatMap(\.paneIDs) }

    /// At launch, before any chat shows.
    func loadDrafts() {
        draftStore = DraftStore.load(draftsURL)
        let panes = Set(allPanes)
        for (pane, kept) in draftStore.chats where panes.contains(pane) {
            var draft = ReaderDraft()
            draft.text = kept.text
            draft.files = kept.files.filter(FileManager.default.fileExists(atPath:)).map { URL(filePath: $0) }
            draft.memory = kept.memory
            readerDrafts[pane] = draft
            if !kept.unsent.isEmpty { bringBack(unsent: kept.unsent, in: pane) }
        }
    }

    /// Chat's field changed. Returns what can be brought back into it now.
    func wrote(_ text: String, in pane: UUID) -> String? {
        readerDrafts[pane, default: ReaderDraft()].text = text
        readerDrafts[pane]?.memory.wrote(text)
        return readerDrafts[pane]?.memory.cleared
    }

    /// What was in the field went to its AI.
    func sentDraft(in pane: UUID) { readerDrafts[pane]?.memory.sent() }

    func saveDraftsSoon() {
        guard draftSave == nil else { return }
        draftSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.saveDrafts()
        }
    }

    func saveDrafts() {
        draftSave?.cancel()
        draftSave = nil
        var store = draftStore
        store.chats = [:]
        for pane in allPanes {
            if let kept = keptDraft(pane), !kept.isEmpty { store.chats[pane] = kept }
        }
        guard store != savedDrafts else { return }
        do { try store.save(draftsURL); savedDrafts = store } catch { NSLog("Shannon: saving drafts failed: \(error)") }
    }

    private func keptDraft(_ pane: UUID) -> KeptDraft? {
        var draft = readerDrafts[pane]
        let words = notTaken(pane)
        // Being written in a question's card, which may be gone by then.
        let answers = typedAnswers.values.filter { $0.chat == pane && !$0.text.isEmpty }.map(\.text)
        if !answers.isEmpty {
            var with = draft ?? ReaderDraft()
            with.text = (answers + [with.text]).filter { !$0.isEmpty }.joined(separator: "\n\n")
            draft = with
        }
        guard draft != nil || !words.isEmpty else { return nil }
        return KeptDraft(text: draft?.text ?? "", files: draft?.files.map(\.path) ?? [], memory: draft?.memory ?? DraftMemory(), unsent: words)
    }

    /// A chat about to close: what's in its field is kept, for Search and for when the conversation is opened again.
    func keepDraft(ofClosing pane: UUID) {
        guard let kept = keptDraft(pane), !kept.words.isEmpty, let (_, tab) = layout.location(ofPane: pane) else { return }
        let session = tab.pane(pane)?.agentSession.flatMap { $0.sessionID.isEmpty ? nil : $0 }
        draftStore.keep(ClosedDraft(draft: kept, chat: title(ofPane: pane, in: tab), session: session, ai: ai(ofPane: pane) ?? session?.ai ?? .claude,
                                    folder: tab.pane(pane)?.cwd ?? tab.cwd, project: tab.projectID))
        saveDraftsSoon()
    }

    /// Open chats with something in their field, for Search.
    var openDrafts: [(tab: TerminalTab, pane: UUID, words: String)] {
        layout.windows.flatMap(\.tabs).flatMap { tab in
            tab.paneIDs.compactMap { pane in
                guard agents[pane] != nil || tab.pane(pane)?.agentSession != nil, let words = keptDraft(pane)?.words, !words.isEmpty else { return nil }
                return (tab, pane, words)
            }
        }
    }

    /// A message from a closed chat: in its conversation again, or in a new chat if nothing had been said in it.
    func open(_ closed: ClosedDraft, in windowID: UUID) {
        if let session = closed.session, openChat(session, in: windowID) != nil { return } // takes its message with it
        let before = window(windowID)?.activeTabID
        newSession(with: closed.ai, in: windowID, project: closed.project.flatMap { project($0) }?.id)
        guard let tab = window(windowID)?.activeTab, tab.id != before else { return }
        draftStore.take(closed.id)
        putBack(closed.draft, in: tab.focusedPaneID)
    }

    func putBack(_ kept: KeptDraft, in pane: UUID) {
        giveBack(kept.words, kept.files.filter(FileManager.default.fileExists(atPath:)).map { URL(filePath: $0) }, to: pane)
        saveDraftsSoon()
    }
}
