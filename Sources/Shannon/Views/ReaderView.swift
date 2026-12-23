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
    @State private var activitySeen = Date.distantPast
    /// When the spinner line appeared (for its timer when nothing better is known).
    @State private var activitySince = Date()
    /// Claude's words for finished turns ("Baked for 43s"), by transcript and turn.
    @State private var doneWords = DoneWords.load()
    /// The spinner just went away: read the line Claude leaves for the turn.
    @State private var awaitingDone: Date?
    /// Messages you sent that the conversation doesn't show yet (queued, or Claude is
    /// still writing them down): shown in grey above the field.
    @State private var pending: [PendingMessage] = []

    struct PendingMessage: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let at: Date
        /// Sent while Claude worked: it reads it mid-turn or after.
        let queued: Bool
        /// The files that went with it, shown as previews on its card.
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
                    DialogBox(dialog: said, heading: "\(said.ai.name) answered only in its terminal", asks: false, press: { _ in }) { _, _ in }
                }
                SavvyBand(paneID: paneID, model: model)
                inputBar(agent)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .frame(maxWidth: Self.column)
            SessionNotices(paneID: paneID, model: model, permissionMode: feed?.conversation.permissionMode)
                .frame(maxWidth: Self.column)
        }
        .background(Color(Theme.terminal))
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
            folder: agent?.cwd))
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
                    VStack(alignment: .leading, spacing: 18) {
                        if feed.hasEarlier { pageHint("Scroll up for earlier messages") }
                        let (visible, noticeRows) = Self.groupNotices(turns)
                        // Each of your messages heads its section and sticks to the top while
                        // you scroll through what followed; the next one pushes it away.
                        ForEach(Self.sections(visible), id: \.id) { section in
                            if let prompt = section.prompt, case .prompt(let text) = prompt.kind {
                                StickySection {
                                    PromptCard(turn: prompt, text: text)
                                } rows: {
                                    ForEach(section.turns) { turn in
                                        // A just-started turn has nothing under its card yet: no row,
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
                            if let summary = agent?.backgroundSummary {
                                // The O and the words as beside the chat's name: what still runs, in green.
                                HStack(spacing: 8) {
                                    VoiceRing(mode: .background)
                                        .frame(width: 14 * ReaderZoom.shared.scale, height: 14 * ReaderZoom.shared.scale)
                                    Text(summary.prefix(1).uppercased() + summary.dropFirst())
                                }
                                .font(Theme.reader(12))
                                .foregroundStyle(VoiceRing.Mode.background.ink())
                                .accessibilityElement(children: .combine)
                            }
                            // At the end of the conversation, like a new message: showing it
                            // doesn't shrink the scroll view and shift everything above.
                            pendingArea(agent)
                        } else {
                            pageHint("Scroll down for newer messages")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: Self.column, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .scrollPosition($position)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .opacity(placed ? 1 : 0)
                // Above the send button, the same circle pointing down: back to the end.
                .overlay(alignment: .bottomTrailing) {
                    DownButton(flag: away) {
                        if feed.following {
                            pinned = true
                            settleAtBottom()
                        } else {
                            backToLatest()
                        }
                    }
                    .padding(.trailing, 16)
                    .padding(.bottom, 8)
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
            waitingFor(EmptyChat.reading.words("", resumed: true))
        }
    }

    /// No messages: why, and what its app said meanwhile.
    @ViewBuilder private func empty(_ agent: AgentSnapshot?) -> some View {
        let why = emptyWhy
        let words = why.words((agent?.ai ?? .claude).name, resumed: agent?.resumed == true)
        if waiting.isEmpty {
            VStack(spacing: 14) {
                if why.isBusy { waitingFor(words) } else { placeholder(words) }
                notes(agent).padding(.horizontal, 20).frame(maxWidth: Self.column)
            }
        } else {
            // Your first message, before the conversation has it: where it will be then.
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if why != .new { Text(words).font(Look.label).foregroundStyle(Color(Theme.textMuted)) }
                    notes(agent)
                    pendingArea(agent)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: Self.column, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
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

    private func waitingFor(_ words: String) -> some View {
        VStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(words).font(Look.label).foregroundStyle(Color(Theme.textMuted))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Changes when what the conversation shows grows or shrinks: turns, the last turn's
    /// steps and answer, messages waiting, Claude's spinner.
    private func contentKey(_ agent: AgentSnapshot?) -> String {
        let last = feed?.conversation.turns.last
        let answer = last?.answer.reduce(0) { $0 + $1.count } ?? 0
        return "\(feed?.conversation.turns.count ?? 0)/\(last?.steps.count ?? 0)/\(answer)/\(last?.duration != nil)"
            + "/\(waiting.count)/\(activity != nil)/\(agent?.status.rawValue ?? "")"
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
            .foregroundStyle(Color(Theme.textFaint))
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
                        doneWord: feed.flatMap { doneWords[ReaderView.doneKey($0.path, turn.id)] },
                        focus: focus,
                 showCode: !focus, workOpen: !focus != openWork.contains(turn.id), openTools: openTools,
                 toggleWork: { toggle(&openWork, turn.id) }, toggleTool: { toggle(&openTools, $0) },
                 showsPrompt: showsPrompt)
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

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(Look.label)
            .foregroundStyle(Color(Theme.textMuted))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func toggle<T: Hashable>(_ set: inout Set<T>, _ value: T) {
        withAnimation(.snappy(duration: 0.2)) {
            if set.remove(value) == nil { set.insert(value) }
        }
    }

    // MARK: - Input

    /// Claude waits for something its box doesn't show here.
    private func waitingLine(_ agent: AgentSnapshot?) -> some View {
        AttentionRow(color: Look.needsYou) {
            let name = (agent?.ai ?? .claude).name
            Text(agent?.waitingFor.map { agent?.ai == nil ? "\(name) is waiting for \($0)" : "\(name) asks: \($0)" } ?? "\(name) is asking you something").lineLimit(2)
        } buttons: {
            Button("Answer in the terminal") { model.answerInTerminal(paneID) }.buttonStyle(.look(.plain, height: 28))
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
    static let column: CGFloat = 780

    private func inputBar(_ agent: AgentSnapshot?) -> some View {
        let busy = isWorking(agent)
        let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
        let offered = completions
        return VStack(alignment: .leading, spacing: 0) {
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
                    if !roomy { attachButton }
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
                    if !roomy { sendControls(busy: busy, canSend: canSend) }
                }
                if roomy {
                    HStack(spacing: 6) {
                        attachButton
                        Spacer(minLength: 0)
                        sendControls(busy: busy, canSend: canSend)
                    }
                }
            }
            .animation(.snappy(duration: 0.15), value: canSend)
            .onChange(of: draft.isEmpty) { _, empty in if empty, roomy { withAnimation(.snappy(duration: 0.15)) { roomy = false } } }
            .onChange(of: draft) { _, new in if new != broughtBack { typedHere = true } }
            .padding(8)
            .modifier(ComposerBox())
            .overlay(RoundedRectangle(cornerRadius: Composer.radius, style: .continuous)
                .strokeBorder(Color(Theme.blue), lineWidth: 1.5).opacity(dropTargeted ? 1 : 0))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fieldWidth = $0 }
        }
        .contentShape(Rectangle())
        .onTapGesture { focusRequest += 1 }
    }

    private var attachButton: some View {
        ComposerIcon(symbol: "plus", help: "Add pictures or files (or drop or paste them here), up to \(Self.attachmentLimit)",
                     action: chooseFiles)
            .disabled(attachments.count >= Self.attachmentLimit)
    }

    @ViewBuilder private func sendControls(busy: Bool, canSend: Bool) -> some View {
        SessionMeter(paneID: paneID, model: model, short: fieldWidth < 420)
        DictationButton { focusRequest += 1 }
        if busy { StopButton(doing: "\((model.agents[paneID]?.ai ?? .claude).name) is working") { model.interrupt(pane: paneID) } }
        if canSend { SendButton(action: submit) }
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
                            Text(simpleAsk?.isPermission == true ? Composer.instead : "Type your answer…")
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
                            Text(suggestion) + Text("   ⇥ to use").foregroundStyle(Color(Theme.textFaint).opacity(0.6))
                        } else {
                            Text(question != nil ? "Type your answer…" : busy ? "Add to the queue, or press esc to stop"
                                 : agent?.ai.map { "Ask \($0.name) a question or start a task…" } ?? Composer.placeholder)
                        }
                    }
                    .font(Font(Self.inputFont))
                    .foregroundStyle(Color(Theme.textFaint))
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
            if a != nil { activitySeen = Date() }
            if a != activity, a != nil || Date().timeIntervalSince(activitySeen) > 2 {
                if activity == nil { activitySince = Date() }
                if a == nil { awaitingDone = Date() }
                activity = a
            }
            captureDoneWord()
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
              Date().timeIntervalSince(activitySeen) > 5, !model.isHolding(paneID) else { return false }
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

    /// Your sent messages not in the conversation yet, then, until Claude's files catch up,
    /// its spinner word.
    /// The end of the conversation, as Claude Code shows it: your just-sent message (a
    /// dimmed card until Claude's files have it), messages queued while it works in grey,
    /// then its spinner line. When the turn ends that line becomes the turn's "✻ Baked for
    /// 43s", in the same spot.
    @ViewBuilder private func pendingArea(_ agent: AgentSnapshot?) -> some View {
        let shown = waiting
        let sent = shown.filter { !$0.queued }
        let queued = shown.filter(\.queued)
        // Claude's screen is ahead of its files; but once the last turn has ended (and no
        // new message waits), its "✻ Baked for…" line has taken this one's place.
        let ended = sent.isEmpty && feed?.conversation.turns.last?.duration != nil && agent?.status != .busy
        let working = isWorking(agent) || (activity != nil && !ended)
        if !shown.isEmpty || working {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(sent) { message in
                    PromptCard(text: message.text, files: message.files, startedAt: message.at, dimmed: true)
                        .padding(.vertical, 4)
                }
                // Queued messages, one block: no gaps between them, each "Queued: …".
                if !queued.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(queued.enumerated()), id: \.element.id) { i, message in
                            if i > 0 { Rectangle().fill(Color(Theme.hairline)).frame(height: 1) }
                            QueuedRow(message: message)
                        }
                    }
                    .background(Color(Theme.raised))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
                if working {
                    let liveStart = sent.isEmpty ? feed?.conversation.turns.last?.startedAt : nil
                    SpinnerLine(word: activity ?? "Working…", since: liveStart ?? sent.last?.at ?? activitySince)
                }
            }
            // A queued card sits where it will be once Claude reads it mid-turn: inside the
            // turn above, 10 pt under its last line rather than the 18 between rows.
            .padding(.top, sent.isEmpty && !queued.isEmpty ? -8 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \(s / 60 % 60)m"
    }

    static func doneKey(_ path: String, _ turn: Int) -> String { path + "#\(turn)" }

    /// Once the finished turn is in Claude's files, files the line it left on screen under it.
    private func captureDoneWord() {
        guard let since = awaitingDone else { return }
        if Date().timeIntervalSince(since) > 15 { awaitingDone = nil; return }
        guard model.agents[paneID]?.status != .busy, let feed, feed.following, let last = feed.conversation.turns.last,
              last.duration != nil,
              let line = model.sessions.existing(paneID)?.claudeDoneLine() else { return }
        awaitingDone = nil
        let key = Self.doneKey(feed.path, last.id)
        guard doneWords[key] != line else { return }
        doneWords[key] = line
        DoneWords.save(doneWords)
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
        if (!text.isEmpty || !attachments.isEmpty), !text.hasPrefix("/") {
            let busy = model.agents[paneID]?.status == .busy || activity != nil || dialog != nil
            pending.append(PendingMessage(text: text, at: Date(), queued: busy, files: attachments))
        }
        if feed?.following == false {
            backToLatest()
        } else {
            pinned = true
            settleAtBottom()
        }
        model.sendFromReader(text, attaching: attachments, toPane: paneID)
        draft = ""
        attachments = []
    }
}

@Observable
final class AwayFlag {
    var on = false
    /// What it becomes once this update is over. Two changes in one update (the chat grows, then scrolls to
    /// its end) left the first one standing: the button showed at the end of the chat.
    @ObservationIgnored var next = false
}

/// Back to the end of the conversation: the send button's circle, pointing down, shown
/// while you're scrolled up.
private struct DownButton: View {
    let flag: AwayFlag
    let action: () -> Void

    var body: some View {
        if flag.on {
            Button(action: action) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(Theme.reader(17))
                    .foregroundStyle(Color(Theme.textMuted))
                    .background(Circle().fill(Color(Theme.terminal)).padding(1))
            }
            .buttonStyle(.pointer)
            .help("Back to the latest message")
            .transition(.opacity)
        }
    }
}

/// A message card and what followed it. The card sticks to the top of the list while its
/// rows scroll past, and the next section pushes it away. It's only drawn further down, so
/// scrolling changes no layout.
private struct StickySection<Card: View, Rows: View>: View {
    @ViewBuilder let card: Card
    @ViewBuilder let rows: Rows
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            card
                .padding(.vertical, 4)
                .background(Color(Theme.terminal))
                .visualEffect { [height] content, proxy in
                    let scrolledPast = -proxy.frame(in: .scrollView).minY
                    return content.offset(y: min(max(0, scrolledPast), max(0, height - proxy.size.height)))
                }
                .zIndex(1)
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
                Text(heading).font(.system(size: 14, weight: .semibold)).foregroundStyle(.look(Look.text))
                    .padding(.leading, 30).padding(.trailing, 14).padding(.top, 12)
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
                                            .fill(Color(Theme.text).opacity(hovered == option.number ? 0.08 : 0))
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
                .foregroundStyle(Color(Theme.text))
                .padding(.vertical, 10)
                .padding(.leading, 30)
                .padding(.trailing, 14)
            }
            .defaultScrollAnchor(.bottom)
            .frame(maxHeight: 440)
            .fixedSize(horizontal: false, vertical: true)
            if !keys.isEmpty, dialog.ai != .claude || dialog.isOther {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    ForEach(keys, id: \.key) { key in
                        Button(key.label) { press(key) }.buttonStyle(.look(key.leaves ? .plain : .main, height: 28))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
        .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.line)))
        .overlay(alignment: .topLeading) { LookDot(asks ? Look.needsYou : Look.muted).padding(.leading, 14).padding(.top, 16) }
    }
}

