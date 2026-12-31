import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

// What the chat is made of: your messages at the right, what Claude changed, its answers, and its steps in words.

/// One turn: what you asked, the files it changed, the answer, the steps before it (folded to a line unless
/// opened) and how long it took. While Claude works the steps come first, as they happen.
struct TurnView: View, Equatable {
    let turn: Conversation.Turn
    /// What woke Claude, when nobody wrote; empty when the row before says it.
    let news: [String]
    let live: Bool
    /// The steps folded, as the chat shows them unless you ask for them ("Show Steps").
    let focus: Bool
    let workOpen: Bool
    let openTools: Set<String>
    let toggleWork: () -> Void
    let toggleTool: (String) -> Void
    /// False when the message is shown as its section's (sticky) header instead.
    var showsPrompt = true
    /// Nothing came after it yet.
    var isLast = false
    /// It waits for your yes.
    var asks = false
    /// To make a change, in words that don't show it: another AI's question. Claude's own box has its lines.
    var asksUnseen = false
    /// The zoom it was drawn at: a change redraws it (it's otherwise skipped when equal).
    var zoom = ReaderZoom.shared.scale
    /// Told where its answer starts.
    var frames: ReaderView.FrameBox?
    /// What its AI asked linked chats meanwhile.
    var linked: [LinkedAsk] = []
    var model: AppModel?
    /// How many of its last steps are drawn: a turn of hundreds (a long ChatGPT run) drew them all
    /// again with each new one, most of a CPU, and made a list tens of thousands of points tall.
    @State private var shownSteps = TurnView.stepPage
    static let stepPage = 100

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.turn == b.turn && a.news == b.news && a.showsPrompt == b.showsPrompt && a.zoom == b.zoom && a.live == b.live && a.isLast == b.isLast && a.asks == b.asks && a.asksUnseen == b.asksUnseen
            && a.focus == b.focus && a.workOpen == b.workOpen && a.openTools == b.openTools && a.linked == b.linked
    }

    var body: some View {
        // Steps to show: a line Claude's app wrote isn't one.
        let steps = turn.work.contains { switch $0 { case .tool, .text: true; default: false } }
        let first = live || asks || !focus
        // What it does now shows at the end of the chat, and what it asks in its own box.
        let early = isLast && !workOpen && turn.nothingDoneYet
        // Told in the steps, when they're open above the rest.
        let told = steps && first && workOpen
        VStack(alignment: .leading, spacing: ReaderStyle.gap) {
            header
            if steps, first, !early { work(all: true) }
            let changes = FileChange.group(turn.steps)
            if !changes.isEmpty, !told { FilesCard(changes: changes, showCode: !focus, asks: asksUnseen, openTools: openTools, toggle: toggleTool) }
            // What Claude asked you, with what it wrote first, stays; so do messages you sent while it worked.
            if !told {
                ForEach(turn.asked) { AskedView(asked: $0) }
                ForEach(Array(turn.messagesWithImages.enumerated()), id: \.offset) { _, m in MidTurnMessage(text: m.text, images: m.images) }
            }
            if let model { ForEach(linked) { LinkedAskBox(ask: $0, model: model) } }
            if asks, !told { ForEach(Array(turn.saidLast.enumerated()), id: \.offset) { _, text in MarkdownView(text: text) } }
            ForEach(Array(turn.answer.enumerated()), id: \.offset) { i, text in MarkdownView(text: text).modifier(AnswerTop(box: i == 0 ? frames : nil, turn: turn.id)) }
            // What its app said beside the answer: a command's result, a limit, a lost connection.
            if !told { ForEach(Array(turn.notes.enumerated()), id: \.offset) { _, note in NoteRow(text: note.text, isError: note.isError) } }
            if steps, !first, !early { work(all: false) }
            if !live, let cut = turn.cutShort {
                Text(cut == .refused ? "You said no." + (isLast ? " Claude is waiting for what to do instead." : "") : "You stopped it here.")
                    .font(Theme.reader(14)).foregroundStyle(.look(Look.muted))
            }
            if !live, let took = turn.duration {
                Text("Took " + StepWords.time(took)).font(Theme.reader(13)).foregroundStyle(.look(Look.faint))
                    .help(turn.endedAt.map { "Done at " + $0.formatted(date: .omitted, time: .shortened) } ?? "")
            }
        }
    }

    @ViewBuilder private var header: some View {
        switch turn.kind {
        case .prompt(let text):
            if showsPrompt { MessageBubble(turn: turn, text: text) }
        case .notice:
            if !news.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: news.contains(where: QuietChat.isTrouble) ? "exclamationmark.circle" : "checkmark").font(Theme.reader(12, .medium))
                    Text(QuietChat.oneLine(news)).lineLimit(1).truncationMode(.tail)
                }
                .font(Theme.reader(13))
                .foregroundStyle(.look(Look.muted))
                .help(news.count > 1 ? news.joined(separator: "\n") : "")
                .accessibilityElement(children: .combine)
            }
        case .compacted where turn.byItself:
            EmptyView()
        case .compacted:
            HStack(spacing: 10) {
                Rectangle().fill(.look(Look.hairline)).frame(height: 1)
                Text("Earlier messages summed up").font(Theme.reader(12)).foregroundStyle(.look(Look.faint)).fixedSize()
                    .help("The conversation got long, so Claude keeps a summary of what came before")
                Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            }
        }
    }

    /// `all`: your messages and its app's lines among the steps too, which are otherwise shown on their own.
    private func work(all: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            StepsLine(words: turn.workSummary, open: workOpen, toggle: toggleWork)
            if workOpen {
                VStack(alignment: .leading, spacing: 2) {
                    let work = turn.work
                    let hidden = max(0, work.count - shownSteps)
                    if hidden > 0 {
                        LookLink("Show \(min(hidden, Self.stepPage * 2)) earlier steps", font: Theme.reader(13)) { shownSteps += Self.stepPage * 2 }
                            .help("\(hidden) steps before these").padding(.bottom, 6)
                    }
                    // By index, so a new step adds a row and the others stay as they are.
                    ForEach(work.indices.dropFirst(hidden), id: \.self) { i in
                        StepView(step: work[i], live: live, showCode: !focus, all: all, openTools: openTools, toggleTool: toggleTool).equatable()
                    }
                }
                .padding(.leading, 20)
                .transition(.opacity)
            }
        }
    }
}

