import AppKit
import UniformTypeIdentifiers
import Observation
import ShannonCore
import AtlastKit

/// Opens and closes real windows on behalf of the model.
@MainActor
protocol WindowManaging: AnyObject {
    func openWindow(for windowID: UUID)
    func closeWindow(for windowID: UUID)
    func focusWindow(for windowID: UUID)
    func moveWindow(for windowID: UUID, to frame: WindowFrame)
    func isOpen(_ windowID: UUID) -> Bool
    /// Opens it behind the other apps' windows, without the keyboard: a routine's run, while you do something else.
    func openBehind(_ windowID: UUID)
}

enum DragPayload: Equatable {
    case tab(UUID)
    case group(UUID)
}

struct ProjectDropHint: Equatable {
    let project: UUID
    let after: Bool
}

struct DropHint: Equatable {
    let windowID: UUID
    let target: DropTarget
}

/// Single source of truth for the UI. Every layout mutation goes through
/// `mutate`, which also schedules a debounced save.
@MainActor
@Observable
final class AppModel {
    private(set) var layout: AppLayout

    // Transient UI state (not persisted).
    /// What works, asks and is done in every window, for the circle at the top of the Mac.
    let news = NewsWatch()
    /// What each window shows: the chat, a page, or both.
    var stages: [UUID: WindowStage] = [:]
    /// Shannon is opening: the wordmark shows until what was open is back (Launching.swift).
    var launching = true
    /// The window showing the welcome, the first time Shannon opens (Welcome.swift).
    var welcoming: UUID?
    /// A new Shannon's one session, until your AI starts in it (`startFirstChat`).
    var firstChat: UUID?
    /// The chats resumed as Shannon opened, which the opening waits for.
    @ObservationIgnored var resumingAtLaunch: [UUID] = []
    /// The chats out of sight as Shannon opened, waiting their turn to resume behind the ones you see.
    @ObservationIgnored var resumingLater: [UUID] = []
    /// Pages chats opened while you were elsewhere (a sign-in), by the chat's pane: they come up when you go to it, and
    /// the chat needs you until you do.
    var pagesWaiting: [UUID: UUID] = [:]
    /// A design or page from the Library, open inside it.
    struct Viewed { let thing: MadeThing; let page: EmbeddedPage }
    var viewing: [UUID: Viewed] = [:]
    /// The video playing in Videos, by window.
    var watching: [UUID: MadeVideo] = [:]
    /// The browser in each window, made the first time the window shows.
    @ObservationIgnored var atlastWindows: [UUID: AtlastWindow] = [:]
    /// Where the tabs and the address sit (Settings → Appearance).
    var browserVibe = BrowserVibe.current {
        didSet {
            UserDefaults.standard.set(browserVibe.rawValue, forKey: BrowserVibe.key)
            NotificationCenter.default.post(name: BrowserVibe.changed, object: nil)
        }
    }
    /// Chat's Focus (only Claude's answers), per pane, once you've switched it there.
    var chatFocus: [UUID: Bool] = [:]
    /// Questions you folded to one line, in every window, until you open them again.
    var foldedQuestions: Set<UUID> = []
    /// What an AI asks before it starts, that you left for later, by pane.
    var putOff: [UUID: String] = [:] {
        didSet { for pane in putOff.keys where oldValue[pane] == nil { clearAttention(pane: pane, reason: "left for later") } }
    }
    /// Panes where the keys for an answer are on their way.
    @ObservationIgnored var startAnswered: Set<UUID> = []

    /// Terminal.app's tabs you can bring over, and the window that asks.
    var importing: (candidates: [ImportCandidate], windowID: UUID)?
    /// The window whose search (⌘K) is open.
    var searching: UUID?
    /// What Search opens with in its field.
    @ObservationIgnored var searchStart: String?
    /// The chat whose AI, model, permissions and memory show over its window.
    var sessionCard: UUID?
    var renamingTabID: UUID?
    var editingGroupID: UUID?
    /// The project whose editor is open (in the sidebar of the window it was opened from).
    var editingProject: (id: UUID, windowID: UUID)?
    var currentDrag: DragPayload?
    var dropHint: DropHint?
    /// A project being dragged to a new place in the sidebar, and where it would land.
    /// Apart from `currentDrag`: a project never goes into a tab strip or its own window.
    var projectDrag: UUID?
    var projectDropHint: ProjectDropHint?
    var activeProjectDropHint: ProjectDropHint? { projectDrag == nil ? nil : projectDropHint }
    /// What views draw: a hint only counts while a drag is actually in flight.
    var activeDropHint: DropHint? { currentDrag == nil ? nil : dropHint }
    /// Panes that rang the bell, or whose Claude finished or asked something, while you
    /// weren't looking at them. In a split tab only the focused pane counts as looked at. A chat's is kept with
    /// it (`TerminalPane.unread`), for the next time Shannon opens.
    private(set) var attentionPanes: Set<UUID> = []
    /// Until when a pane's Claude is still starting up: loading a resumed session.
    /// Work begun before then isn't an answer (`agentStatusChanged`).
    @ObservationIgnored private var startupUntil: [UUID: Date] = [:]
    /// When you last looked at a session, since Shannon opened.
    @ObservationIgnored private(set) var lastSeen: [UUID: Date] = [:]
    /// Panes whose Claude was started with a message (a routine, Design, "Ask Claude"): its first turn,
    /// however quick, is the answer you're waiting for.
    @ObservationIgnored var askedAtStart: Set<UUID> = []
    /// When each pane's AI was last sent a Return (typed, or from Chat) since it started. A reopened conversation
    /// asked nothing since then has nothing new to say: the turns it ends (Claude loading, a transcript that
    /// stopped mid-turn) aren't answers, so a relaunch leaves every conversation gray.
    @ObservationIgnored var prompted: [UUID: Date] = [:]
    /// Panes whose Claude asks something in the terminal before its chat starts.
    private(set) var claudeAsking: Set<UUID> = []
    /// Messages for another AI that came while it worked, in order (`send`).
    @ObservationIgnored private var heldMessages: [UUID: [(text: String, focus: Bool)]] = [:]
    /// When another AI was last given a message.
    @ObservationIgnored private var handedOver: [UUID: Date] = [:]
    /// Per pane, the messages of yours its AI didn't take: the chat shows them as not sent.
    private(set) var unsent: [UUID: [String]] = [:] { didSet { saveDraftsSoon() } }
    @ObservationIgnored private var confirming: [UUID: Task<Void, Never>] = [:]
    /// Per pane, what you sent since its AI was last done, and the look for it in the AI's field after Esc.
    @ObservationIgnored private var given: [UUID: [(text: String, files: [URL])]] = [:]
    @ObservationIgnored private var takingBack: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var stoppedAt: [UUID: Date] = [:]
    /// Panes whose last message is in the field again: the conversation no longer shows it.
    @ObservationIgnored var takenBack: Set<UUID> = []
    /// Panes whose next message has images before it.
    @ObservationIgnored private var imagesGiven: Set<UUID> = []
    /// Messages with images still going in, by chat: the next one waits, or both went as one.
    @ObservationIgnored private var givingImages: [UUID: (number: Int, task: Task<Void, Never>)] = [:]
    /// When each pane's Claude last went busy.
    @ObservationIgnored private var busySince: [UUID: Date] = [:]
    /// Tabs you marked unread yourself (their panes are in `attentionPanes` too).
    var markedUnread: Set<UUID> = []
    /// Tabs with a pane waiting for you.
    var attention: Set<UUID> { Set(attentionPanes.compactMap { layout.location(ofPane: $0)?.tab.id }) }
    /// Per pane, the name its shell or Claude gives it (the tab's own name follows the focused pane).
    private(set) var paneTitles: [UUID: String] = [:]
    /// Tabs that printed output while in the background.
    private(set) var activity: Set<UUID> = []
    /// What runs in each terminal: "npm run dev", or "-zsh" when nothing does (not persisted).
    var running: [UUID: String] = [:]
    /// Claude Code sessions running in panes (a tab's own pane has the tab's id).
    private(set) var agents: [UUID: AgentSnapshot] = [:]

    /// Tabs in a sidebar on the left (the default), or in a strip along the top.
    var tabsOnLeft = UserDefaults.standard.object(forKey: "tabsOnLeft") as? Bool ?? true {
        didSet { UserDefaults.standard.set(tabsOnLeft, forKey: "tabsOnLeft") }
    }

