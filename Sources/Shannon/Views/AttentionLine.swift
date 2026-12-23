import SwiftUI
import AtlastKit
import ShannonCore

/// The one place for what an AI needs from you, right above the message field: a question, then a
/// permission, then what it's doing in a tab you're not watching, then that it's done. The most urgent
/// shows, alone. With the chat away from the page, the line still shows.
struct AttentionLine: View {
    /// In a chat, over a terminal, over a page's message field, or on a page without one.
    enum Place { case chat, terminal, page, alone
        var inChat: Bool { self == .chat || self == .terminal }
    }

    let windowID: UUID
    let model: AppModel
    let place: Place
    /// The pane it speaks for; nil: the one the page's message field talks to.
    var pane: UUID?
    /// Opens the full answer, where there's a place for it.
    var readAnswer: (() -> Void)?

    /// What Claude's own dialog asks, read off its screen while it waits.
    @State private var ask: ClaudeAsk?

    var body: some View {
        let shown = model.attention(in: windowID, pane: speaker, place: place)
        ZStack {
            switch shown {
            case .question(let question, let more):
                QuestionBox(question: question, position: more, mine: question.chat == speaker && place != .terminal && place != .alone && speaker.map(model.hasClaude) == true,
                            floats: floats, windowID: windowID, model: model)
            case .waiting(let pane):
                WaitingLine(ask: ask, name: (model.agents[pane]?.ai ?? .claude).name, isClaude: model.agents[pane]?.ai == nil,
                            fallback: model.agents[pane]?.waitingFor, floats: floats, pick: { pick($0, in: pane) }, open: { openChat(pane) })
            case .working(let work):
                SayPill {
                    HStack(spacing: 10) {
                        VoiceRing(mode: .working).frame(width: 14, height: 14)
                        Text(work.doing).lineLimit(1).truncationMode(.tail)
                    }
                } buttons: {
                    Button("Watch") { model.atlast(windowID).watch(work) }.buttonStyle(.look(.plain, height: 28))
                    if place == .alone { Button("Open chat") { openChat(work.chat) }.buttonStyle(.look(.quiet, height: 28)) }
                }
            case .done(let pane):
                SayPill {
                    HStack(spacing: 10) {
                        VoiceRing(mode: .done).frame(width: 14, height: 14)
                        Text(doneText(pane)).lineLimit(1).truncationMode(.tail)
                    }
                } buttons: {
                    Button("Read answer") { if let readAnswer { readAnswer() } else { openChat(pane) } }.buttonStyle(.look(.plain, height: 28))
                    LookIcon("xmark", "Dismiss", size: 11) { model.markSeen(pane: pane) }
                }
            case .nothing: EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.snappy(duration: 0.22), value: shown)
        .accessibilityElement(children: .contain)
        .task(id: shown.waitingPane) {
            ask = nil
            guard let pane = shown.waitingPane else { return }
            while !Task.isCancelled {
                let now = model.sessions.existing(pane)?.openDialog(waiting: true)?.ask
                if now != ask { ask = now }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private var speaker: UUID? { pane ?? model.speaker(in: windowID) }
    /// Over a page or a terminal: a shadow sets it apart.
    private var floats: Bool { place != .chat }

    private func pick(_ option: DialogOption, in pane: UUID) {
        guard let ask else { return }
        model.pickDialogOption(option, from: ask.current, seen: ask, in: pane)
    }

    private func openChat(_ pane: UUID?) {
        guard let pane, let tab = model.window(windowID)?.tab(containingPane: pane) else { return }
        if !model.isReading(pane) { model.toggleReader(pane) }
        model.open(tab.id)
    }

    /// What came out of it, if that's been summed up; else who's done.
    private func doneText(_ pane: UUID) -> String {
        guard let path = model.agents[pane]?.transcriptPath, let pills = OutcomeStore.shared.latest(path: path), let first = pills.first else {
            return "\((model.agents[pane]?.ai ?? .claude).name) is done"
        }
        return pills.count > 1 ? pills.map(\.label).joined(separator: ", ") : [first.label, first.detail].compactMap { $0 }.joined(separator: " ")
    }
}

// MARK: - A question

/// What an AI needs from you: the yellow circle, the question, what it means, and under them how to answer.
struct AskCard<Rest: View>: View {
    let question: String
    var detail: String?
    /// The chat it comes from, when that's not the one you're in.
    var from: String?
    var position: (Int, Int)?
    var floats = false
    @ViewBuilder let rest: Rest

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                AskWords(question: question, detail: detail, from: from)
                Spacer(minLength: 0)
                if let position, position.1 > 1 { Text("\(position.0) of \(position.1)").font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize() }
            }
            rest
        }
        .padding(16)
        .modifier(AskBox(floats: floats))
    }
}

/// The circle and the words.
private struct AskWords: View {
    let question: String
    let detail: String?
    /// The command or the file it's about, as it is.
    var subject: String?
    var from: String?
    var lines: Int?