/// Notes where a turn's answer starts, from the top of the whole conversation: scrolling doesn't change it.
private struct AnswerTop: ViewModifier {
    let box: ReaderView.FrameBox?
    let turn: Int

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(ReaderView.whole)).minY } action: { [box, turn] in box?.answers[turn] = $0 }
            .onDisappear { [box, turn] in box?.answers[turn] = nil }
    }
}

/// "› Ran the tests, changed 1 file": a click shows each step.
private struct StepsLine: View {
    let words: String
    let open: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(Theme.reader(10, .semibold)).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 12)
                Text(words).lineLimit(1).truncationMode(.tail)
            }
            .font(Theme.reader(13))
            .foregroundStyle(.look(hovering ? Look.text : Look.muted))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help(open ? "Hide the steps" : "Show each step")
    }
}

/// The last line while Claude works: the circle, what it does, and for how long.
struct DoingLine: View {
    let doing: String
    let since: Date

    var body: some View {
        HStack(spacing: 10) {
            VoiceRing(mode: .working).frame(width: 22 * ReaderZoom.shared.scale, height: 22 * ReaderZoom.shared.scale)
            Text(doing).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.tail)
            // The circle moves in the window server; only the time, once a second, is drawn here.
            TimelineView(.periodic(from: since, by: 1)) { ctx in
                Text(StepWords.clock(ctx.date.timeIntervalSince(since))).monospacedDigit().foregroundStyle(.look(Look.faint)).fixedSize()
            }
        }
        .font(Theme.reader(13))
        .accessibilityElement(children: .combine)
    }
}

