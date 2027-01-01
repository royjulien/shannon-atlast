import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// A small window on a Claude session's transcript, for the Reader: its latest turns, then
/// what's appended, with earlier and later pages read from the file as you scroll to them.
/// All file work happens off the main thread.
@MainActor
@Observable
final class ConversationFeed {
    private(set) var conversation = Conversation()
    /// The same turns as the chat shows them.
    private(set) var rows: [QuietChat.Row] = []
    private(set) var loaded = false
    private(set) var hasEarlier = false
    /// The window reaches the end of the transcript; false while reading further back.
    private(set) var following = true

    /// The turns at the top of the window changed: the list keeps what's on screen in place
    /// by moving as much as its height changed, then clears this.
    @ObservationIgnored var topChanged = false

    @ObservationIgnored let path: String
    @ObservationIgnored private var window: TranscriptWindow
    #if DEBUG
    /// Pages read, for the debug channel's `readerStats?`: a window that keeps paging back and forth shows here.
    nonisolated(unsafe) static var stats: [String: Int] = [:]
    #endif
    #if DEBUG
    nonisolated(unsafe) static var trace: [String] = []
    #endif
    static func count(_ name: String) {
        #if DEBUG
        stats[name, default: 0] += 1
        #endif
    }
    /// One file read at a time, so results never overlap.
    @ObservationIgnored private var working = false

    init(path: String) {
        self.path = path
        window = TranscriptWindow(path: path)
    }

    /// Runs `change` on a copy of the window in the background and shows the result.
    private func apply(_ change: @escaping @Sendable (inout TranscriptWindow) -> Void, priority: TaskPriority = .userInitiated, _ name: String = #function) async {
        #if DEBUG
        Self.stats[String(name.prefix(while: { $0 != "(" })), default: 0] += 1
        #endif
        let before = window
        window = await Task.detached(priority: priority) {
            var w = before
            change(&w)
            return w
        }.value
        publish()
    }

    private func publish() {
        if conversation != window.conversation {
            if conversation.turns.first?.id != window.conversation.turns.first?.id, loaded { topChanged = true }
            conversation = window.conversation
            rows = QuietChat.rows(conversation.turns)
        }
        if hasEarlier != window.hasEarlier { hasEarlier = window.hasEarlier }
        if following != window.following { following = window.following }
        if !loaded { loaded = true }
    }

    /// Shows the latest turns: the first time, or coming back to the tab. `keepPlace`: you'd
    /// scrolled up, so the turns you were reading stay.
    func open(keepPlace: Bool = false) async {
        guard !working else { return }
        working = true
        defer { working = false }
        topChanged = false
        if loaded && keepPlace {
            if window.following { await apply({ $0.poll() }) }
        } else if loaded && window.following {
            await apply({ $0.trimToLatest() })
        } else {
            await apply({ $0.loadLatest() })
        }
    }

    /// Takes in what Claude appended since the last call. `trim`: you're at the end, so
    /// what scrolled far out of view can go.
    func poll(trim: Bool, near: ClosedRange<Int>? = nil) async {
        guard loaded, !working, window.following else { return }
        working = true
        defer { working = false }
        await apply({ w in
            w.poll()
            if trim { w.trimToLatest(protecting: near) }
        }, priority: .utility)
    }

    /// Your last message went back to the field.
    func takeBackLast() async {
        while working { try? await Task.sleep(for: .milliseconds(20)) }
        window.takeBackLast()
        publish()
    }

    /// Reads a page before the window, then, once the list has moved, lets go of what's over
    /// the limit at the far end. `trim: false` keeps the end: the page only fills the view.
    /// `near`: the turns on screen or close to it once the page is in, which no trim lets go.
    func loadEarlier(trim: Bool = true, near: @MainActor () -> ClosedRange<Int>? = { nil }) async {
        guard loaded, !working, window.hasEarlier else { return }
        working = true
        defer { working = false }
        let count = window.conversation.turns.count
        await apply({ $0.loadEarlier() })
        let added = window.conversation.turns.count - count
        try? await Task.sleep(for: .milliseconds(150))
        topChanged = false
        if trim { window.trimNewest(keeping: added, protecting: near()) }
        publish()
    }

    /// The same downwards, when reading back through the conversation.
    func loadLater(near: @MainActor () -> ClosedRange<Int>? = { nil }) async {
        guard loaded, !working, !window.following else { return }
        working = true
        defer { working = false }
        let count = window.conversation.turns.count
        await apply({ $0.loadLater() })
        let added = window.conversation.turns.count - count
        try? await Task.sleep(for: .milliseconds(150))
        topChanged = false
        window.trimOldest(keeping: added, protecting: near())
        publish()
    }
}

/// A pane's Claude conversation, drawn natively: your prompts, Claude's work folded
/// into one line per turn, its answers as formatted text. Claude keeps running in the
/// terminal underneath; what you type here is sent to it.
struct ReaderView: View {
    let paneID: UUID
    let model: AppModel

    @State private var feed: ConversationFeed?
    @State private var draft = ""
    /// What was deleted from the field, to bring back.
    @State private var cleared: String?
    /// Dictation (or an input method) is writing in the field, not yet in `draft`.
    @State private var composing = false
    @State private var openWork: Set<Int> = []
    @State private var openTools: Set<String> = []
    /// Images and files to send with the next message.
    @State private var attachments: [URL] = []
    @State private var dropTargeted = false
    /// Completion: commands and files to offer, the highlighted one, the draft Esc dismissed
    /// them for, and Claude's own grey suggestion (read off its terminal).
    @State private var commandList: [Completion] = []
    @State private var fileList: [String]?
    @State private var selection = 0
    @State private var dismissedFor: String?
    @State private var suggestion: String?
    /// Follows the newest content unless you scrolled up to read.
    @State private var position = ScrollPosition(edge: .bottom)

    /// On the newest content: stays on while content comes in, off once you scroll up.
    @State private var pinned = true
    /// The scroll offset and whether it's at the end, kept out of SwiftUI's state: they
    /// change with every frame of a scroll, and with every row the list measures. Written
    /// from the scroll-geometry action, state would update the view again from inside that
    /// update, and in a long conversation the two could feed each other without end.
    @State private var lastOffset = OffsetBox()
    @State private var userScrolling = false
    /// Away from the end: the down button shows. Its own object, so only the button redraws.
    @State private var away = AwayFlag()

    /// Where each section of the list is, from the top of what's on screen, by its first turn's id,
    /// with its last turn's id. Kept out of SwiftUI's state as the offset is.
    @State private var frames = FrameBox()

    final class SeenBox { var date = Date.distantPast }

    final class FrameBox {
        var sections: [Int: (last: Int, minY: CGFloat, maxY: CGFloat)] = [:]
        /// Where each turn's answer starts, from the top of the conversation, and how big each of your messages is.
        var answers: [Int: CGFloat] = [:]
        var cards: [Int: CGSize] = [:]
        /// What you've read; anything after it is new.
        var read: QuietChat.Mark?
        /// Stopped at the start of a new answer, with more of it below.
        var held = false
    }

    /// The whole conversation, as what's in it measures its place.
    nonisolated static let whole = "conversation"

    /// How far past the screen turns are kept when a page is let go: further than the next page is
    /// read from (`pageMargin`), so letting one go never brings it back at once.
    private static let keepMargin: CGFloat = 1000

    /// The turns on screen or within `keepMargin` of it, by id, from where the sections last were.
    private func nearTurns(_ feed: ConversationFeed) -> ClosedRange<Int>? {
        let ids = Set(feed.conversation.turns.map(\.id))
        let view = lastOffset.container
        let near = frames.sections.filter { ids.contains($0.key) && $0.value.maxY >= -Self.keepMargin && $0.value.minY <= view + Self.keepMargin }
        guard let first = near.keys.min(), let last = near.values.map(\.last).max() else { return nil }
        return first...max(first, last)
    }

    final class OffsetBox {
        /// Off until the view is at the place it opens on: before that, the offset is
        /// the scroll view's first guess and isn't saved as yours.
        var tracking = false
        var y: CGFloat = 0
        var atBottom = true
        var content: CGFloat = 0
        var container: CGFloat = 0
    }

    /// How close to either end of the window the next page is read.
    private static let pageMargin: CGFloat = 600

    private struct ScrollState: Equatable {
        let width: CGFloat
        let container: CGFloat
        let offset: CGFloat
        let content: CGFloat
        let atBottom: Bool
        /// Nothing to scroll to.
        var fits: Bool { content <= container }
    }
    @State private var settleTask: Task<Void, Never>?