    var body: some View {
        VoiceRing(mode: .needsYou).frame(width: 22, height: 22)
        VStack(alignment: .leading, spacing: 2) {
            if let from { Text(from).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1) }
            Text(question).font(Look.readingStrong).foregroundStyle(.look(Look.text)).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(lines).truncationMode(.middle)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            if let subject {
                Text(subject).font(Look.code).foregroundStyle(.look(Look.muted)).lineLimit(lines).truncationMode(.middle)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 1)
        .textSelection(.enabled)
    }
}

private struct AskBox: ViewModifier {
    let floats: Bool
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.large, style: .continuous)
        content.background(shape.fill(.look(Look.needsBox)).shadow(color: .black.opacity(floats ? 0.35 : 0), radius: 25, y: 12))
            .overlay { if floats { shape.strokeBorder(.look(Look.fieldEdge)) } }
    }
}

/// The same over a page, in one line where it fits: the question, then no and yes.
private struct AskBar<Buttons: View>: View {
    let question: String
    var detail: String?
    var subject: String?
    let floats: Bool
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                AskWords(question: question, detail: detail, subject: subject, lines: 1)
                Spacer(minLength: 12)
                HStack(spacing: 12) { buttons }
            }
            .padding(12)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) { AskWords(question: question, detail: detail, subject: subject, lines: 4); Spacer(minLength: 0) }
                HStack(spacing: 8) { Spacer(minLength: 0); buttons }
            }
            .padding(16)
        }
        .modifier(AskBox(floats: floats))
    }
}

/// An AI's own dialog over a page: allow it or not, or pick an answer.
private struct WaitingLine: View {
    let ask: ClaudeAsk?
    let name: String
    let isClaude: Bool
    let fallback: String?
    let floats: Bool
    let pick: (DialogOption) -> Void
    let open: () -> Void

    var body: some View {
        if let ask, ask.isPermission, ask.runs || isClaude, let allow = ask.allow, let refuse = ask.refuse {
            if let subject = ask.subject {
                // The command or the file always shows: nobody says yes to what they can't see. All of it is in the chat.
                AskBar(question: ask.question, detail: ask.meaning, subject: ask.runs || subject.contains("/") ? subject : nil, floats: floats) {
                    LookIcon("arrow.up.left.and.arrow.down.right", "Show all of it in the chat", size: 12, action: open)
                    Button("Not now") { pick(refuse) }.buttonStyle(.look)
                    Button(ask.yes) { pick(allow) }.buttonStyle(.look(.main))
                }
                .help(subject)
            } else {
                // A plan, a tool of another app: what it's about is over the question, in the chat.
                AskBar(question: ask.title, floats: floats) { Button("Answer in chat", action: open).buttonStyle(.look(.main)) }
            }
        } else if let ask, !ask.options.isEmpty {
            ChoiceBox(ask: ask, floats: floats, pick: pick)
        } else {
            AskBar(question: fallback.map { isClaude ? "Claude is waiting for \($0)" : "\(name) asks: \($0)" } ?? "\(name) is asking you something", floats: floats) {
                Button("Answer in chat", action: open).buttonStyle(.look(.main))
            }
        }
    }
}

/// An AI's own question: its answers to click, and the message field below for other words.
struct ChoiceBox: View {
    let ask: ClaudeAsk
    /// Leaving it without picking ("Skip", "Back"), where it says a key does that.
    var leave: KeyHint?
    var floats = false
    var press: (KeyHint) -> Void = { _ in }
    let pick: (DialogOption) -> Void

    var body: some View {
        AskCard(question: ask.title, detail: ask.note, floats: floats) {
            AnswerGrid {
                ForEach(ask.options.filter(\.submits), id: \.number) { option in
                    AnswerButton(option.label, detail: ask.details[option.number], marked: option.number == ask.current) { pick(option) }
                }
            }
            if ask.ownWords != nil || leave != nil {
                HStack(spacing: 12) {
                    if ask.ownWords != nil { Text("Or type an answer below.").font(Look.body).foregroundStyle(.look(Look.muted)) }
                    Spacer(minLength: 0)
                    if let leave { Button(leave.label) { press(leave) }.buttonStyle(.look(.quiet, height: 28)) }
                }
            }
        }
    }
}