/// The completion list above the message field, like Claude Code's own.
private struct CompletionList: View {
    let items: [Completion]
    let selection: Int
    let pick: (Completion) -> Void

    /// Rows shown before the list scrolls.
    static let visibleRows = 10
    private var rowHeight: CGFloat { (23 * ReaderZoom.shared.scale).rounded() }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                rows
            }
            .scrollIndicators(.automatic)
            .frame(height: CGFloat(min(items.count, Self.visibleRows)) * rowHeight + 8)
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
                            .foregroundStyle(i == selection ? Color(Theme.accent) : Color(Theme.text))
                            .lineLimit(1).truncationMode(.middle)
                        if let detail = item.detail {
                            Text(detail).foregroundStyle(Color(Theme.textFaint)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .font(Theme.reader(12))
                    .padding(.horizontal, 16)
                    .frame(height: rowHeight)
                    .background(i == selection ? Color(Theme.raised) : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pointer)
            }
        }
        .padding(.vertical, 4)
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
                            .background(Color(Theme.chrome))
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Color(Theme.hairline)))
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
                            .foregroundStyle(Color(Theme.textMuted))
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
                            Text("\(limit - files.count) more").font(Theme.reader(9.5))
                        }
                        .foregroundStyle(Color(Theme.textMuted))
                        .frame(width: Self.tile, height: Self.tile)
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius)
                            .strokeBorder(Color(Theme.textFaint), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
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

// MARK: - Turns

/// One turn: what you asked, the work (folded to a line unless opened), the answer.
private struct TurnView: View, Equatable {
    let turn: Conversation.Turn
    /// For a notice turn: every notice of its run (first of a run), or [] (header hidden).
    let notices: [String]?
    let live: Bool
    /// Claude's word for the finished turn, read off its screen ("Baked for 43s").
    let doneWord: String?
    /// Claude's focus view: finished turns show only their answer.
    let focus: Bool
    let showCode: Bool
    let workOpen: Bool
    let openTools: Set<String>
    let toggleWork: () -> Void
    let toggleTool: (String) -> Void
    /// False when the card is shown as its section's (sticky) header instead.
    var showsPrompt = true
    /// The zoom it was drawn at: a change redraws it (it's otherwise skipped when equal).
    var zoom = ReaderZoom.shared.scale
    /// How many of its last steps are drawn: a turn of hundreds (a long ChatGPT run) drew them all
    /// again with each new one, most of a CPU, and made a list tens of thousands of points tall.
    @State private var shownSteps = TurnView.stepPage
    static let stepPage = 100

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.turn == b.turn && a.notices == b.notices && a.showsPrompt == b.showsPrompt && a.zoom == b.zoom && a.live == b.live && a.doneWord == b.doneWord && a.focus == b.focus && a.showCode == b.showCode && a.workOpen == b.workOpen && a.openTools == b.openTools
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            let showsWork = !turn.work.isEmpty && (live || !focus)
            if showsWork { work }
            // With the steps open each edit shows its own diff, as in the terminal.
            let changes = FileChange.group(turn.steps)
            if !changes.isEmpty, !(showsWork && workOpen) {
                ChangesView(changes: changes, showCode: showCode, openTools: openTools, toggle: toggleTool)
            }
            // What Claude asked you, with what it wrote first, stays too; so do messages you sent while it worked.
            if !(showsWork && workOpen) { ForEach(turn.asked) { AskedView(asked: $0) } }
            if !workOpen {
                ForEach(Array(turn.messagesWithImages.enumerated()), id: \.offset) { _, m in
                    MidTurnMessage(text: m.text, images: m.images)
                }
            }
            let answer = turn.answer
            if !answer.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(answer.enumerated()), id: \.offset) { _, text in
                        MarkdownView(text: text)
                    }
                }
            }
            // What its app said beside the answer: a command's result, a limit, a lost connection.
            if !(showsWork && workOpen) {
                ForEach(Array(turn.notes.enumerated()), id: \.offset) { _, note in NoteRow(text: note.text, isError: note.isError) }
            }
            doneLine
        }
    }

    @ViewBuilder private var header: some View {
        switch turn.kind {
        case .prompt(let text):
            if showsPrompt { PromptCard(turn: turn, text: text) }
        case .notice(let text):
            let texts = notices ?? [text]
            if !texts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(texts.enumerated()), id: \.offset) { _, t in
                            HStack(spacing: 6) {
                                Image(systemName: "bell.fill").font(Theme.reader(9))
                                Text(t).lineLimit(1).fixedSize()
                            }
                            .font(Theme.reader(12))
                            .foregroundStyle(ReaderStyle.tool)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Color.look(Look.hover)))
                        }
                    }
                }
            }
        case .compacted:
            HStack(spacing: 10) {
                Rectangle().fill(Color(Theme.hairline)).frame(height: 1)
                Text("Conversation compacted").font(Theme.reader(12)).foregroundStyle(Color(Theme.textFaint)).fixedSize()
                Rectangle().fill(Color(Theme.hairline)).frame(height: 1)
            }
        }
    }

    private var work: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: toggleWork) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(Theme.reader(9, .bold))
                        .rotationEffect(.degrees(workOpen ? 90 : 0))
                        .foregroundStyle(Color(Theme.textFaint))
                    Text(turn.workSummary)
                        .foregroundStyle(Color(Theme.textMuted))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(Theme.reader(12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.pointer)
            .help(workOpen ? "Fold the steps" : "Show every step")

            if !workOpen, live, let now = latestTool {
                HStack(spacing: 6) {
                    VoiceRing(mode: .working).frame(width: 10, height: 10)
                    Text(now.name).foregroundStyle(Color(Theme.text))
                    Text(now.summary).foregroundStyle(Color(Theme.textMuted)).lineLimit(1).truncationMode(.middle)
                }
                .font(Theme.reader(12))
                .padding(.leading, 17)
            }
            if workOpen {
                VStack(alignment: .leading, spacing: 5) {
                    let work = turn.work
                    let hidden = max(0, work.count - shownSteps)
                    if hidden > 0 {
                        Button { shownSteps += Self.stepPage * 2 } label: {
                            Text("Show \(min(hidden, Self.stepPage * 2)) earlier steps")
                                .foregroundStyle(Color(Theme.textMuted))
                        }
                        .buttonStyle(.pointer)
                        .font(Theme.reader(12))
                        .help("\(hidden) steps before these")
                    }
                    // By index, so a new step adds a row and the others stay as they are.
                    ForEach(work.indices.dropFirst(hidden), id: \.self) { i in
                        StepView(step: work[i], live: live, expanded: showCode, openTools: openTools, toggleTool: toggleTool)
                    }
                }
                .padding(.leading, 16)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color(Theme.hairline)).frame(width: 1).padding(.leading, 3)
                }
                .transition(.opacity)
            }
        }
    }

    /// Under a finished turn, as Claude Code leaves it: "✻ Baked for 43s" (its word, when
    /// Chat saw it end), else "✻ Worked for 43s".
    @ViewBuilder private var doneLine: some View {
        if !live, let text = doneWord ?? turn.duration.map({ "Worked for " + ReaderView.duration($0) }) {
            // The O settled and blue, as beside the chat's name once it's done.
            HStack(spacing: 8) {
                VoiceRing(mode: .done)
                    .frame(width: 12 * ReaderZoom.shared.scale, height: 12 * ReaderZoom.shared.scale)
                Text(text)
            }
            .font(Theme.reader(12))
            .foregroundStyle(VoiceRing.Mode.done.ink())
        }
    }

    private var latestTool: Conversation.ToolCall? {
        for step in turn.steps.reversed() { if case .tool(let c) = step { return c } }
        return nil
    }
}

