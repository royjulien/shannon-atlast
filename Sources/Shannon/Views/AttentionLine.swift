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
                QuestionBox(question: question, position: more, mine: question.chat == speaker && place != .terminal && place != .alone && speaker.map(model.hasClaude) == true, windowID: windowID, model: model)
            case .waiting(let pane):
                WaitingLine(ask: ask, name: (model.agents[pane]?.ai ?? .claude).name, isClaude: model.agents[pane]?.ai == nil,
                            fallback: model.agents[pane]?.waitingFor, pick: { pick($0, in: pane) }, open: { openChat(pane) })
            case .working(let work):
                line(Look.claude) { Text(work.doing).lineLimit(1).truncationMode(.tail) } buttons: {
                    Button("Watch") { model.atlast(windowID).watch(work) }.buttonStyle(.look(.plain, height: 28))
                }
            case .done(let pane):
                line(Look.done) { Text(doneText(pane)).lineLimit(1).truncationMode(.tail) } buttons: {
                    Button("Read answer") { if let readAnswer { readAnswer() } else { openChat(pane) } }.buttonStyle(.look(.plain, height: 28))
                    LookIcon("xmark", "Dismiss", size: 11) { model.markSeen(pane: pane) }
                }
            case .nothing: EmptyView()
            }
        }
        .shadow(color: .black.opacity(place == .chat ? 0 : 0.25), radius: 14, y: 6)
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

    private func line<Words: View, Buttons: View>(_ color: NSColor, @ViewBuilder _ words: () -> Words, @ViewBuilder buttons: () -> Buttons) -> some View {
        AttentionRow(color: color, words: words, buttons: buttons)
    }

    private func pick(_ option: DialogOption, in pane: UUID) {
        guard let ask else { return }
        model.pickDialogOption(option, from: ask.current, seen: ask, in: pane)
    }

    private func openChat(_ pane: UUID) {
        guard let tab = model.window(windowID)?.tab(containingPane: pane) else { return }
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

/// A dot, words, and what you can do about it.
struct AttentionRow<Words: View, Buttons: View>: View {
    let color: NSColor
    @ViewBuilder let words: Words
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: 10) {
            LookDot(color)
            words.font(Look.body).foregroundStyle(.look(Look.text)).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) { buttons }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
    }
}

/// An AI's own dialog, in a line: allow it or not, or pick an answer.
private struct WaitingLine: View {
    let ask: ClaudeAsk?
    let name: String
    let isClaude: Bool
    let fallback: String?
    let pick: (DialogOption) -> Void
    let open: () -> Void

    var body: some View {
        if let ask, ask.isPermission, ask.runs || isClaude, let allow = ask.allow, let refuse = ask.refuse {
            AttentionRow(color: Look.needsYou) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ask.title)
                    if let subject = ask.subject { Text(subject).font(Look.code).lineLimit(2).truncationMode(.middle) }
                }
                .help(ask.subject ?? ask.title)
            } buttons: {
                LookIcon("arrow.up.left.and.arrow.down.right", "Show all of it in the chat", size: 12, action: open)
                Button("Don’t allow") { pick(refuse) }.buttonStyle(.look(.plain, height: 28))
                Button("Allow") { pick(allow) }.buttonStyle(.look(.main, height: 28))
            }
        } else if let ask, !ask.options.isEmpty {
            ChoiceBox(ask: ask, pick: pick)
        } else {
            AttentionRow(color: Look.needsYou) {
                Text(fallback.map { isClaude ? "Claude is waiting for \($0)" : "\(name) asks: \($0)" } ?? "\(name) is asking you something").lineLimit(2)
            } buttons: {
                Button("Answer in chat", action: open).buttonStyle(.look(.main, height: 28))
            }
        }
    }
}

/// An AI's own question: its answers to click, and the message field below for other words.
struct ChoiceBox: View {
    let ask: ClaudeAsk
    /// Leaving it without picking ("Skip", "Back"), where it says a key does that.
    var leave: KeyHint?
    var press: (KeyHint) -> Void = { _ in }
    let pick: (DialogOption) -> Void

    var body: some View {
        AskBox(title: ask.title, detail: ask.note, position: nil) {
            ForEach(ask.options.filter(\.submits), id: \.number) { option in
                AnswerButton(option.label, detail: ask.details[option.number], marked: option.number == ask.current) { pick(option) }
            }
        } footerContent: {
            let words = ask.ownWords != nil
            if words || leave != nil {
                HStack(spacing: 12) {
                    if words { Text("Or type an answer below.").font(Look.label).foregroundStyle(.look(Look.muted)) }
                    Spacer(minLength: 0)
                    if let leave { QuietButton(leave.label) { press(leave) } }
                }
            }
        }
    }
}