    /// The agents strip under panes whose Claude started subagents.
    var showAgentStrip = UserDefaults.standard.object(forKey: "showAgentStrip") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showAgentStrip, forKey: "showAgentStrip") }
    }

    /// A pane split off downward (⇧⌘D, or the terminal a Run button opens under Claude):
    /// its share of the height.
    var bottomPaneHeight = UserDefaults.standard.object(forKey: "bottomPaneHeight") as? Double ?? 0.3 {
        didSet { UserDefaults.standard.set(bottomPaneHeight, forKey: "bottomPaneHeight") }
    }
    static let bottomPaneHeights: [Double] = [0.2, 0.3, 0.4, 0.5]

    /// New Claude sessions show Chat, with Claude's Focus view on.
    var startInGodMode = UserDefaults.standard.object(forKey: "startInGodMode") as? Bool ?? true {
        didSet { UserDefaults.standard.set(startInGodMode, forKey: "startInGodMode") }
    }

    /// Selecting text in Chat copies it, as in the terminal.
    var copyOnSelect = UserDefaults.standard.object(forKey: "readerCopyOnSelect") as? Bool ?? true {
        didSet { UserDefaults.standard.set(copyOnSelect, forKey: "readerCopyOnSelect") }
    }

    /// Claude's dialogs (/permissions, /model, its questions…) show inside Chat and take
    /// its keys; off switches the pane to the terminal while one is open.
    var dialogsInGodMode = UserDefaults.standard.object(forKey: "dialogsInGodMode") as? Bool ?? true {
        didSet { UserDefaults.standard.set(dialogsInGodMode, forKey: "dialogsInGodMode") }
    }

    /// On launch, resume every pane's Claude session (and tmux) without waiting for a click.
    var resumeOnLaunch = UserDefaults.standard.object(forKey: "resumeOnLaunch") as? Bool ?? true {
        didSet { UserDefaults.standard.set(resumeOnLaunch, forKey: "resumeOnLaunch") }
    }

    @ObservationIgnored let sessions = SessionRegistry()
    @ObservationIgnored let clipboard = ClipboardHistory()
    @ObservationIgnored let commands = QuickCommands()
    /// Chat's window on each Claude session's transcript, kept while the session runs:
    /// a tab you come back to shows its conversation at once instead of reading it again.
    @ObservationIgnored private var feeds: [String: ConversationFeed] = [:]
    @ObservationIgnored weak var windows: WindowManaging?
    @ObservationIgnored var notifier: Notifier?
    @ObservationIgnored private let store: LayoutStore
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Where Shannon keeps its files: the layout, the routines, what Claude made.
    var supportFolder: URL { store.url.deletingLastPathComponent() }

    init(store: LayoutStore = .default()) {
        self.store = store
        var loaded = store.load() ?? AppLayout()
        let migrating = loaded.projects == nil
        if migrating {
            loaded.projects = Self.projectsFromFolders(of: &loaded)
        }
        self.layout = loaded
        attentionPanes = Set(loaded.windows.flatMap(\.tabs).flatMap(\.unreadChats))
        sessions.model = self
        sessions.syncReaderZoom() // a zoom saved from last time
        clipboard.localSource = { [weak self] in
            guard let self, let wid = (NSApp.keyWindow as? TerminalWindow)?.windowID else { return nil }
            return self.window(wid)?.activeTab?.displayTitle
        }
        clipboard.start()
        if migrating { scheduleSave() }
        loadDrafts()
        // Saved before 0.2.14, which left out an AI nothing had been said to.
        for pane in layout.windows.flatMap(\.tabs).flatMap(\.panes) where pane.agentSession == nil && pane.tmuxSession == nil {
            if let ai = pane.ai { updatePane(pane.id) { $0.agentSession = .unsaid(ai, launch: nil, cwd: pane.cwd) } }
        }
    }

    // MARK: - Sidebar

    /// The right panel, open or closed: kept per browser profile, as the left sidebar is.
    private var panelByProfile = UserDefaults.standard.dictionary(forKey: "rightPanelByProfile") as? [String: Bool] ?? [:]
    /// What a profile that never touched it starts with: how it was left when all of them shared one.
    @ObservationIgnored private let panelBefore = UserDefaults.standard.bool(forKey: "sidebarOpen")

    /// In a second window of a profile, for web tabs alone (one dragged out), it starts closed, and opening it
    /// there is for that window.
    private var panelOfPages: [UUID: Bool] = [:]
    private func isAside(_ windowID: UUID, changed: [UUID: Bool]) -> Bool {
        guard window(windowID)?.isEmpty == true else { return false }
        if changed[windowID] != nil { return true }
        let profile = atlast(windowID).homeProfileID
        return layout.windows.contains { $0.id != windowID && (atlastWindows[$0.id]?.homeProfileID ?? $0.browserProfile) == profile }
    }

    /// In a small window the panel takes the place of everything else, so it steps aside for whatever you turn to, and
    /// when the window gets that small. It's back once there's room.
    private var panelGaveWay: Set<UUID> = []
    func panelGivesWay(in windowID: UUID) {
        if stage(windowID).narrow, isSidebarOpen(windowID) { panelGaveWay.insert(windowID) }
    }
    func panelHasRoom(in windowID: UUID) { if panelGaveWay.contains(windowID) { panelGaveWay.remove(windowID) } }

    /// Windows where it stepped aside for a chat and its changes, side by side, until those close.
    private var panelMadeRoom: Set<UUID> = []
    func panelMakesRoom(in windowID: UUID) { if isSidebarOpen(windowID) { panelMadeRoom.insert(windowID) } }
    func panelTakesRoomBack(in windowID: UUID) { if panelMadeRoom.contains(windowID) { panelMadeRoom.remove(windowID) } }

    func isSidebarOpen(_ windowID: UUID) -> Bool {
        if panelGaveWay.contains(windowID) || panelMadeRoom.contains(windowID) && review(in: windowID) != nil { return false }
        if isAside(windowID, changed: panelOfPages) { return panelOfPages[windowID] ?? false }
        return panelByProfile[atlast(windowID).homeProfileID] ?? panelBefore
    }

    func setSidebar(_ windowID: UUID, open: Bool) {
        panelHasRoom(in: windowID)
        panelTakesRoomBack(in: windowID)
        if isAside(windowID, changed: panelOfPages) { panelOfPages[windowID] = open; return }
        panelByProfile[atlast(windowID).homeProfileID] = open
        UserDefaults.standard.set(panelByProfile, forKey: "rightPanelByProfile")
    }

    func toggleSidebar(_ windowID: UUID) { setSidebar(windowID, open: !isSidebarOpen(windowID)) }

    /// The left sidebar folded to its rail, kept per browser profile: folding it in one
    /// profile's window leaves the others as they were.
    private var railByProfile = UserDefaults.standard.dictionary(forKey: "sidebarRailByProfile") as? [String: Bool] ?? [:]

    /// In a second window of a profile, for web tabs alone, it starts folded, and opening it there is for that window.
    private var railOfPages: [UUID: Bool] = [:]

    func isRail(_ windowID: UUID) -> Bool {
        if isAside(windowID, changed: railOfPages) { return railOfPages[windowID] ?? true }
        return railByProfile[atlast(windowID).homeProfileID] ?? false
    }

    func setRail(_ windowID: UUID, _ rail: Bool) {
        if isAside(windowID, changed: railOfPages) { railOfPages[windowID] = rail; return }
        railByProfile[atlast(windowID).homeProfileID] = rail
        UserDefaults.standard.set(railByProfile, forKey: "sidebarRailByProfile")
    }

    /// How wide the parts of a window are: dragging an edge in one profile's window leaves the others as they were.
    func widths(_ windowID: UUID) -> ProfileWidths { .of(atlast(windowID).homeProfileID) }

    /// Types a saved command into the window's focused pane, then presses Return if it asks to.
    func run(_ command: QuickCommand, inWindow windowID: UUID, pressReturn: Bool? = nil) {
        guard let t = window(windowID)?.activeTab else { return }
        send(command.text, toPane: t.focusedPaneID, pressReturn: pressReturn ?? command.pressReturn)
    }

    /// Types `text` into a pane as a paste, then presses Return if asked. Return goes a
    /// beat later, so a program reading the paste as one chunk (Claude Code's prompt)
    /// sees it as its own key press, not pasted text. A pane showing its Reader keeps
    /// the keyboard in the Reader.
    ///
    /// While Claude's question is open it waits until that's answered: typed at the box, the Return would
    /// pick its first option, "Yes". `answering`: this is the answer.
    func send(_ text: String, toPane paneID: UUID, pressReturn: Bool, focus: Bool = true, answering: Bool = false,
              held: Bool = false) {
        if let chat = cloud(paneID) { if pressReturn { sendToCloud(text, in: chat, paneID) }; return }
        guard let s = sessions.existing(paneID) else { return }
        if !answering, pressReturn, asksSomething(paneID) {
            whenAnswered(paneID, orGone: { $0.giveBack(text, to: paneID) }) { $0.send(text, toPane: paneID, pressReturn: true, focus: focus) }
            return
        }
        // ChatGPT, Grok and Gemini lose a message typed while they work (Codex took it and never ran it): it
        // waits here, in order, and goes in once they're done. Claude reads one mid-turn, so it goes at once.
        if !answering, !held, pressReturn, agents[paneID]?.ai != nil,
           !readyForMessage(paneID) || heldMessages[paneID]?.isEmpty == false {
            hold(text, toPane: paneID, focus: focus)
            return
        }
        if pressReturn, !answering { note(given: text, [], to: paneID) }
        if pressReturn, agents[paneID]?.ai != nil { handedOver[paneID] = Date() }
        s.view.pasteText(text)
        // Never into a terminal you can't see: one under a place, behind the page, or in another session.
        if focus, !isReading(paneID), let (wid, tab) = layout.location(ofPane: paneID), stage(wid).chatInUse,
           window(wid)?.activeTabID == tab.id { s.view.window?.makeFirstResponder(s.view) }
        guard pressReturn else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pasteTime(text)) { [weak self, weak view = s.view] in
            // A question can come up in that moment; the text waits in Claude's message box meanwhile.
            if !answering, let self, self.asksSomething(paneID) { self.whenAnswered(paneID) { _ in view?.send(txt: "\r") } }
            else { view?.send(txt: "\r") }
            if !answering { self?.confirm(text, in: paneID) }
        }
    }

    /// A long paste takes the program a moment to take in; Return before that is lost in it.
    private static func pasteTime(_ text: String) -> TimeInterval { min(0.6, 0.08 + Double(text.count) / 8000) }

    /// Sees that a message was taken. A Return can be lost on a long one: it stood in ChatGPT's field, unsent, and
    /// nothing said so. While it's still there, Return again. Lost whole by a ChatGPT that was still starting,
    /// it goes in once more. Then the chat says it wasn't sent.
    private func confirm(_ text: String, in paneID: UUID) {
        // A command may leave no trace.
        guard let first = text.first, !"/!#".contains(first), agents[paneID] != nil else { return }
        let sent = Date(), before = agents[paneID]?.lastPrompt
        settle(unsent: text, in: paneID)
        confirming[paneID]?.cancel()
        // Images went in before the words: those can't be sent again alone.
        let pastes = imagesGiven.remove(paneID) == nil ? 2 : 0
        confirming[paneID] = Task { @MainActor [weak self] in
            await self?.seeTaken(text, in: paneID, sent: sent, before: before, pastes: pastes)
            if !Task.isCancelled { self?.confirming[paneID] = nil }
        }
    }

    private func seeTaken(_ text: String, in paneID: UUID, sent: Date, before: String?, pastes: Int) async {
        var pastes = pastes, looks = 0, returns = 0, pasted = 0, stuck: [String]?
        func noted(_ looks: Int?) {
            guard let stuck else { return }
            MissedMessage.note(agents[paneID]?.ai ?? .claude, returns: returns, pasted: pasted, taken: looks, screen: stuck)
        }
        while true {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let agent = agents[paneID], let session = sessions.existing(paneID) else { return }
            if asksSomething(paneID) { continue }
            looks += 1
            // In its conversation: sent, whatever its screen looks like.
            if let prompt = agent.lastPrompt, prompt != before, AIScreen.isSame(prompt, text) { return noted(looks) }
            if session.holds(text) {
                if looks == 3 { stuck = MissedMessage.masked(session.screenRows()) }
                if looks <= 3 || looks % 3 == 0 { returns += 1; session.view.send(txt: "\r") }
            } else if agent.status == .busy || busySince[paneID].map({ $0 > sent }) == true || agent.lastPrompt != before || session.shows(text) {
                return noted(looks)
            } else if pastes > 0, looks >= pasted + (pasted == 0 ? 2 : 6), session.isNewChat {
                pastes -= 1
                pasted = looks
                stuck = MissedMessage.masked(session.screenRows())
                DebugLog.write("agent \(paneID.uuidString.prefix(4)) lost its first message: sent again")
                session.view.pasteText(text)
                try? await Task.sleep(for: .seconds(Self.pasteTime(text)))
                guard !Task.isCancelled else { return }
                session.view.send(txt: "\r")
            }
            // A new ChatGPT chat can be a while before it takes anything: a Return or a whole message is lost until
            // then. "Not sent" too soon left it to you to press "Send again", which then worked. Last in each look:
            // a message just taken isn't in its field either.
            if looks > 6, looks > 30 || agent.ai == nil || !(session.holds(text) || session.isNewChat) { break }
        }
        guard let agent = agents[paneID], let session = sessions.existing(paneID), session.holds(text) || agent.ai != nil else { return }
        DebugLog.write("agent \(paneID.uuidString.prefix(4)) didn't take a message, returns=\(returns)")
        noted(nil)
        unsent[paneID, default: []].append(text)
        if !isVisibleToUser(pane: paneID) { tellNeedsYou(paneID, agent) }
    }

    /// "Send again", under a message that wasn't sent; `edit` puts it back in Chat's field instead.
    func retry(_ text: String, in paneID: UUID, edit: Bool = false) {
        settle(unsent: text, in: paneID)
        if cloud(paneID) != nil { return edit ? giveBack(text, to: paneID) : send(text, toPane: paneID, pressReturn: true) }
        guard let session = sessions.existing(paneID), agents[paneID] != nil, !edit else {
            if sessions.existing(paneID)?.holds(text) == true { sessions.existing(paneID)?.view.send(txt: "\u{3}") } // out of its field
            return giveBack(text, to: paneID)
        }
        guard session.holds(text) else { return send(text, toPane: paneID, pressReturn: true) }
        session.view.send(txt: "\r")
        confirm(text, in: paneID)
    }

    /// What an AI didn't take, or was still to get.
    func notTaken(_ paneID: UUID) -> [String] { (unsent[paneID] ?? []) + (heldMessages[paneID]?.map(\.text) ?? []) + (cloud(paneID).map(CloudChats.shared.waiting) ?? []) }

    func bringBack(unsent words: [String], in paneID: UUID) { unsent[paneID] = words }

    private func settle(unsent text: String, in paneID: UUID) {
        guard var left = unsent[paneID], let i = left.firstIndex(of: text) else { return }
        left.remove(at: i)
        unsent[paneID] = left.isEmpty ? nil : left
    }

    /// Another AI can take a message: its message field is up (typed over a question, the Return would answer
    /// it), it isn't working, and not still taking in the last one (it shows it's working a moment after Return,
    /// and Shannon sees that at its next look).
    private func readyForMessage(_ paneID: UUID) -> Bool {
        guard let agent = agents[paneID] else { return true }
        // One still in its field, maybe: the next would be typed onto it.
        guard sessions.existing(paneID)?.takesMessage != false, confirming[paneID] == nil else { return false }
        return agent.status != .busy && Date().timeIntervalSince(handedOver[paneID] ?? .distantPast) > Self.handOverTime
    }

    static let handOverTime: TimeInterval = 5

    /// The Return of a message just handed over would answer a question opened under it.
    func mayOpenQuestions(_ paneID: UUID) -> Bool {
        dialogsInGodMode && isReading(paneID) && Date().timeIntervalSince(handedOver[paneID] ?? .distantPast) > 2
    }

    /// A message of yours waits here for the AI to be ready for it.
    func isHolding(_ paneID: UUID) -> Bool { heldMessages[paneID]?.isEmpty == false || unsent[paneID] != nil || asksSomething(paneID) }

    private func hold(_ text: String, toPane paneID: UUID, focus: Bool) {
        heldMessages[paneID, default: []].append((text, focus))
        if heldMessages[paneID]?.count == 1 { sendHeld(paneID) } // else one at work already
    }

    private func sendHeld(_ paneID: UUID) {
        Task { @MainActor [weak self] in
            while let self, self.sessions.existing(paneID) != nil, let next = self.heldMessages[paneID]?.first {
                // The AI quit: its shell would take the words as a command.
                guard self.agents[paneID] != nil else {
                    let words = self.heldMessages[paneID]?.map(\.text) ?? []
                    self.heldMessages[paneID] = nil
                    return words.reversed().forEach { self.giveBack($0, to: paneID) }
                }
                if self.readyForMessage(paneID) {
                    self.heldMessages[paneID]?.removeFirst()
                    self.send(next.text, toPane: paneID, pressReturn: true, focus: next.focus, held: true)
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            self?.heldMessages[paneID] = nil
        }
    }

    /// Something is open in a pane where its AI's message field should be: options to pick, or anything that has
    /// been there a moment. Read off its screen, so it's true at once.
    func asksSomething(_ paneID: UUID) -> Bool {
        guard agents[paneID] != nil, let session = screen(of: paneID), let open = session.openDialog(waiting: true) else { return false }
        return open.ask != nil || session.openDialog(waiting: false) != nil
    }

    /// `orGone`: the AI quit instead (to update itself, say).
    private func whenAnswered(_ paneID: UUID, orGone: ((AppModel) -> Void)? = nil, _ then: @escaping (AppModel) -> Void) {
        Task { @MainActor [weak self] in
            while let self, self.sessions.existing(paneID) != nil, self.agents[paneID] != nil {
                if !self.asksSomething(paneID) {
                    // Another one can follow right behind it.
                    try? await Task.sleep(for: .milliseconds(300))
                    if !self.asksSomething(paneID) { return then(self) }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            if let self { orGone?(self) }
        }
    }

    /// Sends a message with files to Claude. Each image goes in as its own pasted path,
    /// which Claude Code turns into an attached image (as when you drop one); other
    /// files (PDFs, text…) are listed by path for Claude to read. Then the text, then Return.
    func send(_ text: String, attaching files: [URL], toPane paneID: UUID, focus: Bool = true) {
        if let chat = cloud(paneID) { return sendToCloud(text, files, in: chat, paneID) }
        guard !asksSomething(paneID) else {
            return whenAnswered(paneID, orGone: { $0.giveBack(text, files, to: paneID) }) { $0.send(text, attaching: files, toPane: paneID, focus: focus) }
        }
        // What the linked chats answered since goes with it: this AI hasn't seen that.
        let isCommand = text.first.map { "/!#".contains($0) } == true
        let text = isCommand ? text : ChatLink.adding(LinkDesk.shared.takeNews(for: paneID), to: text)
        note(given: text, files, to: paneID)
        let images = files.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
        let others = files.filter { !images.contains($0) }
        var message = text
        if !others.isEmpty {
            message += (message.isEmpty ? "" : "\n\n") + "Attached files:\n" + others.map { "- " + $0.path }.joined(separator: "\n")
        }
        let before = givingImages[paneID]
        guard !images.isEmpty || before != nil else { send(message, toPane: paneID, pressReturn: true, focus: focus); return }
        // Claude reads each pasted path's file before it shows "[Image #N]". Return before
        // that sent the text alone, and the image turned up with your next message: so each
        // image waits for its marker (up to a few seconds) before the next, then the text.
        let number = (before?.number ?? 0) + 1
        givingImages[paneID] = (number, Task { @MainActor [weak self] in
            await before?.task.value
            if !images.isEmpty { self?.imagesGiven.insert(paneID) }
            defer { if self?.givingImages[paneID]?.number == number { self?.givingImages[paneID] = nil } }
            for image in images {
                guard let self, let session = self.sessions.existing(paneID) else { return }
                let before = session.pastedImageCount()
                self.send(ShannonTerminalView.shellEscaped(image.path) + " ", toPane: paneID, pressReturn: false, focus: focus)
                // No box to read: a fixed second instead.
                var waited = 0
                for _ in 0..<(before == nil ? 10 : 40) {
                    try? await Task.sleep(for: .milliseconds(100))
                    waited += 100
                    if let before, let now = session.pastedImageCount(), now > before { break }
                }
                DebugLog.write("image \(image.lastPathComponent): box had \(before.map(String.init) ?? "nil"), now \(session.pastedImageCount().map(String.init) ?? "nil") after \(waited) ms")
            }
            try? await Task.sleep(for: .milliseconds(100))
            self?.send(message, toPane: paneID, pressReturn: true, focus: focus)
            // Until its Return is in.
            try? await Task.sleep(for: .seconds(Self.pasteTime(message) + 0.1))
        })
    }

    /// Gives a command to a pane's shell, started in the pane's folder if it isn't yet.
    func enter(_ command: String, in paneID: UUID) {
        sessions.session(for: paneID, cwd: layout.location(ofPane: paneID)?.tab.pane(paneID)?.cwd)
            .view.send(txt: TypedText.command(command) + "\r") // the shell buffers it until its prompt is up
    }

    /// Esc, as Claude Code's "esc to interrupt".
    ///
    /// Stopped before it answered, Claude puts your message back in its own field, in the terminal: with your next
    /// one, both went as one. So it comes back to the field you wrote it in, files too, and Claude's is emptied.
    func interrupt(pane paneID: UUID) {
        if let chat = cloud(paneID) { return CloudChats.shared.stop(chat) }
        // A second Esc right behind it would empty Claude's field before that.
        guard let session = sessions.existing(paneID), Date().timeIntervalSince(stoppedAt[paneID] ?? .distantPast) > 0.6 else { return }
        stoppedAt[paneID] = Date()
        let given = given[paneID] ?? []
        session.view.send(txt: "\u{1b}")
        guard !given.isEmpty else { return }
        takingBack[paneID]?.cancel()
        takingBack[paneID] = Task { @MainActor [weak self] in
            for _ in 0..<15 {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, let session = self.sessions.existing(paneID), self.agents[paneID] != nil else { return }
                let back = given.filter { $0.text.isEmpty ? (session.pastedImageCount() ?? 0) > 0 : session.holds($0.text) }
                guard !back.isEmpty else { continue }
                self.confirming.removeValue(forKey: paneID)?.cancel()
                session.view.send(txt: "\u{3}")
                self.given[paneID] = nil
                self.takenBack.insert(paneID)
                self.giveBack(back.map { ChatLink.read($0.text).text }.filter { !$0.isEmpty }.joined(separator: "\n\n"), back.flatMap(\.files), to: paneID)
                DebugLog.write("agent \(paneID.uuidString.prefix(4)) gave a message back")
                return
            }
        }
    }

    /// What you sent goes to an AI, with the files as you attached them: to give it back if you stop it.
    private func note(given text: String, _ files: [URL], to paneID: UUID) {
        guard text.first.map({ !"/!#".contains($0) }) ?? !files.isEmpty else { return }
        // With files it comes by here twice: whole, then as it's typed.
        if let last = given[paneID]?.last, text == last.text || (!last.files.isEmpty && text.hasPrefix(last.text)) { return }
        given[paneID, default: []].append((text, files))
    }

    // MARK: - Running Claude's commands (AppModel+Commands.swift)

    /// Runs of commands Claude gave you, by `runKey`, for their buttons in the Reader.
    var commandRuns: [String: CommandRun] = [:]
    /// The terminal each Claude pane's commands run in, and the ones Shannon opened for it.
    @ObservationIgnored var runnerPanes: [UUID: UUID] = [:]
    @ObservationIgnored var openedRunnerPanes: Set<UUID> = []

    /// How big the sidebar and the web tabs are drawn, each on its own ("sidebar", "tabs"): ⌘+ and ⌘− with the
    /// pointer over one size that one, as the page and Chat zoom with it over them. Kept across launches.
    var interfaceScales: [String: CGFloat] = AppModel.savedScales() {
        didSet {
            for region in Self.zoomRegions {
                let scale = interfaceScales[region] ?? 1
                UserDefaults.standard.set(scale == 1 ? nil : scale, forKey: "interfaceScale.\(region)")
            }
        }
    }
    static let zoomRegions = ["sidebar", "tabs"]
    func interfaceScale(_ region: String) -> CGFloat { interfaceScales[region] ?? 1 }

    /// Each region's size; one size for both, from before they were apart, goes to each.
    private static func savedScales() -> [String: CGFloat] {
        let defaults = UserDefaults.standard
        if let both = defaults.object(forKey: "interfaceScale") as? CGFloat {
            defaults.removeObject(forKey: "interfaceScale")
            for region in zoomRegions where both != 1 { defaults.set(both, forKey: "interfaceScale.\(region)") }
        }
        var scales: [String: CGFloat] = [:]
        for region in zoomRegions { scales[region] = defaults.object(forKey: "interfaceScale.\(region)") as? CGFloat }
        return scales
    }

    /// Where the pointer is among the sidebar and the tab strips (each says when it comes and goes).
    @ObservationIgnored var pointerOver: Set<String> = []
    /// The one the pointer went into last: a leave can be missed while a region resizes under it.
    @ObservationIgnored var pointerRegion: String?
    var pointerOnChrome: Bool { !pointerOver.isEmpty }

    /// The region under the pointer one step bigger or smaller (nil: back to as designed), from 80% to 160%.
    func zoomInterface(by step: CGFloat?, regions: Set<String>? = nil) {
        for region in regions ?? Set([pointerRegion].compactMap { $0 }.filter(pointerOver.contains)) {
            guard let step else { interfaceScales[region] = nil; continue }
            interfaceScales[region] = min(1.6, max(0.8, ((interfaceScale(region) + step) * 10).rounded() / 10))
        }
    }

    /// Projects whose Scheduled (routine runs) is open in the sidebar, by id ("" for no project). Folded by default.
    var scheduledOpen = Set(UserDefaults.standard.stringArray(forKey: "scheduledOpen") ?? []) {
        didSet { UserDefaults.standard.set(Array(scheduledOpen), forKey: "scheduledOpen") }
    }
    /// Routines whose earlier runs are unfolded under the latest one, there. Folded each time Shannon opens.
    var earlierRunsOpen = Set<UUID>()

    // MARK: - Reader

    /// Panes set to show their Claude conversation in the Reader instead of the terminal.
    private(set) var readerPanes: Set<UUID> = []

    /// The Reader is up: the pane asked for it and Claude runs there.
    func isReading(_ paneID: UUID) -> Bool { agents[paneID] != nil && (readerPanes.contains(paneID) || cloud(paneID) != nil) }

    /// Panes Chat switched to the terminal for one of Claude's dialogs (AppModel+Dialogs.swift).
    @ObservationIgnored var dialogPanes: Set<UUID> = []
    /// Focus view you just toggled, until Claude's transcript says so (AppModel+Dialogs.swift).
    var focusRequests: [UUID: Bool] = [:]

    /// The changes page of each window, by project (AppModel+Review.swift).
    var reviews: [UUID: [String: Reviewing]] = [:]
    /// By pane, the folder the right panel shows of its project, and the one the chat started in.
    @ObservationIgnored var panelShows: [UUID: (from: String, folder: String)] = [:]

    /// Editors of panes that show a file (AppModel+Files.swift).
    @ObservationIgnored var fileEditors: [UUID: FileEditorView] = [:]

    /// What you typed in a pane's Chat field and the files you attached, not sent yet.
    /// Kept here: the view goes away when you switch to another tab.
    @ObservationIgnored var readerDrafts: [UUID: ReaderDraft] = [:] { didSet { saveDraftsSoon() } }
    /// Those of closed chats, and what was last written to disk (AppModel+Past.swift).
    var draftStore = DraftStore()
    @ObservationIgnored var savedDrafts: DraftStore?
    @ObservationIgnored var draftSave: Task<Void, Never>?
    /// What you're writing in a question's own card, by its chat or, asked in the browser, by the question.
    var typedAnswers: [UUID: TypedAnswer] = [:] { didSet { saveDraftsSoon() } }
    /// Chats that got such words back in their message field, while another question may be open there.
    @ObservationIgnored var lateAnswers: Set<UUID> = []
    /// Goes up when an answer came too late and is back among the drafts.
    var draftsGivenBack = 0
    /// When you last answered each Claude's question: a double click is one answer.
    @ObservationIgnored var lastPick: [UUID: Date] = [:]
    /// Where you'd scrolled up to in each pane's Chat, to find it there when you come back.
    @ObservationIgnored var readerPlaces: [UUID: ReaderPlace] = [:]

    /// Files handed to a pane's Reader from outside it (the debug channel), picked up by its view.
    var readerAttachRequest: (pane: UUID, files: [URL], id: UUID)?
    func conversationFeed(_ path: String) -> ConversationFeed {
        let live = Set(agents.values.compactMap(\.transcriptPath))
        feeds = feeds.filter { live.contains($0.key) || $0.key == path }
        if let feed = feeds[path] { return feed }
        let feed = ConversationFeed(path: path)
        feeds[path] = feed
        return feed
    }

    /// Debug only (`readerTranscript`): Chat reads this transcript instead of its Claude's.
    var debugTranscript: String?
    /// Debug only (`readerScroll`): where Chat should jump ("top", "bottom", "latest" or a y).
    var debugScroll: (to: String, id: UUID)?

    func toggleReader(_ paneID: UUID) {
        if readerPanes.remove(paneID) == nil { readerPanes.insert(paneID); dialogPanes.remove(paneID) }
    }

    // MARK: - Lookup

    func window(_ id: UUID) -> WindowLayout? { layout.window(id) }

    func windowID(containingTab tabID: UUID) -> UUID? { layout.windowID(containingTab: tabID) }

    /// The folder of the tab's focused pane, live from its shell when it has one.
    func currentDirectory(of tab: TerminalTab) -> String? {
        sessions.currentDirectory(of: tab.focusedPaneID) ?? tab.pane(tab.focusedPaneID)?.cwd
    }

    /// The Claude session a tab shows: the most urgent of its panes' (needs you, then
    /// working, then idle), the focused pane's on a tie.
    func agent(inTab tab: TerminalTab) -> AgentSnapshot? {
        func rank(_ a: AgentSnapshot) -> Int {
            switch a.status { case .waiting: 2; case .busy: 1; case .idle: 0 }
        }
        let focused = tab.focusedPaneID
        return tab.paneIDs.compactMap { id in agents[id].map { (id, $0) } }
            .max { (rank($0.1), $0.0 == focused ? 1 : 0) < (rank($1.1), $1.0 == focused ? 1 : 0) }?.1
    }

    // MARK: - Mutation plumbing

    @discardableResult
    func mutate<T>(_ change: (inout AppLayout) -> T) -> T {
        let result = change(&layout)
        scheduleSave()
        return result
    }

    func update(_ windowID: UUID, _ change: (inout WindowLayout) -> Void) {
        let left = window(windowID)?.activeTab
        mutate { $0.update(windowID, change) }
        // Off an earlier run of a routine, which stayed while you read it: it goes above the latest one.
        if let left, let routine = left.routineID, window(windowID)?.activeTabID != left.id { Task { foldRuns(of: routine) } }
    }

    func updateTab(_ tabID: UUID, _ change: (inout TerminalTab) -> Void) {
        guard let wid = windowID(containingTab: tabID) else { return }
        update(wid) { $0.updateTab(tabID, change) }
    }

    func updatePane(_ paneID: UUID, _ change: (inout TerminalPane) -> Void) {
        guard let (wid, tab) = layout.location(ofPane: paneID) else { return }
        update(wid) { $0.updateTab(tab.id) { $0.updatePane(paneID, change) } }
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        do { try store.save(layout) } catch { NSLog("Shannon: save failed: \(error)") }
        saveDrafts()
    }

    // MARK: - Windows

    /// Makes sure there is at least one window with one tab; opens all windows.
    /// With none left open at quit, the last one closed comes back.
    func restoreOrCreate() {
        if layout.windows.isEmpty, layout.closedWindows.isEmpty == false {
            mutate { $0.reopenClosedWindow() }
            layout.windows.forEach { bringBackUnread(in: $0.id) }
        }
        if layout.windows.isEmpty { _ = newWindow(open: false) }
        // Back to front, as you left them: the one you were in opens last, in front with the keyboard.
        let order = Self.savedWindowOrder
        let ids = layout.windows.map(\.id).sorted { (order.firstIndex(of: $0) ?? .max) > (order.firstIndex(of: $1) ?? .max) }
        restoringWindows = true
        bringBackClouds()
        // Their tabs first, the front one's before the others': two windows never share any.
        for id in ids.reversed() { _ = atlast(id) }
        AtlastHost.windowsAreBack()
        for id in ids {
            // Nothing in it any more (it only had private tabs).
            if window(id)?.isEmpty == true, !atlast(id).hasTabs, layout.windows.count > 1 { mutate { $0.removeWindow(id) }; closeAtlast(id); continue }
            windows?.openWindow(for: id)
        }
        if let front = ids.last {
            // Whatever else comes up while Shannon opens (a page, a session starting) leaves it in front.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.restoringWindows = false
                if self?.layout.windows.contains(where: { $0.id == front }) == true { self?.windows?.focusWindow(for: front) }
            }
        } else {
            restoringWindows = false
        }
        updateBadge() // what was unread still is
        if resumeOnLaunch { resumeAtLaunch() }
    }

    private static let windowOrderKey = "windowOrder"
    /// The windows front to back, as you last used them.
    static var savedWindowOrder: [UUID] {
        (UserDefaults.standard.stringArray(forKey: windowOrderKey) ?? []).compactMap(UUID.init)
    }

    /// As they're stacked when you quit, front first.
    func saveWindowOrder(_ ids: [UUID]) {
        restoringWindows = true // what closes from here on doesn't change it
        guard !ids.isEmpty else { return }
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: Self.windowOrderKey)
    }

    /// A window came to the front with the keyboard: it's the one to come back in front.
    func windowBecameKey(_ windowID: UUID) {
        guard !restoringWindows else { return }
        var order = Self.savedWindowOrder.filter { id in id != windowID && layout.windows.contains { $0.id == id } }
        order.insert(windowID, at: 0)
        UserDefaults.standard.set(order.map(\.uuidString), forKey: Self.windowOrderKey)
    }

    @discardableResult
    func newWindow(cwd: String? = nil, open: Bool = true) -> UUID {
        var w = WindowLayout()
        w.addTab(TerminalTab(cwd: cwd ?? TerminalSession.homeDirectory))
        mutate { $0.windows.append(w) }
        if open { windows?.openWindow(for: w.id) }
        return w.id
    }

    /// A window with no session until you start one: for a page, a profile, or a chat that's about to be made in it.
    @discardableResult
    func emptyWindow(_ view: WindowStage.View? = nil) -> UUID {
        var made = WindowLayout()
        made.view = view?.rawValue
        mutate { $0.windows.append(made) }
        windows?.openWindow(for: made.id)
        return made.id
    }

    /// The user closed a window: kill its sessions and keep it for Reopen Closed Window.
    func windowClosedByUser(_ windowID: UUID) {
        guard let w = window(windowID) else { return }
        w.tabs.flatMap(\.paneIDs).forEach(sessions.terminate)
        mutate { $0.closeWindow(windowID) }
        // What's unread in it waits for it to be opened again.
        attentionPanes.subtract(w.tabs.flatMap(\.paneIDs))
        updateBadge()
    }

    var canReopenClosedWindow: Bool { !layout.closedWindows.isEmpty }

    func reopenClosedWindow() {
        guard let id = mutate({ $0.reopenClosedWindow() }) else { return }
        bringBackClouds()
        bringBackUnread(in: id)
        windows?.openWindow(for: id)
    }

    func setFrame(_ frame: WindowFrame, for windowID: UUID) {
        guard window(windowID)?.frame != frame else { return }
        update(windowID) { $0.frame = frame }
    }

    func closeIfEmptied(_ emptied: UUID?) {
        guard let emptied else { return }
        mutate { $0.removeWindow(emptied) }
        windows?.closeWindow(for: emptied)
    }

    // MARK: - Tabs

    func newTab(in windowID: UUID, nextToActive: Bool = true) {
        let cwd = window(windowID)?.activeTab.flatMap(currentDirectory(of:))
        update(windowID) { $0.addTab(TerminalTab(cwd: cwd ?? TerminalSession.homeDirectory), nextToActive: nextToActive) }
        showNewChat(in: windowID)
    }

    func select(_ tabID: UUID) {
        guard let wid = windowID(containingTab: tabID) else { return }
        update(wid) { $0.select(tabID) }
        // A session you pick is what you see: out of Library, Scheduled and the like. Its page comes with it.
        leavePlace(in: wid)
        resumeNow(tabID)
        followLink(ofChat: tabID)
        showWaitingPage(ofChat: tabID)
        // Behind a page it isn't read yet: the line above the message field says it's done.
        if stage(wid).chatOnScreen { clearIndicators(tabID) }
    }

    /// Clicking a session: shows it, beside the page if both show, in its place if only the page does.
    func open(_ tabID: UUID) {
        select(tabID)
        if let wid = windowID(containingTab: tabID) { showChat(in: wid) }
    }

    /// Clicking a pane's segment in the strip: show its tab and go to the pane.
    func select(pane paneID: UUID) {
        guard let tab = layout.location(ofPane: paneID)?.tab else { return }
        focusPane(paneID)
        select(tab.id)
    }

    func closeTab(_ tabID: UUID) {
        guard let wid = windowID(containingTab: tabID), let tab = window(wid)?.tab(tabID) else { return }
        tab.paneIDs.forEach(forgetPane)
        clearIndicators(tabID, allPanes: true, closing: true)
        update(wid) { $0.removeTab(tabID) }
        // The window stays, with its web tabs and its profile: closing a window is the window's own button.
    }

    /// Kills a pane's shell and drops what was known about it.
    private func forgetPane(_ paneID: UUID) {
        keepDraft(ofClosing: paneID)
        sessions.terminate(paneID)
        fileEditors[paneID]?.stop()
        let waited = attentionPanes.contains(paneID)
        carry(paneID, to: nil)
        if waited { updateBadge() }
    }

    /// What's kept by pane goes with it: to its new id, or away.
    private func carry(_ pane: UUID, to new: UUID?) {
        func move<T>(_ kept: ReferenceWritableKeyPath<AppModel, [UUID: T]>) {
            guard let value = self[keyPath: kept][pane] else { return }
            self[keyPath: kept][pane] = nil
            if let new { self[keyPath: kept][new] = value }
        }
        func move(_ kept: ReferenceWritableKeyPath<AppModel, Set<UUID>>) {
            guard self[keyPath: kept].contains(pane) else { return }
            self[keyPath: kept].remove(pane)
            if let new { self[keyPath: kept].insert(new) }
        }
        if let new { LinkDesk.shared.move(pane, to: new) }
        if let typed = typedAnswers.removeValue(forKey: pane), !typed.text.isEmpty { giveBack(typed.text, to: pane) }
        move(\.agents); move(\.liveTmux); move(\.tmuxAlive); move(\.keptConversation); move(\.resumeLaunched)
        move(\.running); move(\.paneTitles); move(\.attentionPanes); move(\.pagesWaiting)
        move(\.readerPanes); move(\.dialogPanes); move(\.focusRequests); move(\.readerDrafts); move(\.readerPlaces); move(\.fileEditors)
        move(\.claudeAsking); move(\.startupUntil); move(\.askedAtStart); move(\.prompted); move(\.busySince); move(\.lastPick); move(\.putOff)
        move(\.heldMessages); move(\.handedOver); move(\.unsent); move(\.runnerPanes); move(\.openedRunnerPanes); move(\.panelShows)
        move(\.pickedModel); move(\.pickedEffort); move(\.queuedPick)
        move(\.pickedPermission); move(\.queuedPermission); move(\.permissionTrouble)
        if let new, heldMessages[new] != nil { sendHeld(new) }
    }

    /// User-initiated close: asks first when a command (vim, ssh…) is running.
    func requestCloseTab(_ tabID: UUID) {
        guard let wid = windowID(containingTab: tabID), let tab = window(wid)?.tab(tabID) else { return }
        requestClose([tab], in: wid, title: "Close “\(tab.displayTitle)”?")
    }

    func requestClose(_ tabs: [TerminalTab], in windowID: UUID, title: String) {
        Task {
            guard await confirmUnsaved(in: tabs, window: nsWindow(windowID)),
                  await confirmClosing(tabs.flatMap(\.paneIDs), title: title, window: nsWindow(windowID)) else { return }
            tabs.forEach { closeTab($0.id) }
        }
    }

    func closeOtherTabs(keeping tabID: UUID) {
        guard let wid = windowID(containingTab: tabID), let w = window(wid) else { return }
        let others = w.tabs.filter { $0.id != tabID }
        requestClose(others, in: wid, title: others.count == 1 ? "Close the other session?" : "Close the other \(others.count) sessions?")
    }

    func rename(tab tabID: UUID, to title: String?) {
        guard let wid = windowID(containingTab: tabID) else { return }
        update(wid) { $0.rename(tab: tabID, to: title) }
    }

    /// Called by sessions when the shell reports a title or cwd. The tab's name
    /// follows its focused pane.
    func sessionUpdated(paneID: UUID, autoTitle: String?, cwd: String?, inCloud: Bool = false) {
        guard inCloud == (cloud(paneID) != nil) else { return }
        // A file pane's shell is hidden: its title and folder are the file's.
        guard let (wid, t) = layout.location(ofPane: paneID), let pane = t.pane(paneID), pane.filePath == nil else { return }
        // Its AI stopped, or isn't back yet: still that conversation, by its name.
        let autoTitle = agents[paneID] == nil ? pane.agentSession?.title ?? autoTitle : autoTitle
        if let autoTitle, paneTitles[paneID] != autoTitle { paneTitles[paneID] = autoTitle }
        let newTitle = paneID == t.focusedPaneID ? autoTitle ?? t.autoTitle : t.autoTitle
        let newCwd = cwd ?? pane.cwd
        guard newTitle != t.autoTitle || newCwd != pane.cwd else { return }
        update(wid) { $0.updateTab(t.id) { $0.autoTitle = newTitle; $0.updatePane(paneID) { $0.cwd = newCwd } } }
    }

    // MARK: - Panes

    /// Splits the window's focused pane (right, or down).
    func splitPane(inWindow windowID: UUID, axis: SplitAxis) {
        guard let tab = window(windowID)?.activeTab else { return }
        splitPane(tab.focusedPaneID, toward: axis == .horizontal ? .right : .down)
    }

    /// Splits a pane toward a side; the new shell starts in that pane's folder and takes focus.
    @discardableResult
    func splitPane(_ paneID: UUID, toward direction: PaneDirection) -> UUID? {
        guard let (wid, tab) = layout.location(ofPane: paneID) else { return nil }
        let cwd = sessions.currentDirectory(of: paneID) ?? tab.pane(paneID)?.cwd
        let new = TerminalPane(cwd: cwd ?? TerminalSession.homeDirectory)
        let (axis, before) = direction.split
        update(wid) {
            $0.select(tab.id)
            $0.updateTab(tab.id) {
                $0.splitPane(paneID, axis: axis, newPane: new, before: before)
                if direction == .down, let path = $0.paneTree.pathToSplit(holding: new.id) {
                    $0.setPaneRatio(1 - bottomPaneHeight, at: path)
                }
            }
        }
        return new.id
    }

    /// Closes a pane without asking (its shell exited, or the user confirmed).
    /// The tab's last pane closes the tab.
    func closePane(_ paneID: UUID) {
        guard let (wid, tab) = layout.location(ofPane: paneID) else { return }
        guard tab.isSplit else { closeTab(tab.id); return }
        forgetPane(paneID)
        var result = PaneClosing.notFound
        update(wid) { $0.updateTab(tab.id) { result = $0.closePane(paneID) } }
        if case .promoted(let heir) = result { // it took over its tab's id
            sessions.rekey(heir, to: tab.id)
            carry(heir, to: tab.id)
        }
        refreshTabTitle(tab.id)
    }

    /// User-initiated: asks first when a command is running in it.
    func requestClosePane(_ paneID: UUID) {
        // A file pane's shell is hidden: only its unsaved edits matter.
        guard let (wid, tab) = layout.location(ofPane: paneID) else { return }
        let file = tab.pane(paneID)?.filePath != nil
        Task {
            guard await confirmUnsaved(in: [paneID], window: nsWindow(wid)),
                  file ? true : await confirmClosing([paneID], title: "Close “\(title(ofPane: paneID, in: tab))”?", window: nsWindow(wid)) else { return }
            closePane(paneID)
        }
    }

    /// Called when a pane's terminal takes keyboard focus (click or keyboard).
    func focusPane(_ paneID: UUID) {
        guard let (wid, tab) = layout.location(ofPane: paneID), tab.isSplit, tab.focusedPaneID != paneID else { return }
        update(wid) { $0.updateTab(tab.id) { $0.focusPane(paneID) } }
        refreshTabTitle(tab.id)
        clearAttention(pane: paneID, reason: "pane focused")
    }

    func focusPane(inWindow windowID: UUID, toward direction: PaneDirection) {
        guard let tab = window(windowID)?.activeTab,
              let next = tab.pane(from: tab.focusedPaneID, toward: direction) else { NSSound.beep(); return }
        focusPane(next)
    }

    func focusPane(inWindow windowID: UUID, by offset: Int) {
        guard let tab = window(windowID)?.activeTab, let next = tab.pane(after: tab.focusedPaneID, by: offset) else { return }
        focusPane(next)
    }

    func setPaneRatio(_ ratio: Double, at path: [Int], inTab tabID: UUID) {
        updateTab(tabID) { $0.setPaneRatio(ratio, at: path) }
    }

    /// The tab's automatic name comes from its focused pane's shell.
    func refreshTabTitle(_ tabID: UUID) {
        if let wid = windowID(containingTab: tabID), let tab = window(wid)?.tab(tabID) { nameFromShell(tab.focusedPaneID) }
    }

    func moveTabToNewWindow(_ tabID: UUID) {
        guard let wid = windowID(containingTab: tabID) else { return }
        if let w = window(wid), w.tabs.count == 1 + w.helpers(of: tabID).count { return }
        let frame = cascadedFrame(from: wid) // read before mutate: no access to layout while it is inout
        openDetached { $0.detachTab(tabID, frame: frame) }
    }

    /// Opens the window that what `detach` takes out of another goes in; the other closes if that leaves it empty.
    private func openDetached(_ detach: (inout AppLayout) -> (newWindow: UUID, emptied: UUID?)?) {
        guard let result = mutate(detach) else { return }
        windows?.openWindow(for: result.newWindow)
        closeIfEmptied(result.emptied)
    }

    // MARK: - Groups

    func createGroup(with tabID: UUID) {
        guard let wid = windowID(containingTab: tabID) else { return }
        var group: TabGroup?
        update(wid) { group = $0.createGroup(with: tabID) }
        editingGroupID = group?.id // open the editor so it can be named right away
    }

    func addTab(_ tabID: UUID, toGroup groupID: UUID) {
        guard let wid = layout.windowID(containingGroup: groupID) else { return }
        closeIfEmptied(mutate { $0.moveTab(tabID, toWindow: wid, at: .intoGroup(groupID)) })
    }

    func removeFromGroup(_ tabID: UUID) {
        guard let wid = windowID(containingTab: tabID) else { return }
        update(wid) { $0.removeFromGroup(tab: tabID) }
    }

    func updateGroup(_ groupID: UUID, _ change: (inout TabGroup) -> Void) {
        guard let wid = layout.windowID(containingGroup: groupID) else { return }
        update(wid) { $0.updateGroup(groupID, change) }
    }

    func toggleCollapsed(_ groupID: UUID) {
        guard let wid = layout.windowID(containingGroup: groupID) else { return }
        update(wid) { $0.toggleCollapsed(groupID) }
    }

    func ungroup(_ groupID: UUID) {
        guard let wid = layout.windowID(containingGroup: groupID) else { return }
        update(wid) { $0.ungroup(groupID) }
    }

    func closeGroup(_ groupID: UUID) {
        guard let wid = layout.windowID(containingGroup: groupID), let w = window(wid) else { return }
        let members = w.tabs(in: groupID)
        requestClose(members, in: wid, title: members.count == 1 ? "Close this session?" : "Close these \(members.count) sessions?")
    }

    func moveGroupToNewWindow(_ groupID: UUID) {
        guard let wid = layout.windowID(containingGroup: groupID), let w = window(wid) else { return }
        if w.tabs.allSatisfy({ $0.groupID == groupID }) { return } // already alone
        let frame = cascadedFrame(from: wid)
        openDetached { $0.detachGroup(groupID, frame: frame) }
    }

    // MARK: - Drag and drop

    @ObservationIgnored private var dragWatcher: Timer?
    @ObservationIgnored private var projectDragWatcher: Timer?

    /// Called from onDrag. Released with no accepted drop means cancelled, or, when
    /// the pointer is outside every window of ours, a tear-off.
    func beginDrag(_ payload: DragPayload) {
        currentDrag = payload
        dragWatcher?.invalidate()
        dragWatcher = whenReleased { [weak self] in self?.dragEnded(at: NSEvent.mouseLocation) }
    }

    func beginProjectDrag(_ id: UUID) {
        projectDrag = id
        projectDragWatcher?.invalidate()
        // Released outside a project: nothing moves.
        projectDragWatcher = whenReleased { [weak self] in self?.projectDrag = nil; self?.projectDropHint = nil }
    }

    /// SwiftUI has no drag-ended callback, so we watch the mouse button.
    private func whenReleased(_ then: @escaping @MainActor () -> Void) -> Timer {
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            // Give the drop (which clears the drag) a moment to run first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { then() }
        }
    }

    func dropProject(on target: UUID, after: Bool) {
        guard let id = projectDrag else { return }
        projectDrag = nil
        projectDropHint = nil
        moveProject(id, nextTo: target, after: after)
    }

    private func dragEnded(at point: NSPoint) {
        dropHint = nil
        guard let payload = currentDrag else { return } // a drop target handled it
        currentDrag = nil
        let overOurWindow = NSApp.windows.contains { $0.isVisible && $0.frame.contains(point) }
        guard !overOurWindow else { return }
        tearOff(payload, at: point)
    }

    /// Chrome-style: the dragged tab/group becomes a new window under the pointer.
    /// Dragging a window's only content just moves that window.
    func tearOff(_ payload: DragPayload, at point: NSPoint) {
        let sourceID = switch payload {
        case .tab(let id): windowID(containingTab: id)
        case .group(let id): layout.windowID(containingGroup: id)
        }
        guard let sourceID, let source = window(sourceID) else { return }
        let size = source.frame.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 820, height: 520)
        let frame = WindowFrame(x: point.x - 80, y: point.y - size.height + 30, width: size.width, height: size.height)

        let movesEverything = switch payload {
        case .tab(let id): source.tabs.count == 1 + source.helpers(of: id).count
        case .group(let g): source.tabs.allSatisfy { $0.groupID == g }
        }
        if movesEverything {
            update(sourceID) { $0.frame = frame }
            windows?.moveWindow(for: sourceID, to: frame)
            return
        }
        openDetached {
            switch payload {
            case .tab(let id): $0.detachTab(id, frame: frame)
            case .group(let id): $0.detachGroup(id, frame: frame)
            }
        }
    }

    func performDrop(_ payload: DragPayload, into windowID: UUID, at target: DropTarget) {
        dropHint = nil
        currentDrag = nil
        closeIfEmptied(mutate {
            switch payload {
            case .tab(let id): $0.moveTab(id, toWindow: windowID, at: target)
            case .group(let id): $0.moveGroup(id, toWindow: windowID, at: target)
            }
        })
        windows?.focusWindow(for: windowID)
    }

    // MARK: - Indicators

    func agentUpdated(paneID: UUID, agent: AgentSnapshot?, ref: AgentSessionRef?,
                      agentStillRunning: Bool = false, tmux: TmuxSessionRef? = nil, inCloud: Bool = false) {
        // The terminal under a cloud chat isn't it.
        guard inCloud == (cloud(paneID) != nil) else { return }
        let previous = agents[paneID]
        if previous != agent {
            if previous?.status != agent?.status {
                DebugLog.write("agent \(paneID.uuidString.prefix(4)) \(previous?.status.rawValue ?? "nil") -> \(agent?.status.rawValue ?? "nil") visible=\(isVisibleToUser(pane: paneID)) active=\(NSApp.isActive)")
            }
            agents[paneID] = agent
            // Sent after all, from the terminal.
            if let prompt = agent?.lastPrompt, prompt != previous?.lastPrompt {
                for text in unsent[paneID] ?? [] where AIScreen.isSame(prompt, text) { settle(unsent: text, in: paneID) }
            }
            // Written by you, there: its thread's AIs may write to each other again.
            if let prompt = agent?.lastPrompt, prompt != previous?.lastPrompt, previous != nil, ChatLink.read(prompt).sender == nil { wroteInThread(of: paneID) }
            if agent?.usage?.signedOut == true, previous?.usage?.signedOut != true { ClaudeAccount.shared.chatSignedOut() }
            if let want = focusRequests[paneID], agent?.usage?.focusView == want { focusRequests[paneID] = nil }
            // A session answered long ago with a shell left running reads as working until its
            // transcript is scanned; that flip to idle isn't a new answer.
            let firstRead = agent?.backgroundWork == true && previous?.usage == nil
            if previous == nil, let agent {
                prompted[paneID] = nil
                resumeLaunched.remove(paneID)
                startupUntil[paneID] = Date().addingTimeInterval(agent.resumed ? Self.startupGrace : Self.newSessionGrace)
                DebugLog.write("agent \(paneID.uuidString.prefix(4)) appeared, resumed=\(agent.resumed)")
            }
            if agent?.status == .busy, previous?.status != .busy {
                busySince[paneID] = Date()
                // On to the next thing: what it finished before isn't news any more. Unless it's only loading a
                // conversation again, which you hadn't read when Shannon was quit.
                if attentionPanes.contains(paneID), !isComingBack(paneID) { clearAttention(pane: paneID, reason: "working again") }
            }
            if let agent, previous?.status != agent.status, !firstRead { agentStatusChanged(paneID, from: previous?.status, to: agent) }
            if agent?.status == .idle, previous?.status == .busy { given[paneID] = nil } // done with it
            if agent?.status == .idle, previous?.status != .idle { applyQueuedPick(paneID); applyQueuedPermission(paneID) }
            if previous == nil, agent != nil { claudeStarted(paneID) }
        }
        guard !inCloud else { return }
        let previousTmux = liveTmux[paneID]
        if previousTmux != tmux { liveTmux[paneID] = tmux }
        guard let pane = layout.location(ofPane: paneID)?.tab.pane(paneID) else { return }
        var agentSession = pane.agentSession
        var tmuxSession = pane.tmuxSession
        if let tmux {
            tmuxSession = tmux
        } else if previousTmux != nil {
            // Detached, or tmux exited, while we watched. A Claude inside lives on in
            // the tmux server (or is gone with it): either way not this tab's to resume.
            tmuxSession = nil
            agentSession = nil
        }
        if let ref, ref.ai != nil, ref.sessionID != pane.agentSession?.sessionID,
           layout.windows.contains(where: { $0.tabs.contains { $0.panes.contains { $0.id != paneID && $0.agentSession?.sessionID == ref.sessionID } } }) {
            // Another tab's conversation (ChatGPT, Grok, Gemini find theirs by looking): never saved over this
            // tab's own, or reopening would bring back the other one here and lose this one.
        } else if let ref {
            agentSession = ref
        } else if agent == nil, previous != nil, !agentStillRunning {
            // It exited while we watched (/exit, ^C, or it couldn't go on: signed out, no connection). Its conversation
            // is offered where it was, or a new start when nothing was said; only a quit or a crash of Shannon's has
            // it started again at the next launch.
            keptConversation[paneID] = nil
            if !reopenUpdated(paneID, was: previous?.ai, saved: agentSession) { agentSession?.ended = true }
        } else if let agent, let ai = agent.ai, agentSession.map({ ($0.ai ?? .claude) != ai || $0.sessionID.isEmpty }) ?? true {
            // Nothing said to it yet, so no conversation: still it's what was open here.
            agentSession = .unsaid(ai, launch: AIAccounts.shared.command(ai), cwd: agent.cwd)
        }
        if previous == nil, let agent, pane.ai != agent.ai { updatePane(paneID) { $0.ai = agent.ai } }
        if agentSession != pane.agentSession || tmuxSession != pane.tmuxSession {
            updatePane(paneID) { $0.agentSession = agentSession; $0.tmuxSession = tmuxSession }
        }
        if agent == nil, previous != nil { nameFromShell(paneID) }
    }

    /// ChatGPT quits once it has updated itself, and asks to be started again: Shannon does, in the same
    /// conversation.
    private func reopenUpdated(_ paneID: UUID, was ai: AIProvider?, saved: AgentSessionRef?) -> Bool {
        if let command = startsAgain.removeValue(forKey: paneID), Date().timeIntervalSince(command.asked) < 20, let session = sessions.existing(paneID) {
            DebugLog.write("agent \(paneID.uuidString.prefix(4)) starts again with its key")
            session.view.send(txt: TypedText.command(command.line) + "\r")
            return true
        }
        guard let ai, let session = sessions.existing(paneID), case let rows = session.screenRows(), ai.quitToUpdate(onScreen: rows),
              let command = saved?.resumeCommand ?? session.lastAICommand else { return false }
        DebugLog.write("agent \(paneID.uuidString.prefix(4)) updated itself, starting it again")
        if let why = ai.updateFailure(onScreen: rows) { session.tellNextTime(why) }
        session.view.send(txt: TypedText.command(command) + "\r") // the shell buffers it until its prompt is up
        return true
    }

    /// Claude finished a turn, or hit a permission prompt/question, while you could not see it.
    private func agentStatusChanged(_ paneID: UUID, from old: AgentStatus?, to agent: AgentSnapshot) {
        var finished = old == .busy && agent.status == .idle
        // Claude starting up (a resumed session loading) works
        // and goes idle, sometimes twice, slowly when many sessions resume at once: that's
        // not an answer. After a relaunch every resumed session did this, and each one came
        // back as new under the bell, with a notification. Work you start counts, however soon.
        let began = busySince[paneID], asked = prompted[paneID].map { sent in began.map { $0 >= sent } ?? false } ?? false
        // A message that didn't go, or that Claude's cloud only took: no answer.
        if let chat = cloud(paneID), !CloudChats.shared.answers(chat) { finished = false }
        if finished { reloadLinkedPage(ofPane: paneID) }
        if finished, askedAtStart.remove(paneID) != nil {
            DebugLog.write("agent \(paneID.uuidString.prefix(4)) answered what it was started with")
            if tab(ofRun: paneID) != nil { prompted[paneID] = nil } // from here on, a Return is yours
        } else if finished, !asked, let until = startupUntil[paneID], let began, began < until {
            DebugLog.write("agent \(paneID.uuidString.prefix(4)) startup turn, not a finish")
            finished = false
        } else if finished, agent.resumed, prompted[paneID] == nil {
            DebugLog.write("agent \(paneID.uuidString.prefix(4)) reopened and asked nothing, not a finish")
            finished = false
        }
        if finished, let began { StarAsking.shared.finished(after: Date().timeIntervalSince(began), transcript: agent.transcriptPath) }
        // Another chat gets its answer, and says when it's done itself.
        if finished, LinkDesk.shared.asks.isAnsweringAnAI(paneID) { finished = false }
        // Left open in front of an empty chair: the phone still hears it.
        if finished, isVisibleToUser(pane: paneID) { PhoneDesk.shared.finishedInFront(paneID) }
        guard !isVisibleToUser(pane: paneID) else { return }
        if agent.status == .waiting { return tellNeedsYou(paneID, agent) }
        // Some schedules run every minute: a run that's done turns blue under Scheduled, and that's all.
        if finished, tab(ofRun: paneID).map(isQuietRun) == true {
            markAttention(pane: paneID, force: true, quietly: true)
            return updateBadge()
        }
        guard finished, let (tab, title, place) = news(of: paneID, agent) else { return }
        notifier?.post(.finished, tabID: tab, headline: "\((agent.ai ?? .claude).name) is done", title: title, place: place, detail: agent.asked)
    }

    private func tab(ofRun paneID: UUID) -> TerminalTab? {
        layout.location(ofPane: paneID).flatMap { $0.tab.routineID == nil ? nil : $0.tab }
    }

    /// A schedule's run you haven't written to: being done isn't news. Once you go on with it, it's a chat like any other.
    func isQuietRun(_ tab: TerminalTab) -> Bool {
        tab.routineID != nil && tab.paneIDs.allSatisfy { prompted[$0] == nil }
    }

    /// Marks a chat you can't see, and says how macOS tells it; nil when something in Shannon does.
    private func news(of paneID: UUID, _ agent: AgentSnapshot) -> (tab: UUID, title: String, place: String?)? {
        guard let (wid, tab) = layout.location(ofPane: paneID), let w = window(wid) else { return nil }
        markAttention(pane: paneID, force: true)
        // A pane beside the one you're typing in, or the chat of the page you're on: its color, or the line
        // over the page, says enough. No banner.
        guard !isInFront(tab.id) else { return nil }
        // The circle at the top of the Mac says it.
        guard !news.tells(ofWindow: wid) else { return nil }
        // In a split tab, name the pane's own session so you know which one it is.
        return (tab.id, tab.isSplit ? agent.title ?? tab.displayTitle : tab.displayTitle,
                project(ofTab: tab)?.name ?? tab.groupID.flatMap { w.group($0)?.name })
    }

    func tellNeedsYou(_ paneID: UUID, _ agent: AgentSnapshot) {
        guard let (tab, title, place) = news(of: paneID, agent) else { return }
        // The question itself is what you want to read; it comes on its screen a moment after it says it has one.
        Task { @MainActor [weak self] in
            for _ in 0..<12 where self?.question(ofPane: paneID) == nil {
                try? await Task.sleep(for: .milliseconds(150))
                guard self?.agents[paneID]?.status == .waiting else { return }
            }
            guard let self, self.attentionPanes.contains(paneID), !self.isVisibleToUser(pane: paneID) else { return }
            self.notifier?.post(.needsInput, tabID: tab, headline: self.question(ofPane: paneID) ?? "\((agent.ai ?? .claude).name) needs you",
                                title: title, place: place, detail: agent.asked)
        }
    }

    /// A command it left running looks stuck. Where the circle can't say so, macOS does.
    func tellStuck(_ paneID: UUID, _ command: CommandWatch.Stuck) {
        guard let (wid, tab) = layout.location(ofPane: paneID), !isVisibleToUser(pane: paneID), !news.tells(ofWindow: wid) else { return }
        notifier?.post(.needsInput, tabID: tab.id, headline: CommandWatch.Stuck.question, title: tab.displayTitle, place: project(ofTab: tab)?.name, detail: command.why)
    }

    /// How long after a resumed Claude shows up it's still starting up (loading, and slow
    /// when a relaunch resumes every session at once); a new one is up in a moment.
    static let startupGrace: TimeInterval = 30
    static let newSessionGrace: TimeInterval = 8

    /// You're looking at this pane: its tab is in front of you and, when split, it's the focused pane.
    func isVisibleToUser(pane paneID: UUID) -> Bool {
        guard let tab = layout.location(ofPane: paneID)?.tab else { return false }
        return isTabVisible(tab.id) && tab.focusedPaneID == paneID
    }

    /// The chat is on screen in front of you: app active, its window key, its tab the active one, and the
    /// window showing the chat, not only a page.
    func isTabVisible(_ tabID: UUID) -> Bool {
        isInFront(tabID) && windowID(containingTab: tabID).map { stage($0).chatOnScreen } == true
    }

    /// Its window is the one you're in and it's the tab you're on, whatever shows there.
    func isInFront(_ tabID: UUID) -> Bool {
        guard NSApp.isActive, let wid = windowID(containingTab: tabID), window(wid)?.activeTabID == tabID else { return false }
        return (NSApp.keyWindow as? TerminalWindow)?.windowID == wid
    }

    /// Coming back to a window counts as seeing the chat it shows.
    func seen(windowID: UUID, reason: String) {
        if stage(windowID).chatOnScreen, let tab = window(windowID)?.activeTabID { clearIndicators(tab, reason: reason) }
    }

    /// You read what a pane's Claude finished, or went on without.
    func markSeen(pane paneID: UUID) { clearAttention(pane: paneID, reason: "read on the page") }

    /// Brings a tab to the front (notification click).
    func reveal(tabID: UUID) {
        guard let wid = windowID(containingTab: tabID) else { return }
        DebugLog.write("notification click \(tabID.uuidString.prefix(4))")
        open(tabID)
        windows?.focusWindow(for: wid)
        FrontKeeper.shared.broughtByHand()
        NSApp.activate()
    }

    // MARK: - Agent strips

    /// Panes whose agents strip is folded to its header line (for this run only).
    private(set) var collapsedAgentStrips: Set<UUID> = []

    func toggleAgentStrip(_ paneID: UUID) {
        if collapsedAgentStrips.remove(paneID) == nil { collapsedAgentStrips.insert(paneID) }
    }

    /// Per pane, the savvy-progress flow whose band you closed in Chat (by title); a new flow shows again.
    var dismissedSavvyFlows: [UUID: String] = [:]

    /// Per pane, the model or effort just picked in Chat, shown until Claude's next reply says it itself.
    var pickedModel: [UUID: (alias: String, at: Date)] = [:]
    var pickedEffort: [UUID: (level: String, at: Date)] = [:]
    /// Per pane, a model or effort picked while it answered, sent once it's done.
    var queuedPick: [UUID: QueuedPick] = [:]
    /// Stacked: each window's edge of the card underneath, and the card the pointer is resting on there.
    @ObservationIgnored var stackEdges: [UUID: (rect: CGRect, side: WindowStage.Side)] = [:]
    @ObservationIgnored var stackResting: [UUID: (side: WindowStage.Side, task: Task<Void, Never>)] = [:]
    /// While Shannon puts last time's windows back, their coming to the front isn't you choosing one.
    @ObservationIgnored var restoringWindows = false
    /// When you last typed a key (not a shortcut), anywhere in Shannon.
    @ObservationIgnored var lastTypedAt = Date.distantPast
    /// Per pane, the permissions picked: waiting to be sent, or sent and shown until the session says.
    var queuedPermission: [UUID: (ai: AIProvider, id: String)] = [:]
    var pickedPermission: [UUID: (id: String, at: Date)] = [:]
    /// Per pane, why the last permissions pick didn't take.
    var permissionTrouble: [UUID: String] = [:]

    // MARK: - Resume

    /// Panes where a resume was just typed; hides the offer until Claude shows up.
    private(set) var resumeLaunched: Set<UUID> = []
    /// Per pane, the tmux session its client is showing right now.
    private(set) var liveTmux: [UUID: TmuxSessionRef] = [:]
    /// `tmux has-session`, asked once per pane while its offer is up (views read it while drawing).
    @ObservationIgnored private var tmuxAlive: [UUID: Bool] = [:]
    /// Whether each pane's saved Claude session has a conversation to resume, looked up once.
    @ObservationIgnored private var keptConversation: [UUID: Bool] = [:]
    /// AIs told to quit to start again another way: the command, and since when.
    @ObservationIgnored var startsAgain: [UUID: (line: String, asked: Date)] = [:]

    /// What this pane was running before the app restarted: a Claude session to resume,
    /// or a tmux session to re-attach (or recreate, with Claude resumed inside).
    func recovery(_ paneID: UUID) -> TabRecovery? {
        guard agents[paneID] == nil, cloud(paneID) == nil, liveTmux[paneID] == nil, !resumeLaunched.contains(paneID),
              let pane = layout.location(ofPane: paneID)?.tab.pane(paneID) else { return nil }
        // A Claude that never got a message left no conversation behind: start it afresh instead.
        var agent = pane.agentSession
        if agent != nil, agent?.ai == nil, pane.tmuxSession == nil {
            let kept = keptConversation[paneID] ?? agent?.hasTranscript(in: ClaudeLibrary.chats) ?? true
            keptConversation[paneID] = kept
            agent?.empty = !kept
        }
        if let ai = agent?.ai, agent?.startsAfresh == true { agent?.launch = AIAccounts.shared.command(ai) }
        return TabRecovery.make(agent: agent, tmux: pane.tmuxSession) { ref in
            let alive = tmuxAlive[paneID] ?? TmuxProbe.hasSession(ref)
            tmuxAlive[paneID] = alive
            return alive
        }
    }

    func resumeAgent(_ paneID: UUID) {
        guard let recovery = recovery(paneID), let pane = layout.location(ofPane: paneID)?.tab.pane(paneID) else { return }
        resumeLaunched.insert(paneID)
        tmuxAlive[paneID] = nil
        keptConversation[paneID] = nil
        enter(recovery.command(cwd: pane.cwd), in: paneID)
        // It never came up (its app is gone, or quit at once): offered again.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(20))
            if let self, self.agents[paneID] == nil { self.resumeLaunched.remove(paneID) }
        }
    }

    /// Every pane, in every window, that offers to resume or reattach.
    var recoverablePanes: [UUID] { layout.windows.flatMap(\.tabs).flatMap(\.paneIDs).filter { recovery($0)?.isEnded == false } }

    func resumeAll() { recoverablePanes.forEach(resumeAgent) }

    func dismissResume(_ paneID: UUID) {
        updatePane(paneID) { $0.agentSession = nil; $0.tmuxSession = nil; $0.ai = nil }
        nameFromShell(paneID)
    }

    private func nameFromShell(_ paneID: UUID) {
        guard let shell = sessions.existing(paneID) else { return }
        sessionUpdated(paneID: paneID, autoTitle: shell.autoTitle, cwd: shell.currentDirectory)
    }

    /// A program's bell. Not an AI's: they ring for their own reasons, at work too, and Shannon sees for itself when
    /// one is done or asks something.
    func rang(pane paneID: UUID) {
        if agents[paneID] == nil { markAttention(pane: paneID) }
    }

    /// A bell (unless you're looking at the pane), or Claude finishing or asking (`force`).
    func markAttention(pane paneID: UUID, force: Bool = false, quietly: Bool = false) {
        guard let tab = layout.location(ofPane: paneID)?.tab,
              force || !(isFrontmost(tab.id) && tab.focusedPaneID == paneID),
              !attentionPanes.contains(paneID) else { return }
        attentionPanes.insert(paneID)
        keepUnread(paneID, true)
        updateBadge()
        if !quietly, !isInFront(tab.id) { NSApp.requestUserAttention(.informationalRequest) }
    }

    private func clearAttention(pane paneID: UUID, reason: String) {
        guard attentionPanes.remove(paneID) != nil else { return }
        keepUnread(paneID, false)
        updateBadge()
        DebugLog.write("clear attention \(paneID.uuidString.prefix(4)) (\(reason))")
    }

    /// With the chat, where Shannon finds it the next time it opens.
    private func keepUnread(_ paneID: UUID, _ on: Bool) {
        guard let pane = layout.location(ofPane: paneID)?.tab.pane(paneID) else { return }
        let unread: Bool? = on && (agents[paneID] != nil || pane.agentSession != nil) ? true : nil
        guard pane.unread != unread else { return }
        updatePane(paneID) { $0.unread = unread }
    }

    private func bringBackUnread(in windowID: UUID) {
        attentionPanes.formUnion((window(windowID)?.tabs ?? []).flatMap(\.unreadChats))
        updateBadge()
    }

    func markActivity(pane paneID: UUID) {
        // Claude's spinner redraws constantly; its status glyph already says "working". Nor is an earlier chat's loading news.
        guard agents[paneID] == nil, !resumeLaunched.contains(paneID), let tabID = layout.location(ofPane: paneID)?.tab.id,
              !isFrontmost(tabID), !activity.contains(tabID) else { return }
        activity.insert(tabID)
    }

    /// You looked at the tab: its focused pane (every pane, if `allPanes`) is seen.
    /// The other panes of a split tab keep their color until you go to them.
    func clearIndicators(_ tabID: UUID, allPanes: Bool = false, closing: Bool = false, reason: String = "select") {
        // While Shannon opens, its windows come up one after the other under the opening: you've seen none of it.
        guard !launching || allPanes else { return }
        guard let tab = layout.location(ofPane: tabID)?.tab else { return }
        lastSeen[tab.id] = Date()
        for pane in allPanes ? tab.paneIDs : [tab.focusedPaneID] {
            clearAttention(pane: pane, reason: reason)
            // What you asked other chats with @, you read here.
            for other in LinkDesk.shared.asks.answered(in: pane) { clearAttention(pane: other, reason: "answer read where you asked") }
        }
        if activity.contains(tabID) { activity.remove(tabID) }
        if markedUnread.contains(tabID), !tab.paneIDs.contains(where: attentionPanes.contains) { markedUnread.remove(tabID) }
        if !tab.paneIDs.contains(where: attentionPanes.contains) { notifier?.clear(tabID: tabID) }
        // A routine's latest run says how it stands now: what its earlier ones said isn't news anymore.
        if !closing, let runs = listedRuns(with: tab), runs.latest.id == tabID {
            for run in runs.earlier where status(ofTab: run) == .finished && !markedUnread.contains(run.id) { clearIndicators(run.id, allPanes: true, reason: "a later run was read") }
        }
    }

    /// Dock badge: how many panes are waiting for you. Not a schedule's run that's done.
    private func updateBadge() {
        notifier?.setBadge(attentionPanes.count { pane in
            guard let tab = tab(ofRun: pane), isQuietRun(tab) else { return true }
            return status(ofPane: pane, in: tab) != .finished
        })
    }

    // MARK: - Status

    /// What a pane's (or tab's) dot and color say, most urgent first.
    enum PaneStatus: Int, Comparable {
        /// `background`: the chat is free, and what it started (agents, shells, a workflow) still runs.
        case none, idle, background, activity, working, finished, needsYou
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

        /// One circle for several chats (a project's tile, a folded project, Scheduled): one that needs you, then one
        /// at work, and done only once none is. A chat done in a project where another still runs isn't all of it done.
        static func together(_ all: [Self]) -> Self {
            let most = all.max() ?? .none
            return most == .finished && all.contains(.working) ? .working : most
        }
    }

    /// A Claude asking something before its chat starts (TerminalSession.claudeAsksFirst): it needs you.
    func claudeAsksFirst(pane paneID: UUID, _ asks: Bool) {
        guard asks != claudeAsking.contains(paneID) else { return }
        if asks {
            claudeAsking.insert(paneID)
            DebugLog.write("claude \(paneID.uuidString.prefix(4)) asks something before its chat starts")
        } else {
            claudeAsking.remove(paneID)
        }
    }

    func status(ofPane paneID: UUID, in tab: TerminalTab) -> PaneStatus {
        let agent = agents[paneID]
        if agent?.status == .waiting || AtlastHost.isAsking(chat: paneID) || claudeAsking.contains(paneID)
            || unsent[paneID] != nil || pagesWaiting[paneID] != nil || (agent?.status == .idle && CommandWatch.shared.stuck[paneID] != nil) { return .needsYou }
        // At work again is what counts, whatever it finished before.
        if agent?.status == .busy, !(attentionPanes.contains(paneID) && isComingBack(paneID)) { return .working }
        if attentionPanes.contains(paneID) { return rang(paneID, in: tab) ? .needsYou : .finished } // bell, or Claude done
        if agent?.status == .busy { return .working }
        // Claude's own status says it all: what it printed while loading isn't news.
        if let agent { return agent.backgroundWork ? .background : .idle }
        return !tab.isSplit && activity.contains(tab.id) ? .activity : .none
    }

    /// Busy only with loading its conversation again, as Shannon opens: nobody has asked it anything since.
    private func isComingBack(_ paneID: UUID) -> Bool {
        prompted[paneID] == nil && !askedAtStart.contains(paneID)
            && (agents[paneID]?.resumed == true || startupUntil[paneID].map { Date() < $0 } == true)
    }

    /// What waits for you there is a bell, not a chat that's done: one that's just coming back, as Shannon opens, is a chat.
    func rang(_ paneID: UUID, in tab: TerminalTab) -> Bool {
        attentionPanes.contains(paneID) && agents[paneID] == nil && !tab.unreadChats.contains(paneID)
    }

    /// Claude answered in this pane, but what it started still runs beside the chat.
    func hasBackgroundWork(pane paneID: UUID) -> Bool { agents[paneID]?.backgroundWork == true }

    func hasBackgroundWork(_ tab: TerminalTab) -> Bool { tab.paneIDs.contains { hasBackgroundWork(pane: $0) } }

    func status(ofTab tab: TerminalTab) -> PaneStatus {
        var s = tab.paneIDs.map { status(ofPane: $0, in: tab) }.max() ?? .none
        if s < .activity, activity.contains(tab.id), self.agent(inTab: tab) == nil { s = .activity }
        return s
    }

    /// A pane's name in its tab's segment: its shell's or Claude's, else its folder.
    /// The tab's own pane shows the tab's custom name when it has one.
    func title(ofPane paneID: UUID, in tab: TerminalTab) -> String {
        if let file = tab.pane(paneID)?.filePath { return (file as NSString).lastPathComponent }
        if paneID == tab.id, let custom = tab.customTitle, !custom.isEmpty { return custom }
        if let agent = agents[paneID], let t = agent.title { return t }
        return paneTitles[paneID] ?? tab.pane(paneID)?.cwd.map(TerminalSession.prettyFolder) ?? "Terminal"
    }

    /// The tab is the active tab of its window (what the user is looking at).
    private func isFrontmost(_ tabID: UUID) -> Bool {
        guard let wid = windowID(containingTab: tabID) else { return false }
        return window(wid)?.activeTabID == tabID
    }

    // MARK: - Helpers

    private func cascadedFrame(from windowID: UUID) -> WindowFrame? {
        guard var f = window(windowID)?.frame else { return nil }
        f.x += 28; f.y -= 28
        return f
    }
}

/// A scroll position in Chat, away from the end of the conversation.
struct ReaderPlace {
    let path: String
    let y: CGFloat
    /// It stopped by itself at the start of a long answer: it goes on by itself from there too.
    var held = false
    var read: QuietChat.Mark?
}

/// A message being written in Chat: its text and attached files.
struct ReaderDraft {
    var text = ""
    var files: [URL] = []
    /// Sent or queued messages Claude's files don't show yet, kept while you're on another tab.
    var pending: [ReaderView.PendingMessage] = []
    /// What was deleted from the field.
    var memory = DraftMemory()
}

/// Appends to $SHANNON_SUPPORT_DIR/debug.log when SHANNON_DEBUG=1.
enum DebugLog {
    private static let path: String? = {
        let env = ProcessInfo.processInfo.environment
        return env["SHANNON_DEBUG"] == "1" ? env["SHANNON_SUPPORT_DIR"].map { $0 + "/debug.log" } : nil
    }()

    static func write(_ line: @autoclosure () -> String) {
        guard let path else { return }
        let stamp = String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
        let data = Data("\(stamp) \(line())\n".utf8)
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { FileManager.default.createFile(atPath: path, contents: data) }
    }
}
