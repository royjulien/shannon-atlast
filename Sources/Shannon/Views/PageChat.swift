import AppKit
import SwiftUI
import ShannonCore
import AtlastKit

/// The chat on a page: its message field, floating at the bottom or in a bar below, with the one line for
/// what Claude needs above it. Once Claude is done the page stays clear: what came out of your ask (a few
/// pills) and the full answer show while you hover the chat or type in it.
struct PageChat: View {
    let windowID: UUID
    let model: AppModel
    /// In its own bar under the page. The conversation is one pull of its edge away, so no pills there.
    var below = false

    @State private var feed: ConversationFeed?
    @State private var draft = ""
    /// Dictation (or an input method) is writing in the field, not yet in `draft`.
    @State private var composing = false
    @State private var attachments: [URL] = []
    @State private var dropTargeted = false
    /// Starts at what the field takes as "already asked": opening Seamless leaves the keyboard be.
    @State private var focusRequest = -1
    /// You were writing a message when Claude asked: it goes once that's answered, not as the answer.
    @State private var midMessage = false
    @State private var fieldFocused = false
    @State private var hovering = false
    @State private var hoverEnd: Task<Void, Never>?

    /// The full answer keeps them too: they hold the button that hides it.
    private var showOutcomes: Bool { hovering || fieldFocused || dropTargeted || showAnswer }

    private var pane: UUID? { model.seamlessPane(windowID) }
    private var showAnswer: Bool {
        get { model.seamlessAnswerOpen.contains(windowID) }
        nonmutating set { if newValue { model.seamlessAnswerOpen.insert(windowID) } else { model.seamlessAnswerOpen.remove(windowID) } }
    }
    private var agent: AgentSnapshot? { pane.flatMap { model.agents[$0] } }
    /// The tab you're on runs a Claude that asks something before its chat starts (TerminalSession.claudeAsksFirst).
    private var askingFirst: UUID? {
        guard pane == nil, let tab = model.window(windowID)?.activeTab else { return nil }
        return tab.paneIDs.first { model.claudeAsking.contains($0) }
    }
    /// No Claude in this window at all: what you type starts one.
    private var startsClaude: Bool { pane == nil && askingFirst == nil && model.claudePanes(in: windowID).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let agent, let pane {
                if showAnswer, !below, let turn = lastTurn {
                    answerSheet(turn, agent: agent, pane: pane)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if agent.status == .idle, showOutcomes, !below {
                    outcomes.transition(.move(edge: .bottom).combined(with: .opacity))
                }
                // Folded under the page, only what you can watch it do: the rest is a drag away.
                if attention == .nothing, !model.atlast(windowID).showingClaudeTab,
                   below ? AtlastHost.work.contains(where: { $0.chat == pane }) : !showAnswer || agent.status == .busy { doing(agent, pane) }
            }
            if !(showOutcomes && !below && attention.isDone) {
                AttentionLine(windowID: windowID, model: model, place: .page, readAnswer: below ? nil : { showAnswer = true; seen() })
            }
            composer
        }
        .onHover(perform: hover)
        .frame(maxWidth: below ? 760 : 620)
        .padding(.horizontal, 16)
        .padding(.vertical, below ? 10 : 0)
        .padding(.bottom, below ? 0 : 16)
        .animation(.snappy(duration: 0.22), value: showOutcomes)
        .animation(.snappy(duration: 0.22), value: showAnswer)
        .animation(.snappy(duration: 0.22), value: agent?.status)
        .task(id: agent?.transcriptPath) {
            guard let path = agent?.transcriptPath else { feed = nil; return }
            let f = model.conversationFeed(path)
            feed = f
            await f.open(keepPlace: true)
            while !Task.isCancelled {
                await f.poll(trim: false)
                try? await Task.sleep(for: .milliseconds(600))
            }
        }
        .onChange(of: pane) { showAnswer = false }
        .onChange(of: model.draftsGivenBack) { takeBackDraft() }
        .onChange(of: agent?.status) { _, now in midMessage = now == .waiting && !draft.isEmpty }
        .onChange(of: draft) { if draft.isEmpty { midMessage = false } }
        // Asked as soon as Claude is done, so the pills are ready by the time you look.
        .onChange(of: finishedTurn, initial: true) { _, key in
            guard let key, let turn = lastTurn else { return }
            OutcomeStore.shared.request(key, prompt: promptText(turn), answer: answerText(turn), by: agent?.ai ?? .claude)
        }
        #if DEBUG
        .onChange(of: DebugUI.shared.dockHover) { _, on in hover(on) }
        #endif
    }

    /// Leaving waits a moment: the gap between the pills and the field isn't part of the chat.
    private func hover(_ inside: Bool) {
        hoverEnd?.cancel()
        if inside { hovering = true; return }
        hoverEnd = Task {
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { hovering = false; seen() }
        }
    }