/// What Claude wrote before it asked you something, and your answer once you gave one.
private struct AskedView: View {
    let asked: Conversation.Asked

    var body: some View {
        VStack(alignment: .leading, spacing: ReaderStyle.gap) {
            ForEach(Array(asked.text.enumerated()), id: \.offset) { _, text in MarkdownView(text: text) }
            if !asked.answers.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(asked.answers.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.question).font(Theme.reader(13)).foregroundStyle(.look(Look.muted))
                            Text(item.answer).font(Theme.reader(14, .medium)).foregroundStyle(.look(Look.text))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(Look.hairline)))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Your message

/// Its first view at the right, as wide as it needs and never most of the way across, so you see who said what;
/// the second beside it.
private struct AtRight: Layout {
    static let most = 0.84

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 700
        return CGSize(width: width, height: subviews[0].sizeThatFits(ProposedViewSize(width: width * Self.most, height: nil)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let room = ProposedViewSize(width: bounds.width * Self.most, height: nil), size = subviews[0].sizeThatFits(room)
        subviews[0].place(at: CGPoint(x: bounds.maxX - size.width, y: bounds.minY), proposal: room)
        if subviews.count > 1 {
            subviews[1].place(at: CGPoint(x: bounds.maxX - size.width - 10, y: bounds.minY + min(size.height, 42) / 2), anchor: .trailing, proposal: .unspecified)
        }
    }
}

/// Your message. A long one shows its first lines (so it doesn't cover the conversation while it stays on top of
/// what followed); a click shows all of it. Its time shows under the pointer.
struct MessageBubble: View {
    let text: String
    /// Previews of the files that went with it: what you attached, or where Claude Code
    /// says the images came from.
    var files: [URL] = []
    var images = 0
    var startedAt: Date?
    /// Sent, not yet in Claude's files.
    var dimmed = false
    /// Another chat sent it: a line around it instead of yours, and who above.
    var sender: ChatLink.Sender?
    @State private var expanded = false