/// What Claude wrote before it asked you something, and your answer once you gave one.
private struct AskedView: View {
    let asked: Conversation.Asked

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(asked.text.enumerated()), id: \.offset) { _, text in MarkdownView(text: text) }
            if !asked.answers.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(asked.answers.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.question).font(Theme.reader(12)).foregroundStyle(Color(Theme.textMuted))
                            Text(item.answer).font(Theme.reader(13, .medium)).foregroundStyle(Color(Theme.text))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Color(Theme.hairline)))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Your message: a green edge, the time at the right. Long ones show their first lines
/// (so a pinned one doesn't cover the conversation); click to see all of it.
private struct PromptCard: View {
    let text: String
    /// Previews of the files that went with it: what you attached, or where Claude Code
    /// says the images came from.
    var files: [URL] = []
    var images = 0
    var startedAt: Date?
    /// Sent, not yet in Claude's files.
    var dimmed = false
    @State private var expanded = false

    init(turn: Conversation.Turn, text: String) {
        self.text = text; images = turn.images; startedAt = turn.startedAt
        files = turn.imagePaths.map { URL(fileURLWithPath: $0) }
    }

    init(text: String, files: [URL] = [], images: Int = 0, startedAt: Date?, dimmed: Bool) {
        self.text = text; self.files = files; self.images = images; self.startedAt = startedAt; self.dimmed = dimmed
    }