    private var attention: Attention { model.attention(in: windowID, pane: pane, place: .page) }
    private func seen() { if let pane { model.markSeen(pane: pane) } }

    /// The last turn's key in OutcomeStore, once Claude has answered it.
    private var finishedTurn: String? {
        guard let agent, agent.status == .idle, let path = agent.transcriptPath,
              let turn = lastTurn, !answerText(turn).isEmpty else { return nil }
        return OutcomeStore.key(path: path, turn: turn.id)
    }

    // MARK: The last turn

    private var lastTurn: Conversation.Turn? {
        feed?.conversation.turns.last { if case .prompt = $0.kind { true } else { false } }
    }

    private func answerText(_ turn: Conversation.Turn) -> String {
        turn.answer.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func promptText(_ turn: Conversation.Turn) -> String {
        if case .prompt(let text) = turn.kind { return text }
        return ""
    }

    // MARK: Done: the outcome pills

    @ViewBuilder private var outcomes: some View {
        if let key = finishedTurn {
            HStack(spacing: 8) {
                switch OutcomeStore.shared.state(key) {
                case .done(let pills) where !pills.isEmpty:
                    ForEach(pills) { pill($0) }
                case .working, nil:
                    pillShell {
                        VoiceRing(mode: .loading).frame(width: 14, height: 14)
                        Text("Summing up").foregroundStyle(.look(Look.muted))
                    }
                default:
                    pillShell { Text("Done").font(Look.bodyStrong) }
                }
                Spacer(minLength: 8)
                Button { showAnswer = !showAnswer } label: {
                    pillShell {
                        Text(showAnswer ? "Hide the answer" : "Read all of it")
                        Image(systemName: showAnswer ? "chevron.down" : "chevron.up").font(.system(size: 11, weight: .semibold)).foregroundStyle(.look(Look.muted))
                    }
                }
                .buttonStyle(.pointer)
                .fixedSize()
            }
        }
    }

    @ViewBuilder private func pill(_ pill: OutcomePill) -> some View {
        if let link = pill.link {
            Button { model.atlast(windowID).open(link) } label: {
                pillShell {
                    Text(pill.label).font(Look.bodyStrong).underline()
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.look(Look.muted))
                }
            }
            .buttonStyle(.pointer)
            .help(link.absoluteString)
        } else {
            Button { showAnswer = true } label: {
                pillShell {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.look(Look.muted))
                    Text(pill.label).font(Look.bodyStrong).layoutPriority(1)
                    if let detail = pill.detail { Text(detail).foregroundStyle(.look(Look.muted)).truncationMode(.tail) }
                }
            }
            .buttonStyle(.pointer)
            .help("Show the full answer")
        }
    }

    private func pillShell<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) { content() }
            .font(Look.body)
            .foregroundStyle(.look(Look.text))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(PageShape())
    }

    // MARK: Working

    /// What it does while you're on a page, and what still runs once it has answered.
    @ViewBuilder private func doing(_ agent: AgentSnapshot, _ pane: UUID) -> some View {
        let work = AtlastHost.work.first { $0.chat == pane }
        let left = agent.status == .idle && agent.backgroundWork
        if agent.status == .busy || left {
            SayPill {
                VoiceRing(mode: left ? .background : .working).frame(width: 14, height: 14)
                Text(left ? agent.backgroundSummary.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "" : work?.doing ?? currentStep).lineLimit(1).truncationMode(.tail)
            } buttons: {
                if let work, !left { Button("Watch") { model.atlast(windowID).watch(work) }.buttonStyle(.look(.plain, height: 28)).help("See the tab it works in") }
                Button("Open chat") { showInChat(pane) }.buttonStyle(.look(work != nil && !left ? .quiet : .plain, height: 28))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var currentStep: String { lastTurn?.doingNow ?? "Thinking" }

    // MARK: The full answer

    private func answerSheet(_ turn: Conversation.Turn, agent: AgentSnapshot, pane: UUID) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(title(agent, pane)).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                if let duration = turn.duration { Text(StepWords.time(duration)).font(Look.label).foregroundStyle(.look(Look.faint)).fixedSize() }
                Spacer()
                Button("Open chat") { showInChat(pane) }.buttonStyle(.look(.plain, height: 28))
                LookIcon("xmark", "Close", size: 12) { showAnswer = false }
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(height: 44)
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            ScrollView {
                MarkdownView(text: answerText(turn))
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
        }
        .modifier(ComposerBox(floats: true))
    }

    // MARK: The message field

    /// A question from this very chat, in the browser: what you type answers it.
    private var question: BrowserQuestion? {
        if case .question(let q, _) = attention, q.chat == pane, pane != nil, !q.permission { q } else { nil }
    }

    /// Which Claude it talks to isn't written here: it's the tab highlighted in the sidebar. Only
    /// without the sidebar (tabs along the top, hidden by the page) is there a menu to pick one.
    private var composer: some View {
        let written = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
        let stops = agent?.status == .busy && !written
        let shape = RoundedRectangle(cornerRadius: Look.large, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            if !attachments.isEmpty {
                AttachmentTray(files: attachments, limit: ReaderView.attachmentLimit,
                               remove: { url in withAnimation(.snappy(duration: 0.2)) { attachments.removeAll { $0 == url } } },
                               add: chooseFiles)
                    .padding(.leading, 9)
                    .padding(.top, 6)
            }
            HStack(alignment: .bottom, spacing: 6) {
                if pane != nil || startsClaude {
                    AddMenu(model: model, room: pane == nil ? 0 : ReaderView.attachmentLimit - attachments.count, chooseFiles: chooseFiles, attach: { attach($0) }, insert: insert) { command in
                        // Not while it asks something: what's sent then is the answer.
                        if let pane, question == nil, agent?.status != .waiting { model.send(command, attaching: [], toPane: pane, focus: false) } else { insert(command) }
                    }
                }
                if !model.tabsOnLeft { sessionMenu.frame(height: Composer.row) }
                if let asking = askingFirst { askingButton(asking) } else { field }
                if askingFirst == nil, pane != nil || startsClaude {
                    DictationButton { focusRequest += 1 }
                    SendOrStop(stops: stops, doing: currentStep) { if stops, let pane { interrupt(pane) } else { send() } }
                }
            }
        }
        .padding(.leading, 10)
        .padding([.trailing, .vertical], 7)
        .modifier(ComposerBox(floats: !below))
        .overlay(shape.strokeBorder(.look(Look.text), lineWidth: 1.5).opacity(dropTargeted ? 1 : 0))
        .contextMenu {
            Picker("Chat on a page", selection: Bindable(model).pageChat.animation(.snappy(duration: 0.2))) {
                ForEach(AppModel.PageChat.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            if let pane { Button("Model, Permissions and Memory…") { model.sessionCard = pane } }
        }
        .onDrop(of: DroppedFiles.utTypes, isTargeted: $dropTargeted) { providers in
            guard pane != nil else { return false }
            DroppedFiles.read(providers) { attach($0) }
            return true
        }
        .onChange(of: model.readerAttachRequest?.id) { _, _ in
            if let r = model.readerAttachRequest, r.pane == pane { attach(r.files) }
        }
    }

    private static let font = NSFont.systemFont(ofSize: 14)

    private var field: some View {
        TerminalInput(text: $draft, font: Self.font, maxLines: 6, focusRequest: focusRequest,
                      onSubmit: send,
                      onEscape: { if let pane, agent?.status == .busy { interrupt(pane) } },
                      onDropFiles: { attach($0) },
                      onFocusChange: { fieldFocused = $0 },
                      composing: $composing)
            .overlay(alignment: .topLeading) {
                if draft.isEmpty && !composing {
                    Text(placeholder)
                        .font(Font(Self.font))
                        .foregroundStyle(.look(Look.faint))
                        .lineLimit(1)
                        .padding(.leading, 2) // after the cursor
                        .allowsHitTesting(false)
                }
            }
            .padding(.vertical, Composer.inset(Self.font))
            .contentShape(Rectangle())
            .onTapGesture { focusRequest += 1 }
            .allowsHitTesting(pane != nil || startsClaude)
    }

    /// Its question shows only in the terminal: the field takes you there.
    private func askingButton(_ asking: UUID) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) {
                if let tab = model.window(windowID)?.tab(containingPane: asking) { model.open(tab.id) }
                model.showChat(in: windowID)
            }
        } label: {
            HStack(spacing: 8) {
                VoiceRing(mode: .needsYou).frame(width: 14, height: 14)
                Text("Claude asks something before it starts").foregroundStyle(.look(Look.text)).lineLimit(1)
                Text("Open chat").underline().foregroundStyle(.look(Look.muted)).fixedSize()
                Spacer(minLength: 0)
            }
            .font(Font(Self.font))
            .frame(minHeight: Composer.row)
            .padding(.leading, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
    }

    private var placeholder: String {
        if question != nil { return "Type your answer" }
        if agent?.status == .waiting {
            let ask = pane.flatMap(model.ask(in:))
            return ask?.isPermission == true ? Composer.instead : ask?.takesWords == false ? "Pick an answer. A message waits until then" : "Type your answer"
        }
        if pane != nil { return agent?.status == .busy ? "Add to the queue" : "Ask about this page" }
        return startsClaude ? "Ask about this page" : "Pick a chat to talk to it here"
    }

    private var sessionMenu: some View {
        let panes = model.claudePanes(in: windowID)
        return Menu {
            ForEach(panes, id: \.pane) { entry in
                Button(title(entry.agent, entry.pane)) { model.select(pane: entry.pane) }
            }
            if panes.isEmpty { Text("No Claude in this window") }
        } label: {
            HStack(spacing: 7) {
                Text(agent.flatMap { a in pane.map { title(a, $0) } } ?? "Claude")
                    .font(Look.bodyStrong)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .medium)).foregroundStyle(.look(Look.muted))
            }
            .frame(maxWidth: 220, alignment: .leading)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("The chat you're talking to")
    }

    private func insert(_ words: String) {
        draft += (draft.isEmpty || draft.last?.isWhitespace == true ? "" : " ") + words
        focusRequest += 1
    }

    private func attach(_ urls: [URL]) {
        guard pane != nil else { return }
        let room = ReaderView.attachmentLimit - attachments.count
        let new = urls.filter { $0.isFileURL && !attachments.contains($0) }.prefix(max(0, room))
        guard !new.isEmpty else { if room <= 0 { NSSound.beep() }; return }
        withAnimation(.snappy(duration: 0.2)) { attachments.append(contentsOf: new) }
        focusRequest += 1
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Add up to \(ReaderView.attachmentLimit - attachments.count) more"
        panel.prompt = "Add"
        if panel.runModal() == .OK { attach(panel.urls) }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if pane == nil, startsClaude, !text.isEmpty {
            model.newSession(with: model.askedAI, in: windowID, message: text)
            draft = ""
            return
        }
        guard !text.isEmpty || !attachments.isEmpty, let pane else { return }
        if let question, attachments.isEmpty {
            question.reply(text)
            draft = ""
            return
        }
        if agent?.status == .waiting, !midMessage {
            // A box only the chat shows whole: go there, with what you typed still here.
            guard let ask = model.ask(in: pane), ask.takesWords || agent?.ai != nil else { return showInChat(pane) }
            // Answers to pick, not to write: the message goes once it's answered.
            guard ask.takesWords else {
                model.send(text, attaching: attachments, toPane: pane, focus: false)
                draft = ""
                attachments = []
                return
            }
            model.reply(text, attaching: attachments, to: ask, in: pane)
            draft = ""
            attachments = []
            return
        }
        seen()
        model.send(text, attaching: attachments, toPane: pane, focus: false)
        draft = ""
        attachments = []
        showAnswer = false
    }

    // MARK: Helpers

    private func title(_ agent: AgentSnapshot, _ pane: UUID) -> String {
        if let title = agent.title, !title.isEmpty { return title }
        if let tab = model.window(windowID)?.tab(containingPane: pane) { return model.title(ofPane: pane, in: tab) }
        return "Claude"
    }

    /// The chat itself, on this Claude.
    /// An answer that came too late: back in the field.
    private func takeBackDraft() {
        guard draft.isEmpty, attachments.isEmpty, let pane, let saved = model.readerDrafts.removeValue(forKey: pane) else { return }
        draft = saved.text
        attachments = saved.files
    }

    private func showInChat(_ pane: UUID) {
        if below { withAnimation(.snappy(duration: 0.2)) { model.pageChatHeight = 380 }; return }
        if !model.isReading(pane) { model.toggleReader(pane) }
        if let tab = model.window(windowID)?.tab(containingPane: pane) { model.open(tab.id) }
    }

    /// Esc, as you'd press it in Claude Code.
    private func interrupt(_ pane: UUID) {
        model.sessions.existing(pane)?.view.send(txt: "\u{1b}")
    }
}

/// What floats on a page: solid, so it reads on any site.
struct PageShape: View {
    var body: some View {
        Capsule().fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 25, y: 12).overlay(Capsule().strokeBorder(.look(Look.fieldEdge)))
    }
}

extension Attention { var isDone: Bool { if case .done = self { true } else { false } } }

extension AppModel {
    func hasClaude(_ pane: UUID) -> Bool { agents[pane] != nil }

    /// Every pane in the window running Claude.
    func claudePanes(in windowID: UUID) -> [(pane: UUID, agent: AgentSnapshot)] {
        (window(windowID)?.tabs ?? []).flatMap { tab in
            tab.paneIDs.compactMap { id in agents[id].map { (pane: id, agent: $0) } }
        }
    }

    /// The Claude the message field on a page talks to: the one in the tab you're on (highlighted in the
    /// sidebar), and no other, so a message never goes to a chat you don't see marked.
    func seamlessPane(_ windowID: UUID) -> UUID? {
        guard let tab = window(windowID)?.activeTab else { return nil }
        return ([tab.focusedPaneID] + tab.paneIDs).first { agents[$0] != nil }
    }
}
