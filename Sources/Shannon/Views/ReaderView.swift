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
    /// The one shown under a web page, not the chat the page covers.
    var onPage = false

    @State private var feed: ConversationFeed?
    @State private var draft = ""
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
    }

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
                .onChange(of: model.draftsGivenBack) { if !isBehindPage { takeUpDraft() } }
            VStack(spacing: 8) {
                if let windowID { AttentionLine(windowID: windowID, model: model, place: .chat, pane: paneID) }
                if let dialog, let ask = simpleAsk {
                    if ask.isPermission, ask.runs { CommandBox(ask: ask) { pick($0, from: ask.current) } }
                    else { ChoiceBox(ask: ask, leave: Self.leave(dialog, ask), press: { press($0, dialog) }) { pick($0, from: ask.current) } }
                } else if let dialog {
                    DialogBox(dialog: dialog, heading: Self.heading(dialog), asks: !dialog.isUpdating, press: { press($0, dialog) }) { option, current in pick(option, from: current) }
                } else if agent?.status == .waiting {
                    waitingLine(agent)
                } else if let said {
                    DialogBox(dialog: said, heading: "\(said.ai.name) says", asks: false, press: { _ in }) { _, _ in }
                }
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
            run: { [model, paneID] in model.runForClaude($0, from: paneID, takeKeyboard: $1) },
            runState: { [model, paneID] in model.commandRuns[AppModel.runKey($0, claudePane: paneID)] },
            reportNow: { [model, paneID] in model.reportRunNow($0, claudePane: paneID) },
            openFile: { [model, paneID] in model.openFile($0, from: paneID) },
            openOutside: { [model, paneID] in model.openFile($0, from: paneID, outside: true) },
            fileAction: { [model, paneID] in model.openFile($0, from: paneID, as: $1) },
            folder: agent?.cwd,
            project: agent?.cwd.flatMap { PullRequestDesk.shared.project(at: $0)?.root },
            agent: { [model, paneID] id in
                guard let agent = model.agents[paneID], let path = agent.transcriptPath, let found = agent.usage?.subagents.first(where: { $0.id == id }) else { return nil }
                return (found, path)
            },
            showChange: { [model, paneID] in await model.showChange($0, from: paneID) }))
        .environment(\.openURL, WebBrowser.action)
        .task(id: model.debugTranscript ?? agent?.transcriptPath) {
            guard let path = model.debugTranscript ?? agent?.transcriptPath else { feed = nil; return }
            let f = model.conversationFeed(path)
            feed = f
            // Back to the place you'd scrolled up to in this conversation, else its end.
            let place = model.readerPlaces[paneID].flatMap { $0.path == path ? $0 : nil }
            lastOffset.tracking = false
            await f.open(keepPlace: place != nil)
            if let place {
                pinned = false
                position.scrollTo(y: place.y)
                try? await Task.sleep(for: .milliseconds(80))
                position.scrollTo(y: place.y)
            } else {
                pinned = true
                settleAtBottom()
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
                attachments = saved.files
                pending = saved.pending
            }
        }
        .onChange(of: draft) { _, text in
            if text.isEmpty { midMessage = false }
            model.readerDrafts[paneID, default: ReaderDraft()].text = text
        }
        .onChange(of: attachments) { _, files in model.readerDrafts[paneID, default: ReaderDraft()].files = files }
        .onChange(of: model.debugScroll?.id) { _, _ in // debug only: `readerScroll`
            guard let to = model.debugScroll?.to else { return }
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
            if reading, pinned { settleAtBottom() }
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
                let s = idle ? model.sessions.existing(paneID)?.promptSuggestion().flatMap { $0.contains(where: \.isLetter) ? $0 : nil } : nil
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
                        if feed.hasEarlier { pageHint("Scroll up for earlier messages") }
                        let (visible, noticeRows) = Self.groupNotices(turns)
                        // Each of your messages heads its section and sticks to the top while
                        // you scroll through what followed; the next one pushes it away.
                        ForEach(Self.sections(visible), id: \.id) { section in
                            if let prompt = section.prompt, case .prompt(let text) = prompt.kind {
                                StickySection {
                                    MessageBubble(turn: prompt, text: text)
                                } rows: {
                                    ForEach(section.turns) { turn in
                                        // A just-started turn has nothing under its message yet: no row,
                                        // so no gap that would push what follows down a beat.
                                        if turn.id != prompt.id || !turn.steps.isEmpty || turn.duration != nil {
                                            turnView(turn, notices: noticeRows[turn.id], turns: turns, agent: agent,
                                                     showsPrompt: turn.id != prompt.id)
                                        }
                                    }
                                }
                                .modifier(Placed(box: frames, first: section.id, last: section.turns.last?.id ?? section.id))
                            } else {
                                ForEach(section.turns) { turn in
                                    turnView(turn, notices: noticeRows[turn.id], turns: turns, agent: agent)
                                        .modifier(Placed(box: frames, first: turn.id, last: turn.id))
                                }
                            }
                        }
                        if feed.following {
                            // What works beside the chat: each of it, or a line for all when you hid them.
                            if model.showAgentStrip, AgentsCard.shows(agent) {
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
                            pinned = true
                            settleAtBottom()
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
                        model.readerPlaces[paneID] = (new.atBottom || pinned) && feed.following ? nil : ReaderPlace(path: feed.path, y: new.offset)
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
                        ConversationFeed.count("scroll.container")
                        let y = max(0, new.offset + old.container - new.container)
                        Task { @MainActor in position.scrollTo(y: y) }
                        if abs(new.container - old.container) > 2 { settleAfterResize() }
                    }
                    // Narrower or wider, every row wraps anew.
                    if new.width != old.width, pinned, !userScrolling { settleAfterResize() }
                    Task { @MainActor in pageIfNeeded(feed) }
                }
                // New content (a turn, Claude's answer growing, the spinner line, a sent
                // message): to the end, while pinned.
                .onChange(of: contentKey(agent)) { _, _ in ConversationFeed.count("contentKey"); if pinned, feed.following, !userScrolling { settleAtBottom() } }
                // Only your own scrolling pins or unpins: scrolling up to read unpins, back at
                // the end pins again.
                .onScrollPhaseChange { old, phase in
                    userScrolling = phase == .interacting || phase == .decelerating
                    if userScrolling { settleTask?.cancel(); settleTask = nil }
                    if old == .interacting || old == .decelerating, phase == .idle {
                        pinned = lastOffset.atBottom && feed.following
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
        if waiting.isEmpty {
            VStack(spacing: 14) {
                if why == .new {
                    blank(.quiet, title: "What are we doing?", agent?.ai == nil
                        ? "Ask a question or give Claude a job. It can use the page beside this chat." : "Ask \(agent?.ai?.name ?? "") a question, or give it a job.")
                } else { blank(why.isBusy ? .loading : .quiet, words) }
                notes(agent).padding(.horizontal, 20).padding(.bottom, 20).frame(maxWidth: Self.column)
            }
        } else {
            // Your first message, before the conversation has it: where it will be then.
            ScrollView {
                VStack(alignment: .leading, spacing: ReaderStyle.gap) {
                    if why != .new { Text(words).font(Theme.reader(13)).foregroundStyle(.look(Look.muted)) }
                    notes(agent)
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

    /// Changes when what the conversation shows grows or shrinks: turns, the last turn's
    /// steps and answer, messages waiting, Claude's spinner, the cards at its end.
    private func contentKey(_ agent: AgentSnapshot?) -> String {
        let last = feed?.conversation.turns.last
        let answer = last?.answer.reduce(0) { $0 + $1.count } ?? 0
        let results = last?.steps.reduce(0) { if case .tool(let call) = $1, call.result != nil { $0 + 1 } else { $0 } } ?? 0
        return "\(feed?.conversation.turns.count ?? 0)/\(last?.steps.count ?? 0)/\(results)/\(answer)/\(last?.duration != nil)"
            + "/\(waiting.count)/\(activity != nil)/\(agent?.status.rawValue ?? "")"
            // The cards under it: agents and commands at work, Claude's web tabs.
            + "/\(model.showAgentStrip && AgentsCard.shows(agent) ? Helper.all(of: agent).count : 0)/\(windowID.map { model.atlast($0).usesTabs(chat: paneID) } ?? false)"
    }

    /// Once the new size has settled, to the very end: rows that came into view were only estimated until
    /// now. Not in the same update as the move by y above, which it would cancel.
    private func settleAfterResize() {
        settleTask?.cancel()
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled || !pinned { return }
            settleAtBottom()
        }
    }

    /// To the end, and once more when what just arrived has been laid out.
    private func settleAtBottom() {
        ConversationFeed.count("scroll.bottom")
        settleTask?.cancel()
        position.scrollTo(edge: .bottom)
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
            position.scrollTo(edge: .bottom)
            settleTask = nil
        }
    }

    /// Reads the next page when you're near an end of the window (or it doesn't fill the view).
    private func pageIfNeeded(_ feed: ConversationFeed) {
        let at = lastOffset
        guard at.content > 0 else { return }
        // Filling the view needs no room under the limit: no trim lets go of a turn this close.
        if feed.hasEarlier, at.content < at.container + 40 {
            Task { await feed.loadEarlier(trim: false) }
        } else if feed.hasEarlier, !at.atBottom, at.y < Self.pageMargin {
            Task { await feed.loadEarlier { nearTurns(feed) } }
        } else if !feed.following, at.y + at.container > at.content - Self.pageMargin {
            Task { await feed.loadLater { nearTurns(feed) } }
        }
    }

    private func backToLatest() {
        guard let feed else { return }
        Task {
            await feed.open()
            pinned = true
            settleAtBottom()
        }
    }

    /// What the scroll does at the edge of what's loaded.
    private func pageHint(_ text: String) -> some View {
        Text(text)
            .font(Theme.reader(12))
            .foregroundStyle(.look(Look.faint))
            .frame(maxWidth: .infinity)
    }

    /// Back-to-back "agent finished" notices read as one row: the first notice turn
    /// carries every text (the others show no header, or vanish when Claude said nothing).
    static func groupNotices(_ turns: [Conversation.Turn]) -> ([Conversation.Turn], [Int: [String]]) {
        var rows: [Int: [String]] = [:]
        var visible: [Conversation.Turn] = []
        var i = 0
        while i < turns.count {
            guard case .notice = turns[i].kind else { visible.append(turns[i]); i += 1; continue }
            var texts: [String] = []
            var j = i
            while j < turns.count, case .notice(let text) = turns[j].kind {
                texts.append(text)
                if j == i || !turns[j].steps.isEmpty {
                    visible.append(turns[j])
                    rows[turns[j].id] = j == i ? texts : []
                }
                j += 1
            }
            rows[turns[i].id] = texts
            i = j
        }
        return (visible, rows)
    }

    private func turnView(_ turn: Conversation.Turn, notices: [String]?, turns: [Conversation.Turn],
                          agent: AgentSnapshot?, showsPrompt: Bool = true) -> some View {
        // A message you just sent starts the live turn; until it's in Claude's files, the
        // last turn there is the previous one, which is done.
        let live = feed?.following == true && turn.id == turns.last?.id && isWorking(agent) && waiting.allSatisfy(\.queued)
        // Focus off shows every step and diff, as the terminal does; on folds them all.
        let focus = model.isFocused(paneID)
        return TurnView(turn: turn, notices: notices, live: live,
                        focus: focus, workOpen: !focus != openWork.contains(turn.id), openTools: openTools,
                        toggleWork: { toggle(&openWork, turn.id) }, toggleTool: { toggle(&openTools, $0) },
                        showsPrompt: showsPrompt, isLast: turn.id == turns.last?.id, asks: turn.id == turns.last?.id && agent?.status == .waiting)
            .equatable()
    }

    /// Turns grouped under the prompt they follow; turns before the first prompt have none.
    static func sections(_ turns: [Conversation.Turn]) -> [(id: Int, prompt: Conversation.Turn?, turns: [Conversation.Turn])] {
        var out: [(id: Int, prompt: Conversation.Turn?, turns: [Conversation.Turn])] = []
        for turn in turns {
            if case .prompt = turn.kind {
                out.append((turn.id, turn, [turn]))
            } else if out.isEmpty {
                out.append((turn.id, nil, [turn]))
            } else {
                out[out.count - 1].turns.append(turn)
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
    private var keepsLetters: Bool { takesWords || (dialog.map { $0.isUpdating || ($0.ai != .claude && $0.ask != nil) } ?? false) }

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
                    AttachmentTray(files: attachments, limit: Self.attachmentLimit,
                                   remove: { url in withAnimation(.snappy(duration: 0.2)) { attachments.removeAll { $0 == url } } },
                                   add: chooseFiles)
                        .padding(.leading, 6)
                        .padding(.top, 4)
                }
                // One line: the text between the buttons. Longer: the text across the whole box, the buttons
                // on a row under it, until it's sent. The field itself never moves, so it keeps the keyboard.
                HStack(alignment: .bottom, spacing: 6) {
                    if !roomy { addMenu }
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
        }
        .contentShape(Rectangle())
        .onTapGesture { focusRequest += 1 }
    }

    private var addMenu: some View {
        AddMenu(model: model, room: Self.attachmentLimit - attachments.count, chooseFiles: chooseFiles, attach: { attach($0) }, insert: insert) { command in
            // Not while it asks something: what's sent then is the answer.
            if question == nil, dialog == nil { deliver(command, []) } else { insert(command) }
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
                      keyTarget: dialog == nil || keepsLetters || !dialogSeen || !draft.isEmpty ? nil : model.sessions.existing(paneID)?.view,
                      onDropFiles: { attach($0) },
                      composing: $composing)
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
                                 : feed?.conversation.turns.isEmpty == false ? "Reply to \(name)" : "Ask, or give \(name) a job")
                        }
                    }
                    .font(Font(Self.inputFont))
                    .foregroundStyle(.look(Look.faint))
                    .lineLimit(1)
                    .padding(.leading, 2) // after the cursor
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: draft) { _, new in
                selection = 0
                if new.contains("@"), fileList == nil, let cwd = agent?.cwd { loadFiles(cwd) }
            }
            .help("⏎ sends, ⌥⏎ adds a line, / for commands, @ for files")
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
        attachments = saved.files
        pending = saved.pending
    }

    /// The window shows only the page, whose own message field takes the attachments.
    private var isBehindPage: Bool {
        // Under the page it's this view's turn; the chat the page covers stays out of it.
        model.layout.location(ofPane: paneID).map { (model.view(of: $0.windowID) == .web) != onPage } ?? false
    }

    /// The chat is what you're using. It never takes the keyboard from a page, or from behind one.
    private var mayTakeKeyboard: Bool {
        guard !isBehindPage, let windowID else { return false }
        return model.stage(windowID).chatInUse && !model.pageHasKeyboard(in: windowID)
    }

    /// Claude's screen, read while this is up: its box, its spinner, and how its turns end.
    private func followDialog() async {
        while !Task.isCancelled {
            let waiting = model.agents[paneID]?.status == .waiting
            let session = model.agents[paneID] == nil ? nil : model.sessions.existing(paneID)
            let d = model.dialogsInGodMode ? session?.openDialog(waiting: waiting) : nil
            if feed?.conversation.turns.isEmpty != false {
                let why = EmptyChat.of(model.agents[paneID], asks: d != nil, fieldUp: session?.showsField == true)
                if why != emptyWhy { emptyWhy = why }
            }
            let s = d == nil && isUnanswered ? session?.lastSaid(to: lastSent) : nil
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
            let a = model.agents[paneID] != nil ? model.sessions.existing(paneID)?.claudeActivity() : nil
            if a != nil { activitySeen.date = Date() }
            if a != activity, a != nil || Date().timeIntervalSince(activitySeen.date) > 2 {
                if activity == nil { activitySince = Date() }
                activity = a
            }
            if !pending.isEmpty { dropDelivered() }
            try? await Task.sleep(for: .milliseconds(150))
        }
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

    /// Claude Code takes a handful of images or files per message.
    static let attachmentLimit = 5

    private func attach(_ urls: [URL]) {
        let room = Self.attachmentLimit - attachments.count
        let new = urls.filter { $0.isFileURL && !attachments.contains($0) }.prefix(max(0, room))
        guard !new.isEmpty else { if room <= 0 { NSSound.beep() }; return }
        withAnimation(.snappy(duration: 0.2)) { attachments.append(contentsOf: new) }
        focusRequest += 1
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Attach up to \(Self.attachmentLimit - attachments.count) more"
        panel.prompt = "Attach"
        if panel.runModal() == .OK { attach(panel.urls) }
    }

    // MARK: - Completion

    /// What to offer for the draft: commands while it's a lone "/word", files for a trailing "@word".
    private var completions: [Completion] {
        guard draft != dismissedFor else { return [] }
        if draft.hasPrefix("/"), !draft.contains(" "), !draft.contains("\n") {
            return SlashCommands.matching(String(draft.dropFirst()), in: commandList)
        }
        if draft.hasPrefix("/") {
            let choices = SlashCommands.argumentChoices(for: draft)
            if !choices.isEmpty { return choices }
        }
        if let token = lastToken, token.hasPrefix("@") {
            return FileIndex.matching(String(token.dropFirst()), in: fileList ?? [])
        }
        return []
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
        if keepsLetters, draft.isEmpty, let view = model.sessions.existing(paneID)?.view {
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
            case .escape: dismissedFor = draft; return true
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
        if draft.hasPrefix("/"), !draft.contains(" ") || completion.insert.contains(" ") {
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
        let shown = waiting
        let sent = shown.filter { !$0.queued }
        let queued = shown.filter(\.queued)
        // Claude's screen is ahead of its files; but once the last turn has ended (and no
        // new message waits), how long it took has taken this one's place.
        let last = feed?.conversation.turns.last
        let ended = sent.isEmpty && last?.duration != nil && agent?.status != .busy
        ForEach(sent) { MessageBubble(text: $0.text, files: $0.files, startedAt: $0.at, dimmed: true) }
        if isWorking(agent) || (activity != nil && !ended) {
            DoingLine(doing: (sent.isEmpty ? last?.doingNow : nil) ?? Self.words(ofSpinner: activity) ?? "Thinking",
                      since: (sent.isEmpty ? last?.startedAt : nil) ?? sent.last?.at ?? activitySince)
        }
        if !queued.isEmpty { QueuedMessages(messages: queued) }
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

    private func submit() {
        if let question, attachments.isEmpty, case let words = draft.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty {
            question.reply(words)
            draft = ""
            return
        }
        if let ask = simpleAsk, ask.takesWords, !midMessage {
            let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty || !attachments.isEmpty else { return }
            model.reply(words, attaching: attachments, to: ask, in: paneID)
            draft = ""
            attachments = []
            return
        }
        // Claude's box as it draws it: nothing typed goes to it from here.
        guard dialog == nil || midMessage || keepsLetters else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        deliver(text, attachments)
        draft = ""
        attachments = []
    }

    private func deliver(_ text: String, _ files: [URL]) {
        if !text.hasPrefix("/") {
            let busy = model.agents[paneID]?.status == .busy || activity != nil || dialog != nil
            pending.append(PendingMessage(text: text, at: Date(), queued: busy, files: files))
        }
        if feed?.following == false {
            backToLatest()
        } else {
            pinned = true
            settleAtBottom()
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

/// A message and what followed it. The message sticks to the top of the list while its
/// rows scroll past, and the next section pushes it away. It's only drawn further down, so
/// scrolling changes no layout.
private struct StickySection<Card: View, Rows: View>: View {
    @ViewBuilder let card: Card
    @ViewBuilder let rows: Rows
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: ReaderStyle.gap) {
            card
                .padding(.vertical, 6)
                .background(.look(Look.card))
                // What scrolls under it fades out instead of being cut. At rest this lies in the gap below it.
                .background(alignment: .bottom) {
                    LinearGradient(colors: [.look(Look.card), .look(Look.card).opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 14).offset(y: 14).allowsHitTesting(false)
                }
                .visualEffect { [height] content, proxy in
                    let scrolledPast = -proxy.frame(in: .scrollView).minY
                    return content.offset(y: min(max(0, scrolledPast), max(0, height - proxy.size.height)))
                }
                .zIndex(1)
                .padding(.vertical, -6)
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
    let files: [URL]
    let limit: Int
    let remove: (URL) -> Void
    let add: () -> Void

    static let tile: CGFloat = 64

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
                                Button { remove(url) } label: {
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
                if files.count < limit {
                    Button(action: add) {
                        VStack(spacing: 3) {
                            Image(systemName: "plus").font(Theme.reader(15, .medium))
                            Text("\(limit - files.count) more").font(Theme.reader(12))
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