    /// The text without Claude Code's "[Image #1]" markers: the previews stand for them.
    private var shownText: String {
        text.replacingOccurrences(of: #"\[Image #\d+\]\s?"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines) // previews stand for them; nothing else to say
    }

    /// Files still on disk, to preview.
    private var previews: [URL] { files.filter { FileManager.default.fileExists(atPath: $0.path) } }

    private static let collapsedHeight: CGFloat = 112
    @State private var fullHeight: CGFloat = 0
    @State private var hovering = false

    var body: some View {
        let text = shownText
        let report = text.isEmpty ? nil : RunReport(text)
        // Long enough to fold: a run report past its first lines of output, any other
        // message taller than the folded card.
        let long = report.map { $0.output.count > RunReportView.shownLines } ?? (fullHeight > Self.collapsedHeight + 6)
        let folded = long && !expanded
        let edge = expanded && long ? Color(Theme.accent).opacity(0.55)
            : hovering && long ? Color(Theme.textFaint) : Color.clear
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                content(text, report: report)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, long ? 4 : 10)
                    .opacity(dimmed ? 0.6 : 1) // until Claude takes it
                    // Its whole height, whatever the fold: measured, then clipped.
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                    // A run report shortens its own output instead.
                    .frame(maxHeight: folded && report == nil ? Self.collapsedHeight : nil, alignment: .top)
                    .clipped()
                    .overlay(alignment: .bottom) {
                        if folded && report == nil {
                            LinearGradient(colors: [Color(Theme.raised).opacity(0), Color(Theme.raised)],
                                           startPoint: .top, endPoint: .bottom)
                                .frame(height: 36)
                                .allowsHitTesting(false)
                        }
                    }
                Spacer(minLength: 0)
                if let t = startedAt {
                    Text(t, format: .dateTime.hour().minute())
                        .font(Theme.reader(12))
                        .foregroundStyle(Color(Theme.textFaint))
                        .padding(.top, 10)
                        .padding(.trailing, 12)
                }
            }
            if long { foldBar(text: text, report: report) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(Theme.raised))
        .clipShape(RoundedRectangle(cornerRadius: Theme.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.card, style: .continuous).strokeBorder(edge, lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if long { toggle() } }
        .modifier(PointerIf(on: long))
        .help(long ? (expanded ? "Click to shorten" : "Click to see all of it") : "")
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private func toggle() { withAnimation(.snappy(duration: 0.2)) { expanded.toggle() } }

    @ViewBuilder private func content(_ text: String, report: RunReport?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            let previews = previews
            if !previews.isEmpty {
                MessageFiles(files: previews)
            }
            // Images whose file isn't known (pasted from the clipboard) or is gone.
            let unseen = images - previews.count
            if unseen > 0 {
                Label("\(unseen) image\(unseen == 1 ? "" : "s")", systemImage: "photo")
                    .font(Theme.reader(12)).foregroundStyle(Color(Theme.textMuted))
            }
            // Plain prompts read as typed; pasted code and lists get formatted.
            if text.isEmpty {
                EmptyView()
            } else if let report {
                RunReportView(report: report, expanded: expanded)
            } else if text.contains("```") || text.contains("\n- ") || text.contains("\n1. ") {
                // Your own message: its code is what you sent, not something to run.
                MarkdownView(text: text).environment(\.readerActions, ReaderActions())
            } else {
                Text(text)
                    .font(Theme.reader(13))
                    .foregroundStyle(Color(Theme.text))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The bar under a long message: what's hidden, and the button that shows it.
    private func foldBar(text: String, report: RunReport?) -> some View {
        let label: String
        if expanded {
            label = "Show less"
        } else if let report {
            let hidden = report.output.count - RunReportView.shownLines
            label = "Show \(hidden) more line\(hidden == 1 ? "" : "s")"
        } else {
            let lines = text.components(separatedBy: "\n").count
            label = lines > 1 ? "Show all · \(lines) lines" : "Show all"
        }
        return HStack(spacing: 0) {
            Button(action: toggle) {
                Label(label, systemImage: expanded ? "chevron.up" : "chevron.down")
                    .font(Theme.reader(12, .medium))
                    .foregroundStyle(hovering || expanded ? Color(Theme.accent) : Color(Theme.textMuted))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: Theme.radius)
                        .strokeBorder(hovering || expanded ? Color(Theme.accent).opacity(0.6) : Color(Theme.textFaint).opacity(0.7)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pointer)
            Spacer(minLength: 0)
        }
        .padding(.leading, 15)
        .padding(.bottom, 8)
        .padding(.top, 2)
    }
}

/// The hand cursor, only where a click does something.
private struct PointerIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.handCursor() } else { content }
    }
}