    @State private var fieldWidth: CGFloat = 700
    /// The message is longer than a line: it gets the whole box, the buttons go under it.
    @State private var roomy = false
    /// You've typed since the chat appeared (a draft it brought back doesn't count): the box may animate.
    @State private var typedHere = false
    @State private var broughtBack = ""
    /// The conversation has been put where you left it (see the task that opens it).
    @State private var placed = false
    /// Bumped to give the message field the keyboard.
    @State private var focusRequest = -1
    /// The AI's open dialog, read off its terminal; its keys go there.
    @State private var dialog: TerminalSession.OpenDialog?
    /// What its terminal shows under a message the conversation has no answer to.
    @State private var said: TerminalSession.OpenDialog?
    /// Why there's nothing to read, while there isn't.
    @State private var emptyWhy = EmptyChat.starting
    /// Its box has been up long enough to be seen: until then your keys don't reach it, so what you were
    /// typing as it opened never answers it.
    @State private var dialogSeen = false
    /// You were writing a message when it asked: that's still a message, for once it's answered, not the answer.
    @State private var midMessage = false
    @State private var dialogSince = Date.distantPast
    /// Claude's spinner word ("Cogitating…") while it works, read off its terminal.
    @State private var activity: String?
    /// Looked at several times a second: kept out of what redraws, or the whole window lays itself out each time.
    @State private var activitySeen = SeenBox()
    /// When the spinner line appeared (for its timer when nothing better is known).
    @State private var activitySince = Date()
    /// Messages you sent that the conversation doesn't show yet (queued, or Claude is
    /// still writing them down): shown dimmed at its end.
    @State private var pending: [PendingMessage] = []
    /// The @ button's list is open.
    @State private var pickingAI = false
    /// Why the attached files can't go with the message.
    @State private var refused: String?