    init(turn: Conversation.Turn, text: String) {
        self.text = text; images = turn.images; startedAt = turn.startedAt; sender = turn.sender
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
        // message taller than the folded one.
        let long = report.map { $0.output.count > RunReportView.shownLines } ?? (fullHeight > Self.collapsedHeight + 6)
        let folded = long && !expanded
        AtRight {
            VStack(alignment: .trailing, spacing: 2) {
            if let sender { SenderLine(sender: sender) }
            VStack(alignment: .leading, spacing: 0) {
                // Never folded: two words under a picture were hidden behind "Show all".
                attached.padding(.horizontal, 14).padding(.top, 10).padding(.bottom, text.isEmpty ? 10 : -4)
                if !text.isEmpty { content(text, report: report)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, long ? 4 : 10)
                    // Its whole height, whatever the fold: measured, then clipped.
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                    // A run report shortens its own output instead.
                    .frame(maxHeight: folded && report == nil ? Self.collapsedHeight : nil, alignment: .top)
                    .clipped()
                    .overlay(alignment: .bottom) {
                        if folded && report == nil {
                            LinearGradient(colors: [back.opacity(0), back], startPoint: .top, endPoint: .bottom)
                                .frame(height: 36)
                                .allowsHitTesting(false)
                        }
                    }
                }
                if long { foldBar(text: text, report: report) }
            }
            .opacity(dimmed ? 0.6 : 1) // until Claude takes it
            .fixedSize(horizontal: false, vertical: true)
            .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(back))
            .clipShape(RoundedRectangle(cornerRadius: Look.large, style: .continuous))
            .overlay { if sender != nil { RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.edge)) } }
            .contentShape(.rect)
            .onTapGesture { if long { toggle() } }
            .modifier(PointerIf(on: long))
            .help(long ? (expanded ? "Click to shorten" : "Click to see all of it") : "")
            }
            if hovering, let startedAt {
                Text(startedAt, format: .dateTime.hour().minute()).font(Theme.reader(12)).foregroundStyle(.look(Look.faint)).fixedSize()
            }
        }
        .onHover { hovering = $0 }
    }

    private var back: Color { sender == nil ? .look(Look.raised) : Color(Theme.terminal) }

    private func toggle() { withAnimation(.snappy(duration: 0.2)) { expanded.toggle() } }

    @ViewBuilder private var attached: some View {
        let previews = previews
        // Images whose file isn't known (pasted from the clipboard) or is gone.
        let unseen = images - previews.count
        if !previews.isEmpty || unseen > 0 {
            VStack(alignment: .leading, spacing: 6) {
                if !previews.isEmpty { MessageFiles(files: previews) }
                if unseen > 0 {
                    Label("\(unseen) image\(unseen == 1 ? "" : "s")", systemImage: "photo")
                        .font(Theme.reader(13)).foregroundStyle(.look(Look.muted))
                }
            }
        }
    }

    @ViewBuilder private func content(_ text: String, report: RunReport?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // Plain prompts read as typed; pasted code and lists get formatted.
            if text.isEmpty {
                EmptyView()
            } else if let report {
                RunReportView(report: report, expanded: expanded)
            } else if text.contains("```") || text.contains("\n- ") || text.contains("\n1. ") {
                // Your own message: its code is what you sent, not something to run.
                MarkdownView(text: text).environment(\.readerActions, ReaderActions())
            } else {
                Text(AttributedString.linking(text))
                    .font(Theme.reader(14))
                    .lineSpacing(ReaderStyle.lineSpacing * ReaderZoom.shared.scale)
                    .foregroundStyle(.look(Look.text))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Under a long message: what's hidden, and the button that shows it.
    private func foldBar(text: String, report: RunReport?) -> some View {
        let label: String
        if expanded {
            label = "Show less"
        } else if let report {
            let hidden = report.output.count - RunReportView.shownLines
            label = "Show \(hidden) more line\(hidden == 1 ? "" : "s")"
        } else {
            let lines = text.components(separatedBy: "\n").count
            label = lines > 1 ? "Show all \(lines) lines" : "Show all"
        }
        return LookLink(label, font: Theme.reader(13), action: toggle).padding(.horizontal, 14).padding(.bottom, 10).padding(.top, 2)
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
/// command, and the first lines of its output; a click on the message shows the rest.
private struct RunReportView: View {
    let report: RunReport
    let expanded: Bool

    static let shownLines = 3

    private var icon: String {
        switch report.outcome {
        case .worked: "checkmark"
        case .failed: "xmark"
        case .stillRunning: "clock"
        case .stopped: "stop"
        }
    }

    var body: some View {
        let output = report.output
        let shown = expanded ? output : Array(output.prefix(Self.shownLines))
        let hidden = output.count - shown.count
        VStack(alignment: .leading, spacing: 8) {
            Label(report.headline, systemImage: icon)
                .font(Theme.reader(13, .medium))
                .foregroundStyle(.look(report.outcome == .failed ? Look.danger : Look.text))
            box { Text(report.command).foregroundStyle(.look(Look.text)) }
            if output.isEmpty {
                Text("It printed nothing.").font(Theme.reader(13)).foregroundStyle(.look(Look.muted))
            } else {
                box {
                    if let label = report.outputLabel, label != "Its output:" {
                        Text(label).font(Theme.reader(12)).foregroundStyle(.look(Look.faint)).padding(.bottom, 3)
                    }
                    Text(AttributedString.linking(shown.joined(separator: "\n"), inFull: true)).foregroundStyle(.look(Look.muted))
                    if hidden > 0 { Text("…").foregroundStyle(.look(Look.faint)) }
                }
            }
            ForEach(report.notes, id: \.self) { note in
                Text(note).font(Theme.reader(13)).foregroundStyle(.look(Look.muted))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func box<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .font(Theme.readerCode(12))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.card)))
    }
}

/// Messages waiting for Claude to take them, as they'll read once it has.
struct QueuedMessages: View {
    let messages: [ReaderView.PendingMessage]

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(messages) { m in MessageBubble(text: m.text, files: m.files, startedAt: m.at, dimmed: true) }
            Text(messages.count == 1 ? "In the queue" : "\(messages.count) in the queue")
                .font(Theme.reader(12)).foregroundStyle(.look(Look.faint)).help("Claude reads it as soon as it can")
        }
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
                        .clipShape(RoundedRectangle(cornerRadius: Look.small, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.hairline)))
                        .contentShape(.rect)
                        .onTapGesture { AppModel.openInItsApp(url.path) }
                        .pointerStyle(.link)
                        .help("Open " + url.lastPathComponent)
                }
            }
        }
        .scrollDisabled(files.count < 3)
        .padding(.vertical, 2)
    }
}