/// A command you ran with Run, as Shannon reported it to Claude: how it went, the
/// command, and the first lines of its output; a click on the card shows the rest.
private struct RunReportView: View {
    let report: RunReport
    let expanded: Bool

    static let shownLines = 3

    private var tint: Color {
        switch report.outcome {
        case .worked: Color(Theme.accent)
        case .failed: Color(NSColor.themed(0xFF7B72))
        case .stillRunning, .stopped: Color(Theme.amber)
        }
    }

    private var icon: String {
        switch report.outcome {
        case .worked: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .stillRunning: "clock.fill"
        case .stopped: "stop.circle.fill"
        }
    }

    var body: some View {
        let output = report.output
        let shown = expanded ? output : Array(output.prefix(Self.shownLines))
        let hidden = output.count - shown.count
        VStack(alignment: .leading, spacing: 7) {
            Label(report.headline, systemImage: icon)
                .font(Theme.reader(12, .medium))
                .foregroundStyle(tint)
            Text(report.command)
                .font(Theme.reader(12))
                .foregroundStyle(Color(Theme.text))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(Theme.terminal))
            if output.isEmpty {
                Text("It printed nothing.").font(Theme.reader(12)).foregroundStyle(Color(Theme.textMuted))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    if let label = report.outputLabel, label != "Its output:" {
                        Text(label).font(Theme.reader(12)).foregroundStyle(Color(Theme.textFaint)).padding(.bottom, 3)
                    }
                    Text(shown.joined(separator: "\n"))
                        .font(Theme.readerCode(12))
                        .foregroundStyle(Color(Theme.textMuted))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if hidden > 0 {
                        Text("…").font(Theme.reader(12)).foregroundStyle(Color(Theme.textFaint))
                    }
                }
                .padding(.horizontal, 9).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(Theme.terminal))
            }
            ForEach(report.notes, id: \.self) { note in
                Text(note).font(Theme.reader(12)).foregroundStyle(Color(Theme.textMuted))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Something the AI's app said, not the AI: a command's result, a limit reached, a lost connection.
private struct NoteRow: View {
    let text: String
    let isError: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle")
                .font(Theme.reader(11))
                .foregroundStyle(.look(isError ? Look.danger : Look.muted))
            // Its columns line up only in the terminal's own letters.
            Text(text)
                .font(text.contains("\n") ? Font(NSFont.monospacedSystemFont(ofSize: 12 * ReaderZoom.shared.scale, weight: .regular)) : Theme.reader(13))
                .foregroundStyle(Color(isError ? Theme.text : Theme.textMuted))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StepView: View {
    let step: Conversation.Step
    let live: Bool
    /// Edits start with their diff shown (focus off); a click flips one.
    let expanded: Bool
    let openTools: Set<String>
    let toggleTool: (String) -> Void

    var body: some View {
        switch step {
        case .text(let text):
            Text(MarkdownView.inline(text))
                .font(Theme.reader(13))
                .foregroundStyle(Color(Theme.textMuted))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
        case .notice(let text):
            Text("⚑ " + text).font(Theme.reader(12)).foregroundStyle(Color(Theme.textFaint))
        case .message(let text, let images):
            MidTurnMessage(text: text, images: images)
        case .note(let text, let isError):
            NoteRow(text: text, isError: isError)
        case .tool(let call):
            ToolRow(call: call, live: live, open: (expanded && !call.diff.isEmpty) != openTools.contains(call.id)) { toggleTool(call.id) }
        }
    }
}

/// A message waiting for Claude to take it: "Queued: …", grey, with its files.
private struct QueuedRow: View {
    let message: ReaderView.PendingMessage

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle().fill(Color(Theme.textFaint)).frame(width: 3)
            VStack(alignment: .leading, spacing: 5) {
                (Text("Queued: ").foregroundStyle(Color(Theme.textMuted)).fontWeight(.semibold)
                    + Text(message.text.isEmpty ? "\(message.files.count) file\(message.files.count == 1 ? "" : "s")" : message.text)
                        .foregroundStyle(Color(Theme.text)))
                    .font(Theme.reader(13))
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                let files = message.files.filter { FileManager.default.fileExists(atPath: $0.path) }
                if !files.isEmpty { MessageFiles(files: files) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Previews of a message's files, in a row: click one to open it.
private struct MessageFiles: View {
    let files: [URL]
    static let tile: CGFloat = 72

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(files, id: \.self) { url in
                    FileThumbnail(url: url, maxSize: CGSize(width: Self.tile * 2, height: Self.tile))
                        .frame(height: Self.tile)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Color(Theme.hairline)))
                        .contentShape(Rectangle())
                        .onTapGesture { OtherApp.open(url) }
                        .pointerStyle(.link)
                        .help(url.lastPathComponent + " · click to open")
                }
            }
        }
        .scrollDisabled(files.count < 3)
        .padding(.bottom, 2)
    }
}