    struct PendingMessage: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let at: Date
        /// Sent while Claude worked: it reads it mid-turn or after.
        let queued: Bool
        /// The files that went with it, shown as previews on it.
        var files: [URL] = []
    }

    var body: some View {
        let agent = model.agents[paneID]
        VStack(spacing: 0) {
            conversation(agent)
                // Queued messages stay listed when you switch tabs and come back.
                .onChange(of: pending) { _, list in model.readerDrafts[paneID, default: ReaderDraft()].pending = list }
                .onChange(of: isBehindPage) { _, hidden in if !hidden { takeUpDraft() } }
                .onChange(of: model.draftsGivenBack) {
                    guard !isBehindPage else { return }
                    takeUpDraft()
                    // Written for a question that's over: not the answer to the next one.
                    if model.lateAnswers.remove(paneID) != nil, dialog != nil { midMessage = true }
                }
            VStack(spacing: 8) {
                if let windowID { AttentionLine(windowID: windowID, model: model, place: .chat, pane: paneID) }
                if let dialog, let signIn = dialog.geminiSignIn {
                    GeminiKeyCard(ask: signIn, useKey: { model.useGeminiKey($0, in: paneID); focusRequest += 1 }) { model.pickDialogOption($0, from: signIn.current, in: paneID) }
                } else if let dialog, let terms = dialog.terms {
                    AntigravityTermsCard(terms: terms, later: later(AntigravityStart.asks)) { sharing in
                        Task { await model.answerTerms(terms, sharing: sharing, in: paneID) }
                        focusRequest += 1
                    }
                } else if let dialog, let trust = dialog.trust {
                    AntigravityTrustCard(trust: trust, later: later(AntigravityTrust.asks)) { pick(trust.yes, from: trust.current) }
                } else if let dialog, let ask = simpleAsk, ask.picksSeveral {
                    SeveralBox(ask: ask, words: model.typedAnswer(to: ask, in: paneID), leave: Self.leave(dialog, ask), press: { press($0, dialog) },
                               tick: { model.tick($0, seen: ask, in: paneID) }) { model.sendTicked(ask, in: paneID); focusRequest += 1 }
                } else if let dialog, let ask = simpleAsk {
                    if ask.isPermission, ask.runs { CommandBox(ask: ask) { pick($0, from: ask.current) } }
                    else { ChoiceBox(ask: ask, words: model.typedAnswer(to: ask, in: paneID), leave: Self.leave(dialog, ask), press: { press($0, dialog) },
                                   send: { model.sendTypedAnswer(to: ask, in: paneID); focusRequest += 1 }) { pick($0, from: ask.current) } }
                } else if let dialog {
                    DialogBox(dialog: dialog, heading: Self.heading(dialog), asks: !dialog.isUpdating, press: { press($0, dialog) }) { option, current in pick(option, from: current) }
                } else if agent?.status == .waiting {
                    waitingLine(agent)
                } else if let said {
                    DialogBox(dialog: said, heading: "\(said.ai.name) says", asks: false, press: { _ in }) { _, _ in }
                }
                if let refused {
                    NoteRow(text: refused, isError: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                        .onChange(of: attachments) { self.refused = nil }
                }
                if let cloud, cloud.ai == .claude, CloudChats.shared.page(cloud) != nil { CloudCard(chat: cloud, model: model) }
                inputBar(agent)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: Self.column)
            SessionNotices(paneID: paneID, model: model, permissionMode: feed?.conversation.permissionMode)
                .frame(maxWidth: Self.column)
        }
        .background(.look(Look.card))
        .onDrop(of: DroppedFiles.utTypes, isTargeted: $dropTargeted) { providers in
            DroppedFiles.read(providers) { attach($0) }
            return true
        }
        .onChange(of: model.readerAttachRequest?.id) { _, _ in
            if let r = model.readerAttachRequest, r.pane == paneID, !isBehindPage { attach(r.files) }
        }
        .environment(\.readerActions, ReaderActions(
            pane: paneID,
            who: agent?.ai?.name ?? "Claude",
            run: { [model, paneID] in model.runForClaude($0, from: paneID, takeKeyboard: $1) },
            runState: { [model, paneID] in model.commandRuns[AppModel.runKey($0, claudePane: paneID)] },
            reportNow: { [model, paneID] in model.reportRunNow($0, claudePane: paneID) },
            showRun: { [model] in model.open($0.runPane) },
            openFile: { [model, paneID] in model.openFile($0, from: paneID) },
            openOutside: { [model, paneID] in model.openFile($0, from: paneID, outside: true) },
            fileAction: { [model, paneID] in model.openFile($0, from: paneID, as: $1) },
            folder: agent?.cwd,
            project: model.projectFolder(ofPane: paneID).flatMap { PullRequestDesk.shared.project(at: $0)?.root },
            agent: { [model, paneID] id in
                guard let agent = model.agents[paneID], let path = agent.transcriptPath, let found = agent.usage?.subagents.first(where: { $0.id == id }) else { return nil }
                return (found, path)
            },
            showChange: { [model, paneID] in await model.showChange($0, from: paneID) }))
        .environment(\.openURL, WebBrowser.action)
        .environment(\.openSender) { [model, paneID] in model.openSender($0, of: paneID) }
        .task(id: model.debugTranscript ?? agent?.transcriptPath) {
            guard let path = model.debugTranscript ?? agent?.transcriptPath else { feed = nil; return }
            let f = model.conversationFeed(path)
            feed = f
            // Back to the place you'd scrolled up to in this conversation, else its end.
            let place = model.readerPlaces[paneID].flatMap { $0.path == path ? $0 : nil }
            lastOffset.tracking = false
            await f.open(keepPlace: place != nil)
            if let place {
                pinned = place.held
                frames.read = place.held ? place.read : QuietChat.mark(f.rows)
                frames.held = place.held
                position.scrollTo(y: place.y)
                try? await Task.sleep(for: .milliseconds(80))
                position.scrollTo(y: place.y)
            } else {
                readAll()
                settle()
                try? await Task.sleep(for: .milliseconds(110))
            }
            // Shown once it's where you left it: it first laid out at its end, then moved there as its rows
            // were measured, and the text slid into place each time you came back.
            placed = true
            lastOffset.tracking = true
            while !Task.isCancelled {
                await f.poll(trim: pinned && !userScrolling, near: nearTurns(f))
                pageIfNeeded(f)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        .onAppear {
            if mayTakeKeyboard { focusRequest += 1 }
            if let saved = model.readerDrafts[paneID] {
                broughtBack = saved.text
                draft = saved.text
                cleared = saved.memory.cleared
                attachments = saved.files
                pending = saved.pending
            }
        }
        .onChange(of: draft) { _, text in
            if text.isEmpty { midMessage = false }
            cleared = model.wrote(text, in: paneID)
        }
        .onChange(of: attachments) { _, files in model.readerDrafts[paneID, default: ReaderDraft()].files = files }
        .onChange(of: model.debugScroll?.id) { _, _ in // debug only: `readerScroll`
            guard let to = model.debugScroll?.to else { return }
            if to == "stop" { stoppedScrolling(); return }
            pinned = false
            switch to {
            case "top": position.scrollTo(edge: .top)
            case "bottom": position.scrollTo(edge: .bottom)
            case "latest": backToLatest()
            default: if let y = Double(to) { position.scrollTo(y: y) }
            }
        }
        // Back from the terminal (the view was kept, hidden): to the end if it was there,
        // and draw the rows, which a hidden list can leave undrawn until the next scroll.
        .onChange(of: model.isReading(paneID)) { _, reading in
            if reading, pinned { settle() }
        }
        .onChange(of: model.isFocused(paneID)) {
            // Focus sets every fold again; what you flipped by hand starts over.
            openWork = []
            openTools = []
        }
        .task(id: agent?.cwd) {
            let cwd = agent?.cwd
            commandList = await Task.detached { SlashCommands.all(projectFolder: cwd) }.value
            fileList = nil
        }
        // Claude's dialogs, mirrored here while they're open.
        .task(id: paneID) {
            await followDialog()
        }
        // Claude's grey suggestion, while it's idle and you haven't typed.
        .task(id: paneID) {
            while !Task.isCancelled {
                let idle = model.agents[paneID]?.status == .idle
                // Words, not the lines Claude draws around its prompt (caught while the window resizes).
                let s = idle ? model.screen(of: paneID)?.promptSuggestion().flatMap { $0.contains(where: \.isLetter) ? $0 : nil } : nil
                if s != suggestion { suggestion = s }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: - Conversation

    @ViewBuilder private func conversation(_ agent: AgentSnapshot?) -> some View {
        if let feed, feed.loaded {
            let turns = feed.conversation.turns
            if turns.isEmpty {
                empty(agent)
            } else {
                ScrollView {
                    // Not a lazy stack, on purpose: the window is small, so every row can be
                    // measured, and heights that are never estimates can't feed back into the
                    // layout. SwiftUI's lazy stack is where Chat hung for minutes.
                    VStack(alignment: .leading, spacing: ReaderStyle.gap) {
                        if feed.hasEarlier { pageHint("Scroll up for earlier messages") } else {
                            EarlierRunsView(paneID: paneID, model: model) { showedRun() }
                        }
                        let latest = turns.last?.id
                        let sections = Self.sections(feed.rows)
                        let linked = LinkedPlaces(asks, in: sections, hasEarlier: feed.hasEarlier, following: feed.following)
                        ForEach(linked.first) { AskedByYou(ask: $0, model: model) }
                        // Each of your messages heads its section and sticks to the top while
                        // you scroll through what followed; the next one pushes it away.
                        ForEach(sections, id: \.id) { section in
                            if let prompt = section.prompt, case .prompt(let text) = prompt.kind {
                                StickySection(measured: { messageMeasured(section.id, $0) }) {
                                    MessageBubble(turn: prompt, text: text)
                                } rows: {
                                    ForEach(section.rows) { row in
                                        // A just-started turn has nothing under its message yet: no row,
                                        // so no gap that would push what follows down a beat.
                                        if row.id != prompt.id || !row.turn.steps.isEmpty || row.turn.duration != nil {
                                            turnView(row, latest: latest, agent: agent, showsPrompt: row.id != prompt.id, linked: linked.inTurn[row.id] ?? [])
                                        }
                                    }
                                }
                                .modifier(Placed(box: frames, first: section.id, last: section.rows.last?.last ?? section.id))
                            } else {
                                ForEach(section.rows) { row in
                                    turnView(row, latest: latest, agent: agent, linked: linked.inTurn[row.id] ?? [])
                                        .modifier(Placed(box: frames, first: row.id, last: row.last))
                                }
                            }
                            ForEach(linked.after[section.id] ?? []) { AskedByYou(ask: $0, model: model) }
                        }
                        if feed.following {
                            // What works beside the chat: each of it, or a line for all when you hid them.
                            if model.showAgentStrip, AgentsCard.shows(paneID, model) {
                                AgentsCard(paneID: paneID, model: model)
                            } else if let summary = agent?.backgroundSummary {
                                HStack(spacing: 10) {
                                    VoiceRing(mode: .background).frame(width: 14 * ReaderZoom.shared.scale, height: 14 * ReaderZoom.shared.scale)
                                    Text(summary.prefix(1).uppercased() + summary.dropFirst()).foregroundStyle(.look(Look.muted))
                                }
                                .font(Theme.reader(13))
                                .accessibilityElement(children: .combine)
                            }
                            if let windowID { model.atlast(windowID).claudeTabsCard(chat: paneID, scale: ReaderZoom.shared.scale) }
                            // At the end of the conversation, like a new message: showing it
                            // doesn't shrink the scroll view and shift everything above.
                            pendingArea(agent)
                        } else {
                            pageHint("Scroll down for newer messages")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                    .frame(maxWidth: Self.column, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .coordinateSpace(.named(Self.whole))
                }
                .scrollPosition($position)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                // A short chat sits on the message field, where you write.
                .defaultScrollAnchor(.bottom, for: .alignment)
                .opacity(placed ? 1 : 0)
                // Above the send button, back to the end.
                .overlay(alignment: .bottomTrailing) {
                    DownButton(flag: away) {
                        if feed.following {
                            readAll()
                            settle()
                        } else {
                            backToLatest()
                        }
                    }
                    .padding(.trailing, 22)
                    .padding(.bottom, 10)
                }
                .onScrollGeometryChange(for: ScrollState.self) { g in
                    ScrollState(width: g.containerSize.width, container: g.containerSize.height, offset: g.contentOffset.y, content: g.contentSize.height,
                                atBottom: g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 24)
                } action: { old, new in
                    ConversationFeed.count("geometry")
                    #if DEBUG
                    if ConversationFeed.trace.count < 5000 {
                        ConversationFeed.trace.append(String(format: "%.2f y=%.0f content=%.0f view=%.0f bottom=%d pinned=%d following=%d turns=%d",
                            Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000), new.offset, new.content, new.container,
                            new.atBottom ? 1 : 0, pinned ? 1 : 0, feed.following ? 1 : 0, feed.conversation.turns.count))
                    }
                    #endif
                    lastOffset.atBottom = new.atBottom
                    lastOffset.y = new.offset
                    lastOffset.content = new.content
                    lastOffset.container = new.container
                    if lastOffset.tracking {
                        // Pinned counts as the end: a box that just shrank hasn't caught up yet.
                        model.readerPlaces[paneID] = (new.atBottom || pinned && !frames.held) && feed.following ? nil
                            : ReaderPlace(path: feed.path, y: new.offset, held: pinned && frames.held, read: frames.read)
                    }
                    let isAway = !new.atBottom || !feed.following
                    if away.next != isAway { away.next = isAway; Task { @MainActor in away.on = away.next } }
                    // Scrolls happen after this update, not inside it, so a scroll can't start
                    // another pass of the same update.
                    if feed.topChanged, new.content != old.content {
                        // Turns came or went above: stay on the same line.
                        feed.topChanged = false
                        ConversationFeed.count("scroll.topChanged")
                        let y = max(0, new.offset + new.content - old.content)
                        Task { @MainActor in position.scrollTo(y: y) }
                    } else if new.container != old.container, pinned, !userScrolling {
                        // A shorter or taller view (the message field growing, a split below):
                        // while pinned, move by that much, which keeps the same last line in view.
                        // Not past the start of a new answer.
                        ConversationFeed.count("scroll.container")
                        let y = min(max(0, new.offset + old.container - new.container), answerPlace ?? .infinity)
                        if !frames.held, !new.fits { Task { @MainActor in position.scrollTo(y: y) } }
                        if abs(new.container - old.container) > 2 { settleAfterResize() }
                    }
                    // Narrower or wider, every row wraps anew.
                    if new.width != old.width, pinned, !userScrolling { settleAfterResize() }
                    // All of it on screen: that's its end, whatever place it had. Left at a place of its own, it was drawn
                    // as if scrolled, your message over the answer.
                    if new.fits, !pinned, feed.following, !userScrolling, lastOffset.tracking {
                        Task { @MainActor in if !pinned { readAll(); settleAfterResize() } }
                    }
                    Task { @MainActor in pageIfNeeded(feed) }
                }
                // New content (a turn, Claude's answer growing, the spinner line, a sent
                // message): to the end, while pinned, or to the start of a new answer.
                .onChange(of: contentKey(agent)) { _, _ in ConversationFeed.count("contentKey"); if pinned, feed.following, !userScrolling { settle() } }
                // Only your own scrolling pins or unpins: scrolling up to read unpins, back at
                // the end pins again.
                .onScrollPhaseChange { old, phase in
                    userScrolling = phase == .interacting || phase == .decelerating
                    if userScrolling { settleTask?.cancel(); settleTask = nil }
                    if old == .interacting || old == .decelerating, phase == .idle {
                        stoppedScrolling()
                    }
                }
            }
        } else if agent?.transcriptPath == nil || !waiting.isEmpty {
            empty(agent)
        } else {
            blank(.loading, EmptyChat.reading.words("", resumed: true))
        }
    }

    /// No messages: why, and what its app said meanwhile.
    @ViewBuilder private func empty(_ agent: AgentSnapshot?) -> some View {
        let why = emptyWhy
        let words = why.words((agent?.ai ?? .claude).name, resumed: agent?.resumed == true)
        let asks = asks
        if waiting.isEmpty, model.unsent[paneID] == nil, asks.isEmpty {
            VStack(spacing: 14) {
                if why == .new {
                    blank(.quiet, title: "What are we doing?", cloud?.ai == .claude ? "Ask a question or give Claude a job. It answers on its own page, beside this chat." : agent?.ai == nil
                        ? "Ask a question or give Claude a job. It can use the page beside this chat." : "Ask \(agent?.ai?.name ?? "") a question, or give it a job.")
                    if model.isNewChat(paneID) || cloud != nil { WhereItRuns(paneID: paneID, model: model).padding(.bottom, 8) }
                } else { blank(why.isBusy ? .loading : .quiet, words) }
                notes(agent).padding(.horizontal, 20).padding(.bottom, 20).frame(maxWidth: Self.column)
            }
        } else {
            // Your first message, before the conversation has it: where it will be then.
            ScrollView {
                VStack(alignment: .leading, spacing: ReaderStyle.gap) {
                    if why != .new { Text(words).font(Theme.reader(13)).foregroundStyle(.look(Look.muted)) }
                    notes(agent)
                    ForEach(asks) { AskedByYou(ask: $0, model: model) }
                    pendingArea(agent)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 28)
                .frame(maxWidth: Self.column, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
        }
    }

    @ViewBuilder private func notes(_ agent: AgentSnapshot?) -> some View {
        if let notices = agent?.notices, !notices.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(notices, id: \.text) { NoteRow(text: $0.text, isError: $0.isError) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Nothing to read, and why: the circle, and what to do.
    private func blank(_ mode: VoiceRing.Mode, title: String? = nil, _ words: String) -> some View {
        VStack(spacing: 10) {
            VoiceRing(mode: mode).frame(width: 64, height: 64).padding(.bottom, 8)
            if let title { Text(title).title().foregroundStyle(.look(Look.text)) }
            Text(words).font(Look.reading).foregroundStyle(.look(Look.muted)).lineSpacing(3).frame(maxWidth: 340).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// What this chat asked the ones it's linked with, and you from here.
    private var asks: [LinkedAsk] { LinkDesk.shared.asks.all.filter { $0.from == paneID } }

    /// Changes when what the conversation shows grows or shrinks: turns, the last turn's
    /// steps and answer, messages waiting, Claude's spinner, the cards at its end.
    private func contentKey(_ agent: AgentSnapshot?) -> String {
        let last = feed?.conversation.turns.last
        let answer = last?.answer.reduce(0) { $0 + $1.count } ?? 0
        let results = last?.steps.reduce(0) { if case .tool(let call) = $1, call.result != nil { $0 + 1 } else { $0 } } ?? 0
        return "\(feed?.conversation.turns.count ?? 0)/\(last?.steps.count ?? 0)/\(results)/\(answer)/\(last?.duration != nil)"
            + "/\(waiting.count)/\(model.unsent[paneID]?.count ?? 0)/\(activity != nil)/\(agent?.status.rawValue ?? "")"
            + "/\(asks.count)/\(asks.count(where: \.isOpen))"
            // The cards under it: agents and commands at work, Claude's web tabs.
            + "/\(model.showAgentStrip && AgentsCard.shows(paneID, model) ? Helper.all(in: paneID, model).count : 0)/\(windowID.map { model.atlast($0).usesTabs(chat: paneID) } ?? false)"
    }

    /// Once the new size has settled, to the very end: rows that came into view were only estimated until
    /// now. Not in the same update as the move by y above, which it would cancel.
    private func settleAfterResize() {
        settleTask?.cancel()
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled || !pinned { return }
            settle()
        }
    }

    /// The scroll that puts a new answer's first line right under your message, which stays on top.
    private var answerPlace: CGFloat? {
        guard let feed, let row = QuietChat.unread(feed.rows, after: frames.read), let top = frames.answers[row.id] else { return nil }
        let card = feed.rows.last { if case .prompt = $0.turn.kind { true } else { false } }.flatMap { frames.cards[$0.id]?.height } ?? 0
        return max(0, top - (StickySectionStyle.sticks(card, in: lastOffset.container) ? card : 0) - ReaderStyle.gap - StickySectionStyle.margin)
    }

    /// A message shown whole scrolls with the rest, from its first line: that's where it was clicked, stuck to the top
    /// with its place in the conversation maybe far above.
    private func messageMeasured(_ id: Int, _ size: CGSize) {
        let before = frames.cards[id], view = lastOffset.container
        frames.cards[id] = size
        // Taller because the chat got narrower isn't a click.
        guard let before, before.width == size.width, view > 0,
              StickySectionStyle.sticks(before.height, in: view), !StickySectionStyle.sticks(size.height, in: view),
              let top = frames.sections[id]?.minY, top < 0 else { return }
        settleTask?.cancel()
        settleTask = nil
        pinned = false
        frames.held = false
        let y = max(0, lastOffset.y + top - StickySectionStyle.margin)
        Task { @MainActor in position.scrollTo(y: y) }
    }

    /// You're at the end and saw what's there: it follows the end until another answer starts.
    private func readAll() {
        pinned = true
        frames.held = false
        frames.read = feed.flatMap { QuietChat.mark($0.rows) }
    }

    /// An earlier run of the routine was opened or folded above: what you clicked stays where it is.
    private func showedRun() {
        settleTask?.cancel()
        settleTask = Task { @MainActor in
            pinned = false
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { stoppedScrolling(); settleTask = nil }
        }
    }

    /// Your own scroll ended: at the end, or back where a new answer starts, it goes on by itself.
    private func stoppedScrolling() {
        let place = answerPlace, y = lastOffset.y
        if lastOffset.atBottom, let place, y > place + 2, feed?.following == true { readAll(); return }
        pinned = feed?.following == true && (lastOffset.atBottom || frames.held && abs(y - (place ?? .infinity)) < 24)
        if !pinned { frames.held = false }
    }

    /// To the end, and once more when what just arrived has been laid out. A new answer longer than the view stops
    /// at its first line, with your message over it: you read down from there yourself.
    private func settle() {
        ConversationFeed.count("scroll.bottom")
        settleTask?.cancel()
        if let feed, QuietChat.unread(feed.rows, after: frames.read) != nil {
            // Once it's laid out: going to the end first would flash the end of the answer.
            settleTask = Task { @MainActor in
                if !Task.isCancelled { settleAtAnswer() }
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
                settleAtAnswer()
                settleTask = nil
            }
            return
        }
        frames.held = false
        position.scrollTo(edge: .bottom)
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
            position.scrollTo(edge: .bottom)
            settleTask = nil
        }
    }

    private func settleAtAnswer() {
        guard let place = answerPlace else { return }
        let end = max(0, lastOffset.content - lastOffset.container)
        frames.held = place < end - 1
        // Shorter than the view, it sits at the bottom, and place 0 would be higher up.
        if lastOffset.content <= lastOffset.container { position.scrollTo(edge: .bottom); return }
        let y = min(place, end)
        if abs(y - lastOffset.y) > 0.5 { position.scrollTo(y: y) }
    }

    /// Reads the next page when you're near an end of the window (or it doesn't fill the view).
    private func pageIfNeeded(_ feed: ConversationFeed) {
        let at = lastOffset
        guard at.content > 0 else { return }
        // Filling the view needs no room under the limit: no trim lets go of a turn this close.
        if feed.hasEarlier, at.content < at.container + 40 {
            Task { await feed.loadEarlier(trim: false) }
        } else if feed.hasEarlier, !at.atBottom, !frames.held, at.y < Self.pageMargin {
            // (Held at an answer, the end stays loaded: the page before can let it go.)
            Task { await feed.loadEarlier { nearTurns(feed) } }
        } else if !feed.following, at.y + at.container > at.content - Self.pageMargin {
            Task { await feed.loadLater { nearTurns(feed) } }
        }
    }

    private func backToLatest() {
        guard let feed else { return }
        Task {
            await feed.open()
            readAll()
            settle()
        }
    }

    /// What the scroll does at the edge of what's loaded.
    private func pageHint(_ text: String) -> some View {
        Text(text)
            .font(Theme.reader(12))
            .foregroundStyle(.look(Look.faint))
            .frame(maxWidth: .infinity)
    }

    private func turnView(_ row: QuietChat.Row, latest: Int?, agent: AgentSnapshot?, showsPrompt: Bool = true, linked: [LinkedAsk] = []) -> some View {
        let turn = row.turn
        // A message you just sent starts the live turn; until it's in Claude's files, the
        // last turn there is the previous one, which is done.
        let live = feed?.following == true && row.isCurrent(latest) && isWorking(agent) && waiting.allSatisfy(\.queued)
        // Focus off shows every step and diff, as the terminal does; on folds them all.
        let focus = model.isFocused(paneID)
        return TurnView(turn: turn, news: row.news, live: live,
                        focus: focus, workOpen: !focus != openWork.contains(turn.id), openTools: openTools,
                        toggleWork: { toggle(&openWork, turn.id) }, toggleTool: { toggle(&openTools, $0) },
                        showsPrompt: showsPrompt, isLast: row.last == latest, asks: row.last == latest && agent?.status == .waiting,
                        asksUnseen: row.last == latest && agent?.status == .waiting && agent?.ai != nil,
                        frames: frames, linked: linked, model: model)
            .equatable()
    }

    /// Turns grouped under the prompt they follow; turns before the first prompt have none.
    static func sections(_ rows: [QuietChat.Row]) -> [(id: Int, prompt: Conversation.Turn?, rows: [QuietChat.Row])] {
        var out: [(id: Int, prompt: Conversation.Turn?, rows: [QuietChat.Row])] = []
        for row in rows {
            if case .prompt = row.turn.kind {
                out.append((row.id, row.turn, [row]))
            } else if out.isEmpty {
                out.append((row.id, nil, [row]))
            } else {
                out[out.count - 1].rows.append(row)
            }
        }
        return out
    }

    private func toggle<T: Hashable>(_ set: inout Set<T>, _ value: T) {
        withAnimation(.snappy(duration: 0.2)) {
            if set.remove(value) == nil { set.insert(value) }
        }
    }

    // MARK: - Input

    /// Claude waits for something its box doesn't show here.
    private func waitingLine(_ agent: AgentSnapshot?) -> some View {
        let name = (agent?.ai ?? .claude).name
        return AskCard(question: agent?.waitingFor.map { agent?.ai == nil ? "\(name) is waiting for \($0)" : "\(name) asks: \($0)" } ?? "\(name) is asking you something") {
            Button("Answer in the terminal") { model.answerInTerminal(paneID) }.buttonStyle(.look(.main))
        }
    }

    /// Its question as the app's own, when it's simple enough; its other dialogs show as its terminal draws them.
    private var simpleAsk: ClaudeAsk? { dialog?.simpleAsk }

    /// Left for later, or taken up again.
    private func later(_ question: String) -> Binding<Bool> {
        Binding { model.putOff[paneID] == question } set: { model.putOff[paneID] = $0 ? question : nil }
    }
    /// What it asks before it starts: only its card's buttons answer that, never a key meant for the message field.
    private var asksToStart: Bool { dialog.map { $0.terms != nil || $0.trust != nil } ?? false }

    /// On something of yours. Updating itself counts as work elsewhere (its circle), but here its own box says
    /// so: there's nothing to stop, and your last message isn't being answered.
    private func isWorking(_ agent: AgentSnapshot?) -> Bool { agent?.status == .busy && dialog?.isUpdating != true }

    /// What it is, where its rows don't say.
    private static func heading(_ dialog: TerminalSession.OpenDialog) -> String? {
        dialog.isUpdating ? "\(dialog.ai.name) is updating" : dialog.isOther ? "\(dialog.ai.name) shows this" : nil
    }

    /// "Skip" or "Back" beside the answers, unless one of them says the same.
    private static func leave(_ dialog: TerminalSession.OpenDialog, _ ask: ClaudeAsk) -> KeyHint? {
        guard dialog.ai != .claude, let key = dialog.keys.first(where: \.leaves) else { return nil }
        return ask.options.contains { $0.label.lowercased().hasPrefix(key.label.lowercased()) } ? nil : key
    }

    private func press(_ key: KeyHint, _ dialog: TerminalSession.OpenDialog) {
        model.press(key, seen: dialog, in: paneID)
        focusRequest += 1
    }

    private func pick(_ option: DialogOption, from current: Int) {
        model.pickDialogOption(option, from: current, seen: simpleAsk, in: paneID)
        focusRequest += 1 // the field again, so typed keys still reach the dialog
    }

    /// A question you can answer in words: the field takes them, and only the keys that move or pick go to Claude.
    private var takesWords: Bool { simpleAsk?.takesWords == true }
    /// Another AI's answers to pick: in its terminal a letter can be one ("y" runs the command), so what you
    /// type stays in the field, as a message for once it's answered. Only the arrows, ⏎ and esc reach it.
    private var keepsLetters: Bool { takesWords || (dialog.map { $0.isUpdating || ($0.ai != .claude && ($0.ask != nil || $0.terms != nil)) } ?? false) }

    private var windowID: UUID? { model.layout.location(ofPane: paneID)?.windowID }

    /// The widest the conversation and the message field get: a comfortable line to read.
    static let column: CGFloat = 760

    private func inputBar(_ agent: AgentSnapshot?) -> some View {
        let busy = isWorking(agent)
        let offered = completions
        return VStack(alignment: .leading, spacing: 6) {
            if !offered.isEmpty {
                CompletionList(items: offered, selection: min(selection, offered.count - 1), pick: accept)
            }
            VStack(alignment: .leading, spacing: 8) {
                if !attachments.isEmpty {
                    AttachmentTray(files: $attachments, attach: attach)
                        .padding(.leading, 6)
                        .padding(.top, 4)
                }
                // One line: the text between the buttons. Longer: the text across the whole box, the buttons
                // on a row under it, until it's sent. The field itself never moves, so it keeps the keyboard.
                HStack(alignment: .bottom, spacing: 6) {
                    if !roomy { addMenu; askButton }
                    inputField(agent, busy: busy, offered: offered)
                        .padding(.vertical, Composer.inset(Self.inputFont))
                        .padding(.horizontal, roomy ? 6 : 0)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            // Only text that runs onto a second line opens the box up. Not an empty field: laid out
                            // before it had its width, it measured tall as the chat appeared, and the box grew a row
                            // of buttons with an animation that slid the whole conversation up. A draft you come
                            // back to is shown as it was, at once; only typing animates.
                            let line = NSLayoutManager().defaultLineHeight(for: Self.inputFont)
                            guard !roomy, !draft.isEmpty, height > line * 1.6 else { return }
                            if typedHere { withAnimation(.snappy(duration: 0.15)) { roomy = true } } else { roomy = true }
                        }
                    if !roomy { sendControls(busy: busy) }
                }
                if roomy {
                    HStack(spacing: 6) {
                        addMenu
                        askButton
                        Spacer(minLength: 0)
                        sendControls(busy: busy)
                    }
                }
            }
            .onChange(of: draft.isEmpty) { _, empty in if empty, roomy { withAnimation(.snappy(duration: 0.15)) { roomy = false } } }
            .onChange(of: draft) { _, new in if new != broughtBack { typedHere = true } }
            .padding(.leading, 10)
            .padding([.trailing, .vertical], 7)
            .modifier(ComposerBox())
            .overlay(RoundedRectangle(cornerRadius: Composer.radius, style: .continuous)
                .strokeBorder(.look(Look.text), lineWidth: 1.5).opacity(dropTargeted ? 1 : 0))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fieldWidth = $0 }
            .landmark(.message)
        }
        .contentShape(Rectangle())
        .onTapGesture { focusRequest += 1 }
    }

    private var addMenu: some View {
        AddMenu(model: model, room: AttachmentTray.limit - attachments.count, attach: attach, insert: insert) { command in
            // Not while it asks something: what's sent then is the answer.
            if question == nil, dialog == nil { deliver(command, []) } else { insert(command) }
        }
    }

    /// Who you can ask from here with @.
    private var targets: [LinkTarget] { model.linkTargets(from: paneID) }

    @ViewBuilder private var askButton: some View {
        if !targets.isEmpty {
            LookIcon("at", "Ask another AI", size: 14, lit: pickingAI) {
                pickingAI.toggle()
                selection = 0
                focusRequest += 1
            }
            .frame(height: Composer.row)
        }
    }

    private func insert(_ words: String) {
        draft += (draft.isEmpty || draft.last?.isWhitespace == true ? "" : " ") + words
        focusRequest += 1
    }

    @ViewBuilder private func sendControls(busy: Bool) -> some View {
        let written = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
        SessionMeter(paneID: paneID, model: model, short: fieldWidth <= 440)
        DictationButton { focusRequest += 1 }
        SendOrStop(stops: busy && !written, doing: feed?.conversation.turns.last?.doingNow ?? "\((model.agents[paneID]?.ai ?? .claude).name) is working") {
            if busy, !written { model.interrupt(pane: paneID) } else { submit() }
        }
    }

    private func inputField(_ agent: AgentSnapshot?, busy: Bool, offered: [Completion]) -> some View {
        TerminalInput(text: $draft, font: Self.inputFont, focusRequest: focusRequest,
                      onSubmit: submit,
                      onEscape: { if busy { model.interrupt(pane: paneID) } },
                      onKey: { handleKey($0, offered: offered) },
                      keyTarget: dialog == nil || keepsLetters || !dialogSeen || !draft.isEmpty ? nil : model.screen(of: paneID)?.view,
                      onDropFiles: { attach($0) },
                      composing: $composing, cleared: cleared)
            .opacity(dialog == nil || keepsLetters || !draft.isEmpty ? 1 : 0)
            .overlay(alignment: .topLeading) {
                if draft.isEmpty && !composing {
                    Group {
                        if takesWords {
                            Text(simpleAsk?.isPermission == true ? Composer.instead : "Type your answer")
                        } else if dialog?.isUpdating == true {
                            Text("A message waits until it has updated")
                        } else if keepsLetters {
                            Text("Pick an answer above. A message waits until then")
                        } else if dialog?.isOther == true {
                            Text("What you type goes to \(dialog?.ai.name ?? "")’s terminal")
                        } else if let dialog, dialog.ai != .claude {
                            Text("Type your answer. It goes to \(dialog.ai.name)’s question")
                        } else if dialog != nil {
                            Text("Pick above, or with ↑↓ and ⏎. esc closes")
                        } else if let suggestion, !busy {
                            Text(suggestion) + Text("   ⇥ to use").foregroundStyle(.look(Look.quiet))
                        } else {
                            let name = (agent?.ai ?? .claude).name
                            Text(question != nil ? "Type your answer" : busy ? "Add to the queue"
                                 : feed?.conversation.turns.isEmpty == false ? "Reply to \(name)" + (targets.isEmpty || fieldWidth < 440 ? "" : ", or @ to ask another AI") : "Ask, or give \(name) a job")
                        }
                    }
                    .font(Font(Self.inputFont))
                    .foregroundStyle(.look(Look.faint))
                    .lineLimit(1)
                    .padding(.leading, 2) // after the cursor
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if draft.isEmpty, !composing, dialog == nil, let cleared {
                    UndoDelete(text: cleared) { draft = cleared; focusRequest += 1 }
                }
            }
            .onChange(of: draft) { _, new in
                selection = 0
                pickingAI = false
                if new.contains("@"), fileList == nil, let cwd = agent?.cwd { loadFiles(cwd) }
            }
            .help("⏎ sends, ⌥⏎ adds a line, / for commands, @ for files\(targets.isEmpty ? "" : " or another AI")")
    }

    /// The field's font, zoomed with the chat.
    static var inputFont: NSFont {
        .systemFont(ofSize: 14 * ReaderZoom.shared.scale)
    }

    /// Two of these share a chat: this one and the one under (or behind) a web page. Whichever comes into
    /// view takes up what was written, or sent, in the other.
    private func takeUpDraft() {
        let saved = model.readerDrafts[paneID] ?? ReaderDraft()
        broughtBack = saved.text
        draft = saved.text
        cleared = saved.memory.cleared
        attachments = saved.files
        pending = saved.pending
        if model.takenBack.remove(paneID) != nil, let feed { Task { await feed.takeBackLast() } }
    }

    /// The window shows only the page.
    private var isBehindPage: Bool { model.layout.location(ofPane: paneID).map { model.view(of: $0.windowID) == .web } ?? false }

    /// The chat is what you're using. It never takes the keyboard from a page, or from behind one.
    private var mayTakeKeyboard: Bool {
        guard !isBehindPage, let windowID else { return false }
        return model.stage(windowID).chatInUse && !model.pageHasKeyboard(in: windowID)
    }

    /// Claude's screen, read while this is up: its box, its spinner, and how its turns end.
    private func followDialog() async {
        while !Task.isCancelled {
            let waiting = model.agents[paneID]?.status == .waiting
            let session = model.agents[paneID] == nil ? nil : model.screen(of: paneID)
            let d = model.dialogsInGodMode ? session?.openDialog(waiting: waiting) : nil
            if feed?.conversation.turns.isEmpty != false {
                let why = EmptyChat.of(model.agents[paneID], asks: d != nil, fieldUp: session?.showsField == true)
                if why != emptyWhy { emptyWhy = why }
            }
            let s = d == nil && isUnanswered ? session?.lastSaid(to: lastSent, before: alreadySaid) : nil
            if s != said { said = s }
            if d != dialog {
                // Not from a page you're typing in: your next Return would answer for you.
                if dialog == nil, d != nil, mayTakeKeyboard { focusRequest += 1 }
                if dialog == nil { dialogSince = Date(); midMessage = !draft.isEmpty }
                if d == nil { midMessage = false }
                dialog = d
            }
            let seen = dialog != nil && Date().timeIntervalSince(dialogSince) > 0.8
            if seen != dialogSeen { dialogSeen = seen }
            // The spinner row blinks out between frames and redraws: hold the word a
            // moment, so the line doesn't come and go.
            let a = model.agents[paneID] != nil ? model.screen(of: paneID)?.claudeActivity() : nil
            if a != nil { activitySeen.date = Date() }
            if a != activity, a != nil || Date().timeIntervalSince(activitySeen.date) > 2 {
                if activity == nil { activitySince = Date() }
                activity = a
            }
            if !pending.isEmpty { dropDelivered() }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    /// What the conversation has, near its end.
    private var alreadySaid: [String] {
        (feed?.conversation.turns.suffix(3) ?? []).flatMap { $0.steps.compactMap { if case .text(let text) = $0 { text } else { nil } } }
    }

    /// Your last message, in the conversation or on its way there.
    private var lastSent: String? {
        if let sent = waiting.last { return sent.text }
        guard case .prompt(let text)? = feed?.conversation.turns.last?.kind else { return nil }
        return text
    }

    /// You wrote, the AI has stopped, and the conversation shows nothing for it: whatever it had to say is only
    /// in its terminal (a limit reached, a command's result, an error its file leaves out).
    private var isUnanswered: Bool {
        guard let agent = model.agents[paneID], agent.status == .idle, activity == nil, feed?.following != false,
              Date().timeIntervalSince(activitySeen.date) > 5, !model.isHolding(paneID) else { return false }
        // Sent, and not in its file.
        if let sent = waiting.last { return Date().timeIntervalSince(sent.at) > 8 }
        // In its file, with nothing under it.
        guard let last = feed?.conversation.turns.last, case .prompt = last.kind, last.steps.isEmpty,
              let asked = last.startedAt, asked > (agent.startedAt ?? .distantFuture) else { return false }
        return Date().timeIntervalSince(asked) > 8
    }

    private func attach(_ urls: [URL]) {
        guard let new = AttachmentTray.new(urls, beside: attachments) else { return }
        withAnimation(.snappy(duration: 0.2)) { attachments += new }
        focusRequest += 1
    }

    // MARK: - Completion

    /// What to offer for the draft: commands while it's a lone "/word", files for a trailing "@word".
    private var completions: [Completion] {
        if pickingAI { return offers("") }
        guard draft != dismissedFor else { return [] }
        // Its commands are its terminal's.
        if cloud != nil, draft.hasPrefix("/") { return [] }
        if draft.hasPrefix("/"), !draft.contains(" "), !draft.contains("\n") {
            return SlashCommands.matching(String(draft.dropFirst()), in: commandList)
        }
        if draft.hasPrefix("/") {
            let choices = SlashCommands.argumentChoices(for: draft)
            if !choices.isEmpty { return choices }
        }
        if let token = lastToken, token.hasPrefix("@") {
            // At the start of a message, who it's for comes before the files.
            let who = token.count == draft.count && dialog == nil ? offers(String(token.dropFirst())) : []
            return who + FileIndex.matching(String(token.dropFirst()), in: fileList ?? [])
        }
        return []
    }

    /// The AIs to ask whose name starts like this.
    private func offers(_ typed: String) -> [Completion] {
        targets.filter { typed.isEmpty || $0.name.lowercased().hasPrefix(typed.lowercased()) }
            .map { Completion(insert: "@" + $0.name, detail: $0.pane == nil ? "in a new chat" : $0.title, ai: $0.ai) }
    }

    private var lastToken: Substring? {
        guard let last = draft.last, !last.isWhitespace else { return nil }
        return draft.split(whereSeparator: \.isWhitespace).last
    }

    /// Arrows move through the list; ⇥ takes the highlighted entry, ⏎ takes and sends a
    /// command; esc closes it.
    /// With an empty draft, ⇥ or → takes Claude's suggestion.
    private func handleKey(_ key: InputKey, offered: [Completion]) -> Bool {
        if keepsLetters, !dialogSeen, key == .enter { return true }
        if keepsLetters, draft.isEmpty, let view = model.screen(of: paneID)?.view {
            if asksToStart { return true }
            if let ask = simpleAsk, ask.picksSeveral, key == .enter { model.sendTicked(ask, in: paneID); return true }
            // Asked while it works, Esc would stop the work: it leaves only the question.
            if key == .escape, let dialog, let skip = dialog.keys.first(where: { $0.leaves && $0.label == "Skip" }) { press(skip, dialog); return true }
            // Nothing to move through: the arrows would bring back an older message of yours.
            if simpleAsk?.wordsOnly == true, key != .escape { return true }
            if simpleAsk?.isKeyed == true { return true } // a click answers it: Return alone would trust a folder
            let sent: [InputKey: String] = [.up: "\u{1B}[A", .down: "\u{1B}[B", .enter: "\r", .escape: "\u{1B}"]
            if let code = sent[key] { view.send(txt: code); return true }
        }
        if !offered.isEmpty {
            switch key {
            case .up: selection = (selection - 1 + offered.count) % offered.count; return true
            case .down: selection = (selection + 1) % offered.count; return true
            case .tab: accept(offered[min(selection, offered.count - 1)]); return true
            case .enter:
                // ⏎ on a command runs it, as in Claude Code; on a file it only inserts it.
                let pick = offered[min(selection, offered.count - 1)]
                accept(pick)
                if pick.insert.hasPrefix("/") { submit() }
                return true
            case .escape: if pickingAI { pickingAI = false } else { dismissedFor = draft }; return true
            case .right: return false
            }
        }
        if draft.isEmpty, let suggestion, key == .tab || key == .right {
            draft = suggestion
            return true
        }
        return false
    }

    private func accept(_ completion: Completion) {
        if pickingAI {
            pickingAI = false
            draft = completion.insert + " " + draft
        } else if draft.hasPrefix("/"), !draft.contains(" ") || completion.insert.contains(" ") {
            draft = completion.insert + (completion.insert.contains(" ") ? "" : " ")
        } else if let token = lastToken {
            draft = String(draft.dropLast(token.count)) + completion.insert + " "
        }
        focusRequest += 1
    }

    private func loadFiles(_ cwd: String) {
        fileList = []
        Task {
            let files = await Task.detached(priority: .userInitiated) { FileIndex.files(in: cwd) }.value
            fileList = files
        }
    }

    /// The end of the conversation: your just-sent message (dimmed until Claude's files have it), the ones queued
    /// while it works, then what it's doing. When the turn ends that line becomes "Took 43 s", in the same spot.
    @ViewBuilder private func pendingArea(_ agent: AgentSnapshot?) -> some View {
        let unsent = model.unsent[paneID] ?? []
        let shown = waiting.filter { message in !unsent.contains { $0.hasPrefix(message.text) } }
        let sent = shown.filter { !$0.queued }
        let queued = shown.filter(\.queued)
        // Claude's screen is ahead of its files; but once the last turn has ended (and no
        // new message waits), how long it took has taken this one's place.
        let last = feed?.rows.last?.turn
        let ended = sent.isEmpty && last?.duration != nil && agent?.status != .busy
        ForEach(sent) { MessageBubble(text: $0.text, files: $0.files, startedAt: $0.at, dimmed: true) }
        if isWorking(agent) || (activity != nil && !ended) {
            DoingLine(doing: (sent.isEmpty ? last?.doingNow : nil) ?? Self.words(ofSpinner: activity) ?? "Thinking",
                      since: (sent.isEmpty ? last?.startedAt : nil) ?? sent.last?.at ?? activitySince)
        }
        if !queued.isEmpty { QueuedMessages(messages: queued) }
        ForEach(Array(unsent.enumerated()), id: \.offset) { _, text in
            let mine = pending.last { text.hasPrefix($0.text) }
            VStack(alignment: .trailing, spacing: 6) {
                MessageBubble(text: mine?.text ?? ChatLink.read(text).text, files: mine?.files ?? [], startedAt: mine?.at, dimmed: false)
                if let cloud, let why = CloudChats.shared.trouble(cloud), text == unsent.first {
                    Text(why).font(Theme.reader(13)).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.trailing).frame(maxWidth: 460, alignment: .trailing)
                }
                HStack(spacing: 12) {
                    Label("Not sent", systemImage: "exclamationmark.circle").foregroundStyle(.look(Look.danger))
                    LookLink("Send again", font: Theme.reader(13)) { model.retry(text, in: paneID) }
                    LookLink("Edit", font: Theme.reader(13)) { model.retry(text, in: paneID, edit: true) }
                }
                .font(Theme.reader(13))
            }
        }
    }

    /// What its app says it's doing, when that's more than one of its made-up words ("Cogitating…").
    private static func words(ofSpinner line: String?) -> String? {
        guard let words = line?.trimmingCharacters(in: CharacterSet(charactersIn: ".… ")), words.contains(" ") else { return nil }
        return words
    }

    /// Drops pending messages the conversation now shows (or that are long gone).
    private func dropDelivered() {
        let kept = waiting
        if kept != pending { pending = kept }
    }

    /// Sent messages Claude's files don't show yet. Worked out as the view draws, so the
    /// grey card and the real one swap in the same frame, not a beat apart.
    private var waiting: [PendingMessage] {
        guard !pending.isEmpty else { return [] }
        guard feed?.following != false else { return pending } // reading back: its end isn't here
        let recent = (feed?.conversation.turns.suffix(8) ?? []).flatMap { turn -> [(String, Date?)] in
            var texts = turn.messages.map { ($0, Date?.none) }
            if case .prompt(let p) = turn.kind { texts.append((p, turn.startedAt)) }
            return texts
        }
        let over = [.idle, nil].contains(model.agents[paneID]?.status) && !model.isHolding(paneID)
        return pending.filter { message in
            // Never seen in the conversation, and nothing left it could be waiting for.
            if over, Date().timeIntervalSince(message.at) > 600 { return false }
            // Files alone: Claude writes them down as "[Image #1]", or lists them.
            let key = message.text.isEmpty ? (message.files.isEmpty ? "" : "[Image") : String(message.text.prefix(200))
            return !recent.contains { text, at in
                (at.map { $0 >= message.at.addingTimeInterval(-5) } ?? true) && text.contains(key)
            }
        }
    }

    /// A question this Claude asks in the browser: what you type answers it.
    private var question: BrowserQuestion? { AtlastHost.questions.first { $0.chat == paneID && !$0.permission } }

    /// The chat runs on its AI's own computers.
    private var cloud: CloudChat? { model.cloud(paneID) }

    private func submit() {
        if let cloud, let no = CloudChats.shared.refuses(attachments, cloud) { refused = no; return }
        if let question, attachments.isEmpty, case let words = draft.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty {
            question.reply(words)
            emptyField()
            return
        }
        if let ask = simpleAsk, ask.takesWords, !midMessage {
            let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty || !attachments.isEmpty else { return }
            model.reply(words, attaching: attachments, to: ask, in: paneID)
            emptyField()
            attachments = []
            return
        }
        // Over its box as it draws it, too: the message waits until that's answered. Send did nothing there, and had
        // to be pressed again once the box was gone.
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        // "@Codex …" goes to that one's chat, not to this one's AI.
        let targets = targets
        if let to = ChatLink.addressed(text, among: targets.map(\.name)), let target = targets.first(where: { $0.name == to.name }) {
            guard !to.message.isEmpty || !attachments.isEmpty else { focusRequest += 1; return }
            model.ask(target, to.message, attaching: attachments, from: paneID)
            emptyField()
            attachments = []
            if feed?.following == false { backToLatest() } else { readAll(); settle() }
            return
        }
        deliver(text, attachments)
        emptyField()
        attachments = []
    }

    /// It went: nothing to bring back.
    private func emptyField() {
        model.sentDraft(in: paneID)
        draft = ""
        cleared = nil
    }

    private func deliver(_ text: String, _ files: [URL]) {
        if !text.hasPrefix("/") {
            let busy = model.agents[paneID]?.status == .busy || activity != nil || dialog != nil
            pending.append(PendingMessage(text: text, at: Date(), queued: busy, files: files))
        }
        if feed?.following == false {
            backToLatest()
        } else {
            readAll()
            settle()
        }
        model.sendFromReader(text, attaching: files, toPane: paneID)
    }
}

@Observable
final class AwayFlag {
    var on = false
    /// What it becomes once this update is over. Two changes in one update (the chat grows, then scrolls to
    /// its end) left the first one standing: the button showed at the end of the chat.
    @ObservationIgnored var next = false
}

/// Back to the end of the conversation, while you're scrolled up.
private struct DownButton: View {
    let flag: AwayFlag
    let action: () -> Void

    var body: some View {
        if flag.on {
            Button(action: action) {
                Image(systemName: "arrow.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(.look(Look.text))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 10, y: 4))
                    .overlay(Circle().strokeBorder(.look(Look.fieldEdge)))
                    .contentShape(Circle())
            }
            .buttonStyle(.pointer)
            .help("Back to the latest message")
            .transition(.opacity)
        }
    }
}

enum StickySectionStyle {
    /// Around the message, where it covers what scrolls under it.
    static let margin: CGFloat = 6
    /// Not one shown whole: it would cover what follows, and its own end could never be scrolled to.
    static func sticks(_ height: CGFloat, in view: CGFloat) -> Bool { height <= max(180, view * 0.4) }
}

/// A message and what followed it. The message sticks to the top of the list while its
/// rows scroll past, and the next section pushes it away. It's only drawn further down, so
/// scrolling changes no layout.
private struct StickySection<Card: View, Rows: View>: View {
    /// The message's own size.
    let measured: (CGSize) -> Void
    @ViewBuilder let card: Card
    @ViewBuilder let rows: Rows
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: ReaderStyle.gap) {
            card
                .onGeometryChange(for: CGSize.self) { $0.size } action: { [measured] in measured($0) }
                .padding(.vertical, StickySectionStyle.margin)
                .background(.look(Look.card))
                // What scrolls under it fades out instead of being cut. At rest this lies in the gap below it.
                .background(alignment: .bottom) {
                    LinearGradient(colors: [.look(Look.card), .look(Look.card).opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 14).offset(y: 14).allowsHitTesting(false)
                }
                .visualEffect { [height] content, proxy in
                    let view = proxy.bounds(of: .scrollView)?.height ?? .infinity
                    let scrolledPast = StickySectionStyle.sticks(proxy.size.height - 2 * StickySectionStyle.margin, in: view) ? -proxy.frame(in: .scrollView).minY : 0
                    return content.offset(y: min(max(0, scrolledPast), max(0, height - proxy.size.height)))
                }
                .zIndex(1)
                .padding(.vertical, -StickySectionStyle.margin)
            rows
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }
}

/// An AI's open dialog (a picker, a panel, a question, a permission prompt, or whatever else its terminal
/// shows in place of its message field), drawn as its terminal shows it, with its colors. Its numbered options
/// take a click, and the keys it names have a button; the message field below sends it your keys.
private struct DialogBox: View {
    let dialog: TerminalSession.OpenDialog
    /// What this is, where the rows don't say.
    var heading: String?
    /// It waits for you.
    var asks = true
    let press: (KeyHint) -> Void
    /// An option clicked: its number, and the number Claude has selected now.
    let pick: (DialogOption, Int) -> Void
    @State private var hovered: Int?

    var body: some View {
        let rows = dialog.rows
        let options = asks ? DialogOption.parse(dialog.text, by: dialog.ai) : rows.map { _ in nil }
        // With answers to click, only the key that leaves them needs a button.
        let keys = options.contains { $0 != nil } ? dialog.keys.filter(\.leaves) : dialog.keys
        let current = options.compactMap { $0 }.first(where: \.selected)?.number
        VStack(alignment: .leading, spacing: 0) {
            if let heading {
                Text(heading).font(Look.readingStrong).foregroundStyle(.look(Look.text)).padding(.leading, 50).padding(.trailing, 16).padding(.top, 17)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        let plain = String(row.characters).trimmingCharacters(in: .whitespaces)
                        let text = Text(row.characters.isEmpty ? " " : row)
                            .lineLimit(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if plain.count > 10, plain.allSatisfy({ "─╌▔".contains($0) }) {
                            Rectangle().fill(.look(Look.hairline)).frame(height: 1).padding(.vertical, 7)
                        } else if AIScreen.isDrawing(plain) {
                            EmptyView() // a logo, the edge of a box
                        } else if plain.isEmpty, i == 0 || dialog.text[i - 1].allSatisfy(\.isWhitespace) {
                            EmptyView() // one empty row says as much as ten
                        } else if let option = options[i], let current {
                            Button { pick(option, current) } label: {
                                text
                                    .background(
                                        RoundedRectangle(cornerRadius: Look.small)
                                            .fill(.look(Look.on).opacity(hovered == option.number ? 1 : 0))
                                            .padding(.horizontal, -6)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.pointer)
                            .onHover { hovered = $0 ? option.number : (hovered == option.number ? nil : hovered) }
                            .help(option.submits ? "Pick \(option.number)" : "Go to \(option.number), then type your answer")
                        } else {
                            text
                        }
                    }
                }
                .font(Theme.reader(12))
                .foregroundStyle(.look(Look.text))
                .padding(.top, heading == nil ? 18 : 8)
                .padding(.bottom, 14)
                .padding(.leading, 50)
                .padding(.trailing, 16)
            }
            .defaultScrollAnchor(.bottom)
            .frame(maxHeight: 440)
            .fixedSize(horizontal: false, vertical: true)
            if !keys.isEmpty, dialog.ai != .claude || dialog.isOther {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    ForEach(keys, id: \.key) { key in
                        Button(key.label) { press(key) }.buttonStyle(.look(key.leaves ? .plain : .main))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(asks ? Look.needsBox : Look.raised)))
        .overlay(alignment: .topLeading) {
            VoiceRing(mode: asks ? .needsYou : dialog.isUpdating ? .loading : .quiet).frame(width: 22, height: 22).padding(.leading, 16).padding(.top, 16)
        }
    }
}

/// The completion list above the message field, like Claude Code's own.
private struct CompletionList: View {
    let items: [Completion]
    let selection: Int
    let pick: (Completion) -> Void

    /// Rows shown before the list scrolls.
    static let visibleRows = 9
    private var rowHeight: CGFloat { (Look.target * ReaderZoom.shared.scale).rounded() }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                rows
            }
            .scrollIndicators(.automatic)
            .frame(height: CGFloat(min(items.count, Self.visibleRows)) * rowHeight + 12)
            .background(RoundedRectangle(cornerRadius: Look.menu, style: .continuous).fill(.look(Look.raised)))
            .clipShape(RoundedRectangle(cornerRadius: Look.menu, style: .continuous))
            .onChange(of: selection) { _, i in
                if items.indices.contains(i) { proxy.scrollTo(items[i].id) }
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                Button { pick(item) } label: {
                    HStack(spacing: 14) {
                        if let ai = item.ai { AIBadge(ai: ai, size: 14).padding(.trailing, -4) }
                        Text(item.insert)
                            .fontWeight(i == selection ? .semibold : .regular).foregroundStyle(.look(Look.text))
                            .lineLimit(1).truncationMode(.middle)
                        if let detail = item.detail {
                            Text(detail).foregroundStyle(.look(i == selection ? Look.muted : Look.faint)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .font(Theme.reader(13))
                    .padding(.horizontal, 10)
                    .frame(height: rowHeight)
                    .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(i == selection ? 1 : 0))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pointer)
            }
        }
        .padding(6)
    }
}

/// Files waiting to go with the next message: a preview each (× to remove), then a
/// dashed tile to add more, saying how many still fit.
struct AttachmentTray: View {
    @Binding var files: [URL]
    let attach: ([URL]) -> Void

    private static let tile: CGFloat = 64
    /// Claude Code takes a handful of images or files per message.
    static let limit = 5

    /// The files among `urls` that can go with the message too, as many as still fit; nil for none (it beeps when full).
    static func new(_ urls: [URL], beside files: [URL]) -> [URL]? {
        guard files.count < limit else { NSSound.beep(); return nil }
        let new = urls.filter { $0.isFileURL && !files.contains($0) }.prefix(limit - files.count)
        return new.isEmpty ? nil : Array(new)
    }

    static func choose(_ room: Int) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Attach up to \(room) more"
        panel.prompt = "Attach"
        return panel.runModal() == .OK ? panel.urls : []
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(files, id: \.self) { url in
                    VStack(spacing: 4) {
                        FileThumbnail(url: url, maxSize: CGSize(width: Self.tile, height: Self.tile))
                            .frame(width: Self.tile, height: Self.tile)
                            .background(.look(Look.raised))
                            .clipShape(RoundedRectangle(cornerRadius: Look.small, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.hairline)))
                            .overlay(alignment: .topTrailing) {
                                Button { withAnimation(.snappy(duration: 0.2)) { files.removeAll { $0 == url } } } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(Theme.reader(15))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(Color.white, Color.black.opacity(0.75))
                                }
                                .buttonStyle(.pointer)
                                .offset(x: 5, y: -5)
                                .help("Remove")
                            }
                        Text(url.lastPathComponent)
                            .font(Theme.reader(12))
                            .foregroundStyle(.look(Look.muted))
                            .lineLimit(1).truncationMode(.middle)
                            .frame(width: Self.tile)
                    }
                    .help(url.path)
                    .transition(.scale.combined(with: .opacity))
                }
                if files.count < Self.limit {
                    Button { attach(Self.choose(Self.limit - files.count)) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "plus").font(Theme.reader(15, .medium))
                            Text("\(Self.limit - files.count) more").font(Theme.reader(12))
                        }
                        .foregroundStyle(.look(Look.muted))
                        .frame(width: Self.tile, height: Self.tile)
                        .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
                            .strokeBorder(.look(Look.fieldEdge), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pointer)
                    .help("Choose files in Finder")
                }
            }
            .padding(.top, 6)
            .padding(.trailing, 6)
        }
    }
}

/// Notes where a section of the list is, from the top of what's on screen (see `ReaderView.nearTurns`).
private struct Placed: ViewModifier {
    let box: ReaderView.FrameBox
    let first: Int
    let last: Int

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { [box, first, last] rect in
                box.sections[first] = (last, rect.minY, rect.maxY)
            }
            .onDisappear { [box, first] in box.sections[first] = nil }
    }
}