/// A command Claude wants to run, in the chat: all of it, what it's for, and every way to answer.
struct CommandBox: View {
    let ask: ClaudeAsk
    let pick: (DialogOption) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                LookDot(Look.needsYou)
                Text(ask.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.look(Look.text))
                Spacer(minLength: 0)
            }
            if let reason = ask.reason { Text(reason).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true) }
            if let command = ask.subject {
                ScrollView {
                    Text(command).font(Look.code).foregroundStyle(.look(Look.text)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
                .frame(maxHeight: 160)
                .fixedSize(horizontal: false, vertical: true)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.card)))
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { others; Spacer(minLength: 8); answers }
                VStack(alignment: .leading, spacing: 8) { others; HStack(spacing: 8) { Spacer(minLength: 0); answers } }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.raised)))
    }

    @ViewBuilder private var others: some View {
        ForEach(ask.alsoAllow, id: \.number) { option in
            let whole = [option.label, ask.details[option.number]].compactMap { $0 }.joined(separator: " ")
            Button { pick(option) } label: { Text(Self.short(whole)).truncationMode(.middle).frame(maxWidth: 380) .fixedSize(horizontal: true, vertical: false) }
                .buttonStyle(.look(.plain, height: 28)).help(whole)
        }
    }

    @ViewBuilder private var answers: some View {
        if let refuse = ask.refuse { Button("Don’t allow") { pick(refuse) }.buttonStyle(.look(.plain, height: 28)) }
        if let allow = ask.allow { Button("Allow") { pick(allow) }.buttonStyle(.look(.main, height: 28)) }
    }

    /// "Yes, and don't ask again for: rm *" → "Don't ask again for: rm *".
    static func short(_ label: String) -> String {
        var text = label
        for lead in ["Yes, and ", "Yes, "] where text.hasPrefix(lead) { text.removeFirst(lead.count); break }
        if let dot = text.range(of: " · ") { text = String(text[..<dot.lowerBound]) }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// A question from Claude in the browser. Its own words go in the message field below, if that's the same chat.
private struct QuestionBox: View {
    let question: BrowserQuestion
    let position: (Int, Int)?
    let mine: Bool
    let windowID: UUID
    let model: AppModel

    init(question: BrowserQuestion, position: (Int, Int)?, mine: Bool, windowID: UUID, model: AppModel) {
        self.question = question; self.position = position; self.mine = mine; self.windowID = windowID; self.model = model
    }

    var body: some View {
        AskBox(title: question.text, detail: question.detail, position: position, from: question.chat == model.speaker(in: windowID) ? nil : question.title) {
            ForEach(question.choices) { choice in AnswerButton(choice.title, profile: choice.profile) { question.answer(choice) } }
        } footerContent: {
            HStack(spacing: 12) {
                if !question.permission {
                    // A code: its own field, where macOS offers the one Messages just got.
                    if !mine || WordsField.asksForCode(question) { WordsField(question: question) }
                    else { Text(question.choices.isEmpty ? "Type your answer below." : "Or type an answer below.").font(Look.label).foregroundStyle(.look(Look.muted)) }
                }
                Spacer(minLength: 0)
                if question.pages.count == 1 {
                    QuietButton("Show the page", tint: VoiceRing.Mode.needsYou.ink()) { model.atlast(windowID).showPage(of: question) }
                } else {
                    // A question about several pages: a button for each, by its site.
                    ForEach(Array(question.pages.enumerated()), id: \.element.id) { index, page in
                        QuietButton("Show \(page.site)", tint: VoiceRing.Mode.needsYou.ink()) { model.atlast(windowID).showPage(of: question, at: index) }
                    }
                }
                QuietButton("Not now") { question.dismiss() }
            }
        }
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

struct QuietButton: View {
    let title: String
    /// A color of its own: "Show the page" is in the yellow of Needs you.
    var tint: Color?
    let action: () -> Void
    init(_ title: String, tint: Color? = nil, action: @escaping () -> Void) { self.title = title; self.tint = tint; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: tint == nil ? .medium : .semibold)).foregroundStyle(tint ?? Color(nsColor: Look.muted)).lineLimit(1).frame(height: 28).contentShape(.rect)
        }
        .buttonStyle(.pointer)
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
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)).brightness(hovering ? 0.04 : 0))
            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.done), lineWidth: 1.5).opacity(marked ? 0.8 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
    }
}

/// The question, its answers two to a row, and a line under them.
private struct AskBox<Answers: View, Footer: View>: View {
    let title: String
    let detail: String?
    let position: (Int, Int)?
    var from: String?
    @ViewBuilder let answers: Answers
    @ViewBuilder let footerContent: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                LookDot(Look.needsYou).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                VStack(alignment: .leading, spacing: 3) {
                    if let from { Text(from).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1) }
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
                    if let detail { Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 8)
                if let position, position.1 > 1 { LookKey("\(position.0) of \(position.1)") }
            }
            LazyVGrid(columns: [GridItem(.flexible(minimum: 120), spacing: 8), GridItem(.flexible(minimum: 120), spacing: 8)], spacing: 8) { answers }
            footerContent
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.raised)))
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
                                  working: work != nil,
                                  done: !place.inChat && agent?.status == .idle && pane.map(attentionPanes.contains) == true) {
        case .question: return .question(questions[0], questions.count > 1 ? (1, questions.count) : nil)
        case .waiting: return .waiting(pane!)
        case .working: return .working(work!)
        case .done: return .done(pane!)
        case .nothing: return .nothing
        }
    }
}