/// A message you sent while Claude worked, which it read mid-turn: your message card,
/// the same one it showed (grey) while queued.
private struct MidTurnMessage: View {
    let text: String
    let images: [String]

    var body: some View {
        PromptCard(text: text, files: images.map { URL(fileURLWithPath: $0) }, images: images.count, startedAt: nil, dimmed: false)
            .padding(.vertical, 4)
    }
}

/// One tool call: a colored edge and name by kind, what it ran on, its outcome.
private struct ToolRow: View {
    let call: Conversation.ToolCall
    let live: Bool
    let open: Bool
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.readerActions) private var actions

    private var color: Color { call.isError ? ReaderStyle.error : ReaderStyle.tool }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(call.name).font(Theme.reader(12, .semibold)).foregroundStyle(color)
                if let path = filePath {
                    FileName(name: call.summary, size: 11.5, weight: .regular) { actions.openFile?(path) }
                } else {
                    Text(call.summary)
                        .font(Theme.readerCode(12))
                        .foregroundStyle(Color(Theme.text))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 6)
                if call.added + call.removed > 0 {
                    Text("+\(call.added)").foregroundStyle(ReaderStyle.added)
                    Text("−\(call.removed)").foregroundStyle(ReaderStyle.removed)
                }
                if call.background {
                    Text("background")
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Color(Theme.textFaint)))
                        .foregroundStyle(Color(Theme.textMuted))
                }
                outcome
            }
            .font(Theme.reader(12))
            if open {
                if !call.diff.isEmpty { DiffView(lines: call.diff, more: call.diffMore, path: call.summary) }
                if let result = call.result, call.diff.isEmpty || call.isError {
                    Text(result)
                        .font(Theme.reader(12))
                        .foregroundStyle(call.isError ? ReaderStyle.error : Color(Theme.textMuted))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if call.isError, let result = call.result {
                Text(result).font(Theme.reader(12)).foregroundStyle(ReaderStyle.error).lineLimit(1)
            }
        }
        .padding(.vertical, 5)
        .padding(.leading, 11)
        .padding(.trailing, 8)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .fill(Color(hovering || open ? Theme.raised : Theme.raisedHover)))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2).fill(color).frame(width: 3)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: toggle)
        .handCursor()
        .help(open ? "Click to fold" : "Click for details")
        .contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(call.summary, forType: .string)
            }
            if let path = filePath {
                Button("Open Below") { actions.openFile?(path) }
                if AppModel.isWebPage(path) { Button("Open in Browser") { AppModel.openOutside(path) } }
                Button("Open in Its App") { OtherApp.open(URL(fileURLWithPath: path)) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            }
        }
    }

    @ViewBuilder private var outcome: some View {
        if call.result == nil {
            if live { ProgressView().controlSize(.mini) }
        } else if call.isError {
            Image(systemName: "xmark").foregroundStyle(ReaderStyle.error)
        } else {
            Image(systemName: "checkmark").foregroundStyle(Color(Theme.textFaint))
        }
    }

    private var filePath: String? {
        guard ToolKind(call.name) == .edit || call.name == "Read" else { return nil }
        return AppModel.resolveFile(call.summary, in: actions.folder)?.0
    }
}