/// A message you sent while Claude worked, which it read mid-turn: as it looked in the queue.
private struct MidTurnMessage: View {
    let text: String
    let images: [String]

    var body: some View {
        MessageBubble(text: text, files: images.map { URL(fileURLWithPath: $0) }, images: images.count, startedAt: nil, dimmed: false)
    }
}

/// Something the AI's app said, not the AI: a command's result, a limit reached, a lost connection.
struct NoteRow: View {
    let text: String
    let isError: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle" : "info.circle")
                .font(Theme.reader(12, .medium))
                .foregroundStyle(.look(isError ? Look.danger : Look.muted))
            // Its columns line up only in the terminal's own letters.
            Text(AttributedString.linking(text))
                .font(text.contains("\n") ? Theme.readerCode(12) : Theme.reader(13))
                .foregroundStyle(.look(isError ? Look.text : Look.muted))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The steps

private struct StepView: View, Equatable {
    let step: Conversation.Step
    let live: Bool
    /// Changes start with their lines shown ("Show Steps"); a click flips one.
    let showCode: Bool
    let all: Bool
    let openTools: Set<String>
    let toggleTool: (String) -> Void
    var zoom = ReaderZoom.shared.scale

    /// With each new step, the ones before stay as they're drawn.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.step == b.step && a.live == b.live && a.showCode == b.showCode && a.all == b.all && a.openTools == b.openTools && a.zoom == b.zoom
    }

    var body: some View {
        switch step {
        case .text(let text):
            Text(MarkdownView.inline(text))
                .font(Theme.reader(13))
                .lineSpacing(3)
                .foregroundStyle(.look(Look.muted))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
        case .notice(let text):
            Text(text).font(Theme.reader(13)).foregroundStyle(.look(Look.faint)).padding(.vertical, 4)
        case .message(let text, let images):
            if all { MidTurnMessage(text: ChatLink.read(text).text, images: images).padding(.vertical, 8) }
        case .note(let text, let isError):
            if all { NoteRow(text: text, isError: isError).padding(.vertical, 6) }
        case .tool(let call):
            ToolRow(call: call, live: live, open: (showCode && !call.diff.isEmpty) != openTools.contains(call.id)) { toggleTool(call.id) }
        }
    }
}