/// Something Claude wants to do, in the chat: what it's for, all of the command, and every way to answer.
struct CommandBox: View {
    let ask: ClaudeAsk
    let pick: (DialogOption) -> Void

    var body: some View {
        AskCard(question: ask.question, detail: ask.meaning) {
            if let command = ask.subject {
                ScrollView {
                    Text(command).font(Look.code).foregroundStyle(.look(Look.muted)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 160)
                .fixedSize(horizontal: false, vertical: true)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.card)))
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { answers; Spacer(minLength: 8); always }
                VStack(alignment: .leading, spacing: 8) { HStack(spacing: 8) { answers }; always.padding(.leading, -14) }
            }
        }
    }

    @ViewBuilder private var answers: some View {
        if let allow = ask.allow { Button(ask.yes) { pick(allow) }.buttonStyle(.look(.main)) }
        if let refuse = ask.refuse { Button("Not now") { pick(refuse) }.buttonStyle(.look) }
    }

    /// Yes from now on, in the one way it offers, or in one of a few.
    @ViewBuilder private var always: some View {
        let ways = ask.alsoAllow
        if ways.count == 1 {
            // In its own words: "Always allow git push *" is more than this one command.
            Button { pick(ways[0]) } label: { Text(Self.short(whole(ways[0]))).truncationMode(.middle).frame(maxWidth: 300).fixedSize(horizontal: true, vertical: false) }
                .buttonStyle(.look(.quiet)).help(whole(ways[0]))
        } else if ways.count > 1 {
            Menu("Always allow…") { ForEach(ways, id: \.number) { way in Button(Self.short(whole(way))) { pick(way) } } }
                .menuStyle(.button).buttonStyle(.look(.quiet)).fixedSize()
        }
    }

    private func whole(_ option: DialogOption) -> String { [option.label, ask.details[option.number]].compactMap { $0 }.joined(separator: " ") }

    /// "Yes, and don't ask again for: rm *" → "Always allow rm *".
    static func short(_ label: String) -> String {
        var text = label
        for lead in ["Yes, and ", "Yes, "] where text.hasPrefix(lead) { text.removeFirst(lead.count); break }
        if let dot = text.range(of: " · ") { text = String(text[..<dot.lowerBound]) }
        for lead in ["don't ask again for: ", "don’t ask again for: ", "don't ask again for ", "don’t ask again for "] where text.hasPrefix(lead) { text = "always allow " + text.dropFirst(lead.count); break }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// A question from Claude in the browser. Its own words go in the message field below, if that's the same chat.
private struct QuestionBox: View {
    let question: BrowserQuestion
    let position: (Int, Int)?
    let mine: Bool
    let floats: Bool
    let windowID: UUID
    let model: AppModel

    var body: some View {
        AskCard(question: question.text, detail: question.detail, from: question.chat == model.speaker(in: windowID) ? nil : question.title, position: position, floats: floats) {
            if !question.choices.isEmpty {
                AnswerGrid {
                    ForEach(question.choices) { choice in AnswerButton(choice.title, profile: choice.profile) { question.answer(choice) } }
                }
            }
            // A code: its own field, where macOS offers the one Messages just got.
            let field = !question.permission && (!mine || WordsField.asksForCode(question))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { if field { WordsField(question: question) } else { hint }; Spacer(minLength: 8); buttons.fixedSize() }
                VStack(alignment: .leading, spacing: 8) { if field { WordsField(question: question) } else { hint }; HStack(spacing: 8) { buttons.fixedSize() } }
                // Several sites, in a narrow chat.
                VStack(alignment: .leading, spacing: 8) { if field { WordsField(question: question) } else { hint }; buttons }
            }
        }
    }

    @ViewBuilder private var hint: some View {
        if !question.permission {
            Text(question.choices.isEmpty ? "Type your answer below." : "Or type an answer below.").font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize()
        }
    }

    @ViewBuilder private var buttons: some View {
        if question.pages.count == 1 {
            Button("Show the page") { model.atlast(windowID).showPage(of: question) }.buttonStyle(.look(.quiet))
        } else {
            // A question about several pages: a button for each, by its site.
            ForEach(Array(question.pages.enumerated()), id: \.element.id) { index, page in
                Button("Show \(page.site)") { model.atlast(windowID).showPage(of: question, at: index) }.buttonStyle(.look(.quiet))
            }
        }
        Button("Not now") { question.dismiss() }.buttonStyle(.look)
    }
}

/// An answer in words, where the message field below is for another chat, or there's none.
private struct WordsField: View {
    let question: BrowserQuestion
    @State private var words = ""