/// One file Claude changed in a turn: every edit to it, in order.
struct FileChange: Identifiable, Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.path == b.path && a.added == b.added && a.removed == b.removed && a.failed == b.failed
            && a.diffs.map(\.lines) == b.diffs.map(\.lines)
    }

    let path: String
    var added = 0
    var removed = 0
    /// One per edit: the lines kept for display, and how many more it had.
    var diffs: [(lines: [Conversation.DiffLine], more: Int)] = []
    var failed = false
    var id: String { path }

    static func group(_ steps: [Conversation.Step]) -> [FileChange] {
        var changes: [FileChange] = []
        for step in steps {
            guard case .tool(let call) = step, ToolKind(call.name) == .edit, call.added + call.removed > 0 else { continue }
            let i = changes.firstIndex { $0.path == call.summary } ?? {
                changes.append(FileChange(path: call.summary)); return changes.count - 1
            }()
            changes[i].added += call.added
            changes[i].removed += call.removed
            changes[i].diffs.append((call.diff, call.diffMore))
            if call.isError { changes[i].failed = true }
        }
        return changes
    }
}

/// "Files changed": shown even when the work is folded, each with its diff open or
/// folded (open unless Claude's focus view is on; a click flips one file).
private struct ChangesView: View {
    let changes: [FileChange]
    let showCode: Bool
    let openTools: Set<String>
    let toggle: (String) -> Void
    @Environment(\.readerActions) private var actions

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(changes.count == 1 ? "1 file changed" : "\(changes.count) files changed")
                .font(Theme.reader(12, .semibold))
                .foregroundStyle(ReaderStyle.tool)
            ForEach(changes) { change in
                let key = "code:" + change.path
                let open = showCode != openTools.contains(key)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(Theme.reader(8, .bold))
                            .rotationEffect(.degrees(open ? 90 : 0))
                            .foregroundStyle(Color(Theme.textFaint))
                        FileName(name: (change.path as NSString).lastPathComponent) { actions.openFile?(change.path) }
                        Text((change.path as NSString).deletingLastPathComponent)
                            .font(Theme.reader(12))
                            .foregroundStyle(Color(Theme.textFaint))
                            .lineLimit(1).truncationMode(.head)
                        Spacer(minLength: 6)
                        if change.failed { Image(systemName: "xmark").foregroundStyle(ReaderStyle.error) }
                        Text("+\(change.added)").foregroundStyle(ReaderStyle.added)
                        Text("−\(change.removed)").foregroundStyle(ReaderStyle.removed)
                    }
                    .font(Theme.reader(12))
                    .contentShape(Rectangle())
                    .onTapGesture { toggle(key) }
                    .handCursor()
                    if open {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(change.diffs.enumerated()), id: \.offset) { _, diff in
                                DiffView(lines: diff.lines, more: diff.more, path: change.path)
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.leading, 11)
                .padding(.trailing, 8)
                .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Color(Theme.raisedHover)))
                .overlay(alignment: .leading) {
                    UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2)
                        .fill(ReaderStyle.tool).frame(width: 3)
                }
                .contextMenu {
                    let path = (change.path as NSString).expandingTildeInPath
                    Button("Open Below") { actions.openFile?(change.path) }
                    if AppModel.isWebPage(path) { Button("Open in Browser") { AppModel.openOutside(path) } }
                    Button("Open in Its App") { OtherApp.open(URL(fileURLWithPath: path)) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                }
            }
        }
    }
}