/// One thing it did, in words, with the command or the folder beside; a click shows what came of it.
private struct ToolRow: View {
    let call: Conversation.ToolCall
    let live: Bool
    let open: Bool
    let toggle: () -> Void
    @State private var hovering = false
    @State private var showsAgent = false
    @Environment(\.readerActions) private var actions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    outcome.frame(width: 14)
                    Text(call.happened ? StepWords.did(call) : StepWords.doing(call))
                        .foregroundStyle(.look(hovering || open ? Look.text : Look.muted)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                    if let beside {
                        Text(beside).font(ToolKind(call.name) == .shell ? Theme.readerCode(12) : Theme.reader(13))
                            .foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(ToolKind(call.name) == .edit ? .head : .tail)
                    }
                    Spacer(minLength: 6)
                    if call.background { Text("beside the chat").foregroundStyle(.look(Look.faint)).fixedSize() }
                    LineCount(added: call.added, removed: call.removed)
                }
                .font(Theme.reader(13))
                .padding(.horizontal, 8)
                .frame(minHeight: Look.target)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)).opacity(hovering ? 1 : 0))
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .onHover { hovering = $0 }
            .help(open ? "Hide what came of it" : "Show what came of it")
            if open { details.padding(.leading, 30).padding(.trailing, 8).padding(.bottom, 8) }
            else if call.isError, let result = call.result {
                Text(result).font(Theme.reader(13)).foregroundStyle(.look(Look.danger)).lineLimit(1).padding(.leading, 30).padding(.bottom, 6)
            }
        }
        .padding(.horizontal, -8)
        .contextMenu {
            Button("Copy") { copy(call.summary) }
            if let path = filePath { FileItems(path: path) }
        }
    }

    /// What the words don't say: the command, the folder, what it looked for.
    private var beside: String? {
        switch ToolKind(call.name) {
        case .edit: return folder(call.path ?? call.summary, in: actions)
        case .read: return call.path.map { folder($0, in: actions) } ?? (call.summary.isEmpty ? nil : call.summary)
        case .agent, .question: return nil
        default: return call.summary.isEmpty || call.name == "WebFetch" || call.name == "Skill" ? nil : call.summary
        }
    }

    @ViewBuilder private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            if ToolKind(call.name) == .shell, !call.summary.isEmpty {
                Text(call.summary).font(Theme.readerCode(12)).foregroundStyle(.look(Look.text)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)))
            }
            if !call.diff.isEmpty { DiffView(lines: call.diff, more: call.diffMore, path: call.path ?? call.summary) }
            if let result = call.result, call.diff.isEmpty || call.isError {
                Text(AttributedString.linking(result, inFull: true)).font(Theme.readerCode(12)).foregroundStyle(.look(call.isError ? Look.danger : Look.muted))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 16) {
                if let path = filePath { LookLink("Open the file", font: Theme.reader(13)) { actions.openFile?(path) } }
                if let (agent, transcript) = actions.agent?(call.id) {
                    LookLink("See what it did", font: Theme.reader(13)) { showsAgent = true }
                        .popover(isPresented: $showsAgent, arrowEdge: .bottom) { SubagentPopover(agent: agent, transcriptPath: transcript) }
                }
            }
        }
    }

    @ViewBuilder private var outcome: some View {
        if call.result == nil, live {
            VoiceRing(mode: .working).frame(width: 14, height: 14)
        } else if call.result == nil {
            VoiceRing(mode: .quiet).frame(width: 14, height: 14) // waits for your yes, or was stopped
        } else {
            Image(systemName: call.isError ? "xmark" : "checkmark").font(Theme.reader(11, .medium)).foregroundStyle(.look(call.isError ? Look.danger : Look.faint))
        }
    }

    private var filePath: String? {
        guard ToolKind(call.name) == .edit || call.name == "Read" else { return nil }
        return AppModel.resolveFile(call.path ?? call.summary, in: actions.folder)?.0
    }

    private func copy(_ text: String) {
        NSPasteboard.copy(text)
    }
}

/// "+2 −2", without the half that's nothing.
private struct LineCount: View {
    let added: Int
    let removed: Int

    var body: some View {
        if added + removed > 0 {
            Text([added > 0 ? "+\(added)" : nil, removed > 0 ? "−\(removed)" : nil].compactMap { $0 }.joined(separator: " "))
                .monospacedDigit().foregroundStyle(.look(Look.muted)).fixedSize()
                .accessibilityLabel("\(added) lines added, \(removed) removed")
        }
    }
}

/// Every way to open a file Claude wrote about.
private struct FileItems: View {
    let path: String
    @Environment(\.readerActions) private var actions