    /// It asks for a code sent by text or email, or from an app.
    static func asksForCode(_ question: BrowserQuestion) -> Bool {
        let text = (question.text + " " + (question.detail ?? "")).lowercased()
        return ["code", "passcode", "verification", "2fa", "one-time", "otp"].contains { text.contains($0) }
    }

    var body: some View {
        let code = Self.asksForCode(question)
        LookField(code ? "Code" : question.choices.isEmpty ? "Your answer" : "Or type an answer", text: $words) { send() }
            .textContentType(code ? .oneTimeCode : nil)
            .onChange(of: words) { before, now in
                // Filled in one go (macOS's suggestion from Messages, or a paste): sent as it is.
                let digits = now.filter(\.isNumber)
                if code, now.count - before.count >= 4, digits.count >= 4, digits.count <= 8, digits.count == now.filter({ !$0.isWhitespace }).count { send() }
            }
            .frame(maxWidth: code ? 180 : 260)
    }

    private func send() {
        let answer = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if !answer.isEmpty { question.reply(answer); words = "" }
    }
}

/// Answers, two to a row.
private struct AnswerGrid<Answers: View>: View {
    @ViewBuilder let answers: Answers
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(minimum: 120), spacing: 8), GridItem(.flexible(minimum: 120), spacing: 8)], spacing: 8) { answers }
    }
}

private struct AnswerButton: View {
    let title: String
    let detail: String?
    let profile: String?
    /// The one ⏎ picks.
    let marked: Bool
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, detail: String? = nil, profile: String? = nil, marked: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.detail = detail; self.profile = profile; self.marked = marked; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let profile { AtlastHost.profileBadge(profile, size: 20) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(2)
                    if let detail { Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(3) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).brightness(hovering ? 0.04 : 0))
            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.muted), lineWidth: 1.5).opacity(marked ? 1 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
    }
}

// MARK: - What shows

enum Attention: Equatable {
    case question(BrowserQuestion, (Int, Int)?)
    case waiting(UUID)
    case working(BrowserWork)
    case done(UUID)
    case nothing

    @MainActor var waitingPane: UUID? { if case .waiting(let pane) = self { pane } else { nil } }

    nonisolated static func == (a: Attention, b: Attention) -> Bool {
        switch (a, b) {
        case (.question(let x, let i), .question(let y, let j)): x.id == y.id && i?.0 == j?.0 && i?.1 == j?.1
        case (.waiting(let x), .waiting(let y)): x == y
        case (.working(let x), .working(let y)): x == y
        case (.done(let x), .done(let y)): x == y
        case (.nothing, .nothing): true
        default: false
        }
    }
}

extension AppModel {
    /// The pane a window's line speaks for: the Claude you'd talk to, else the pane you're in.
    func speaker(in windowID: UUID) -> UUID? { seamlessPane(windowID) ?? window(windowID)?.activeTab?.focusedPaneID }

    /// The most urgent thing about a pane's Claude, or a question from any Claude with nowhere else to ask.
    func attention(in windowID: UUID, pane: UUID?, place: AttentionLine.Place) -> Attention {
        let all = AtlastHost.questions
        let mine = all.filter { $0.chat == pane && pane != nil }
        // A question whose chat isn't on screen here shows in the one you're in, with its name. On a page
        // there's only one line, so it takes them all.
        let onScreen = place.inChat ? Set(window(windowID)?.activeTab?.paneIDs ?? []) : []
        let others = !place.inChat || pane == speaker(in: windowID)
            ? all.filter { q in q.chat != pane && (q.chat.map { !onScreen.contains($0) } ?? true) } : []
        let questions = mine + others
        let agent = pane.flatMap { agents[$0] }
        let work = AtlastHost.work.first { $0.chat == pane && pane != nil && !(stage(windowID).showsPage && atlast(windowID).isWatching($0)) }
        switch AttentionKind.pick(question: !questions.isEmpty,
                                  waiting: !place.inChat && agent?.status == .waiting, // in the chat, the whole dialog shows
                                  // In the chat, what it does is at the end of it; over its message field, PageChat says it.
                                  working: work != nil && (place == .terminal || place == .alone),
                                  done: !place.inChat && agent?.status == .idle && pane.map(attentionPanes.contains) == true) {
        case .question: return .question(questions[0], questions.count > 1 ? (1, questions.count) : nil)
        case .waiting: return .waiting(pane!)
        case .working: return .working(work!)
        case .done: return .done(pane!)
        case .nothing: return .nothing
        }
    }
}