/// A file's name in the conversation: a click opens it in a pane below.
private struct FileName: View {
    let name: String
    var size: CGFloat = 12
    var weight: Font.Weight = .semibold
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            Text(name)
                .font(Theme.reader(size, weight))
                .foregroundStyle(Color(Theme.text))
                .underline(hovering, color: Color(Theme.textMuted))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help("Open it below · ⌘-click: " + (AppModel.isWebPage(name) ? "in your browser" : "in its own app"))
    }
}

/// Not selectable: each selectable line costs AppKit three views, and a session's diffs
/// ran to tens of thousands of them, which froze Shannon whenever the window changed
/// size. Right-click copies the diff instead.
private struct DiffView: View {
    let lines: [Conversation.DiffLine]
    let more: Int
    let path: String

    var body: some View {
        let language = SyntaxColors.language(ofPath: path)
        let digits = String(lines.compactMap(\.number).max() ?? 0).count
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.kind == .gap {
                    Text("…").foregroundStyle(Color(Theme.textFaint)).padding(.horizontal, 6)
                } else {
                    row(line, language: language, digits: digits)
                }
            }
            if more > 0 {
                Text("… \(more) more lines").foregroundStyle(Color(Theme.textFaint)).padding(.horizontal, 6)
            }
        }
        .font(Theme.readerCode(12))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        .contextMenu {
            Button("Copy Diff") { copy(lines.filter { $0.kind != .gap }.map { line in
                (line.kind == .added ? "+" : line.kind == .removed ? "-" : " ") + line.text }) }
            Button("Copy New Lines") { copy(lines.filter { $0.kind == .added }.map(\.text)) }
        }
    }

    private func copy(_ lines: [String]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    /// As Claude Code draws it: line number, sign, the code in its colors, on a green or
    /// red row for added or removed lines.
    private func row(_ line: Conversation.DiffLine, language: String?, digits: Int) -> some View {
        let sign = switch line.kind { case .added: "+"; case .removed: "-"; default: " " }
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            // Monospaced: the number padded to the widest one keeps the code aligned.
            let number = line.number.map(String.init) ?? ""
            Text(String(repeating: " ", count: max(0, digits - number.count)) + number + (digits > 0 ? " " : ""))
                .foregroundStyle(Color(Theme.textMuted))
            Text(sign + " ").foregroundStyle(Color(Theme.text))
            Text(line.text.isEmpty ? " " : SyntaxColors.highlight(line.text, language: language))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 0.5)
        .background(line.kind == .added ? ReaderStyle.addedRow : line.kind == .removed ? ReaderStyle.removedRow : .clear)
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

/// Claude's spinner line: the O working (as beside the chat's name), its word, the time so far.
private struct SpinnerLine: View {
    let word: String
    let since: Date

    var body: some View {
        HStack(spacing: 8) {
            // The O moves in the window server; only the time, once a second, is drawn here.
            VoiceRing(mode: .working)
                .frame(width: 14 * ReaderZoom.shared.scale, height: 14 * ReaderZoom.shared.scale)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(word + " " + ReaderView.duration(ctx.date.timeIntervalSince(since)))
            }
        }
        .font(Theme.reader(12))
        .foregroundStyle(VoiceRing.Mode.working.inkGradient)
    }
}

/// Claude's words for finished turns, kept across launches (the last few hundred).
enum DoneWords {
    static func load() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: "readerDoneWords") as? [String: String] ?? [:]
    }

    static func save(_ words: [String: String]) {
        let kept = words.count > 400 ? Dictionary(uniqueKeysWithValues: Array(words).suffix(300)) : words
        UserDefaults.standard.set(kept, forKey: "readerDoneWords")
    }
}


/// The Reader's colors, from the terminal palette: one per kind of step.
enum ReaderStyle {
    /// A tool's name and edge: grey, whichever tool. Color is for what needs you, Claude, and what went wrong.
    static let tool = Color(nsColor: Look.muted)
    static let error = Color(NSColor.themed(0xFF7B72))
    static let added = Color(NSColor.themed(0x7EE787))
    static let removed = Color(NSColor.themed(0xFF7B72))
    /// Claude Code's diff rows.
    static let addedRow = Color(NSColor.mode(dark: 0x1F3B14, light: 0xDAFBE1))
    static let removedRow = Color(NSColor.mode(dark: 0x4A1010, light: 0xFFEBE9))
    static let code = Color(NSColor.themed(0x79C0FF))
}