    var body: some View {
        Button("Open Below") { actions.openFile?(path) }
        if AppModel.isWebPage(path) { Button("Open in Browser") { AppModel.openOutside(path) } }
        Button("Open in Its App") { AppModel.openInItsApp(path) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
    }
}

/// A file's folder as its project knows it ("src/cart"), not every folder on your Mac; nil at the project's top.
@MainActor private func folder(_ path: String, in actions: ReaderActions) -> String? {
    let dir = ((path as NSString).expandingTildeInPath as NSString).deletingLastPathComponent
    for top in [actions.project, actions.folder].compactMap({ $0 }) {
        if dir == top { return nil }
        if dir.hasPrefix(top + "/") { return String(dir.dropFirst(top.count + 1)) }
    }
    return dir.isEmpty ? nil : (dir as NSString).abbreviatingWithTildeInPath
}

// MARK: - What it changed

/// One file Claude changed in a turn: every edit to it, in order.
struct FileChange: Identifiable, Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.path == b.path && a.added == b.added && a.removed == b.removed && a.failed == b.failed && a.pending == b.pending
            && a.diffs.map(\.lines) == b.diffs.map(\.lines)
    }

    let path: String
    var added = 0
    var removed = 0
    /// One per edit: the lines kept for display, and how many more it had.
    var diffs: [(lines: [Conversation.DiffLine], more: Int)] = []
    var failed = false
    /// Not made yet: it's being made, or it waits for your yes.
    var pending = false
    var id: String { path }

    static func group(_ steps: [Conversation.Step]) -> [FileChange] {
        var changes: [FileChange] = []
        for step in steps {
            guard case .tool(let call) = step, ToolKind(call.name) == .edit, call.added + call.removed > 0 else { continue }
            let path = call.path ?? call.summary
            let i = changes.firstIndex { $0.path == path } ?? {
                changes.append(FileChange(path: path)); return changes.count - 1
            }()
            changes[i].added += call.added
            changes[i].removed += call.removed
            changes[i].diffs.append((call.diff, call.diffMore))
            if call.isError { changes[i].failed = true }
            if call.result == nil { changes[i].pending = true }
        }
        return changes
    }
}

/// The files a turn changed, in one card. A click shows the change beside the chat, or right here where the
/// project's own changes don't have it (sent since, or no project).
private struct FilesCard: View {
    let changes: [FileChange]
    let showCode: Bool
    /// It waits for your yes: a change it hasn't made shows its lines, which is what you say yes to.
    let asks: Bool
    let openTools: Set<String>
    let toggle: (String) -> Void
    @Environment(\.readerActions) private var actions
    @State private var all = false
    private static let few = 8

    private func key(_ change: FileChange) -> String { "code:" + change.path }
    private func isOpen(_ change: FileChange) -> Bool { (showCode || asks && change.pending) != openTools.contains(key(change)) }

    var body: some View {
        let shown = all || changes.count <= Self.few + 1 ? changes : Array(changes.prefix(Self.few))
        VStack(alignment: .leading, spacing: 0) {
            // Also over one file: nothing else says the change opens beside the chat.
            HStack(spacing: 8) {
                let files = "\(changes.count) file\(changes.count == 1 ? "" : "s")"
                Text(changes.contains(where: \.pending) ? "\(files) to change" : "\(files) changed").font(Theme.reader(13)).foregroundStyle(.look(Look.muted))
                Spacer(minLength: 0)
                if !changes.allSatisfy(\.pending) {
                    Button { see(changes[0], orOpen: changes) } label: { Label("See the changes", systemImage: "rectangle.split.2x1") }
                        .buttonStyle(.look(.quiet, height: 28)).help("Line by line, beside this chat")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .frame(minHeight: 36)
            .overlay(alignment: .bottom) { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
            ForEach(shown) { change in
                FileRow(change: change, folder: folder(change.path, in: actions), open: isOpen(change)) { see(change, orOpen: [change]) } flip: { toggle(key(change)) }
                if isOpen(change) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(change.diffs.enumerated()), id: \.offset) { _, diff in DiffView(lines: diff.lines, more: diff.more, path: change.path) }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
            }
            if shown.count < changes.count {
                Button("Show all \(changes.count)") { withAnimation(.snappy(duration: 0.2)) { all = true } }
                    .buttonStyle(.look(.quiet, height: 28)).padding(.horizontal, 2).frame(height: 36)
            }
        }
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
        .clipShape(RoundedRectangle(cornerRadius: Look.medium, style: .continuous))
    }

    /// Looking for a file's changes takes a moment: another click meanwhile isn't a second one.
    @State private var looking = false

    private func see(_ change: FileChange, orOpen here: [FileChange]) {
        guard !looking else { return }
        // Open here already: the click closes it.
        if here.contains(where: isOpen) { return here.filter(isOpen).forEach { toggle(key($0)) } }
        looking = true
        Task {
            defer { looking = false }
            if await actions.showChange?(change.path) == true { return }
            here.filter { !isOpen($0) }.forEach { toggle(key($0)) }
        }
    }
}

private struct FileRow: View {
    let change: FileChange
    let folder: String?
    let open: Bool
    let see: () -> Void
    let flip: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: see) {
            HStack(spacing: 8) {
                Text((change.path as NSString).lastPathComponent).font(Theme.reader(13, .semibold)).foregroundStyle(.look(Look.text))
                    .lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if let folder { Text(folder).foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(.head) }
                Spacer(minLength: 6)
                if change.failed { Image(systemName: "xmark").font(Theme.reader(11, .medium)).foregroundStyle(.look(Look.danger)).help("One of its changes didn’t go in") }
                LineCount(added: change.added, removed: change.removed)
            }
            .font(Theme.reader(13))
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(.look(Look.on).opacity(hovering ? 1 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help("Show what changed")
        .contextMenu {
            Button(open ? "Hide the Lines" : "Show the Lines Here", action: flip)
            Divider()
            FileItems(path: (change.path as NSString).expandingTildeInPath)
        }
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
                    Text("…").foregroundStyle(.look(Look.faint)).padding(.horizontal, 10)
                } else {
                    row(line, language: language, digits: digits)
                }
            }
            if more > 0 {
                Text("… \(more) more lines").foregroundStyle(.look(Look.faint)).padding(.horizontal, 10)
            }
        }
        .font(Theme.readerCode(12))
        .padding(.vertical, 6)
        .background(.look(Look.card))
        .clipShape(RoundedRectangle(cornerRadius: Look.small, style: .continuous))
        .contextMenu {
            Button("Copy the Changes") { copy(lines.filter { $0.kind != .gap }.map { line in
                (line.kind == .added ? "+" : line.kind == .removed ? "-" : " ") + line.text }) }
            Button("Copy the New Lines") { copy(lines.filter { $0.kind == .added }.map(\.text)) }
        }
    }

    private func copy(_ lines: [String]) {
        NSPasteboard.copy(lines.joined(separator: "\n"))
    }

    /// Line number, sign, the code in its colors, on a green or red row for added or removed lines.
    private func row(_ line: Conversation.DiffLine, language: String?, digits: Int) -> some View {
        let sign = switch line.kind { case .added: "+"; case .removed: "−"; default: " " }
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            // Monospaced: the number padded to the widest one keeps the code aligned.
            let number = line.number.map(String.init) ?? ""
            Text(String(repeating: " ", count: max(0, digits - number.count)) + number + (digits > 0 ? " " : ""))
                .foregroundStyle(.look(Look.faint))
            Text(sign + " ").foregroundStyle(.look(Look.muted))
            Text(line.text.isEmpty ? " " : SyntaxColors.highlight(line.text, language: language))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 1)
        .background(line.kind == .added ? Color(DiffColors.addedRow) : line.kind == .removed ? Color(DiffColors.removedRow) : .clear)
    }
}

/// The chat's own measures.
enum ReaderStyle {
    /// Between a message, what it changed, the answer…
    static let gap: CGFloat = 16
    /// Lines of the answer: 14 pt, one and a half apart.
    static let lineSpacing: CGFloat = 5
}
