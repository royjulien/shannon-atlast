import SwiftUI
import AtlastKit
import ShannonCore

/// The one place for what an AI needs from you, right above the message field: a question, then a
/// permission, then what it's doing in a tab you're not watching, then that it's done. The most urgent
/// shows, alone. On a page without the chat, it's over the page.
struct AttentionLine: View {
    /// In a chat, over a terminal, on a page that has the window to itself, or on one that shares it with the chat.
    enum Place { case chat, terminal, alone, shared
        var inChat: Bool { self == .chat || self == .terminal }
    }

    let windowID: UUID
    let model: AppModel
    let place: Place
    /// The pane it speaks for; nil: the one you're on.
    var pane: UUID?

    /// What Claude's own dialog asks, read off its screen while it waits.
    @State private var ask: ClaudeAsk?

    var body: some View {
        let shown = model.attention(in: windowID, pane: speaker, place: place)
        ZStack {
            switch shown {
            case .question(let question, let more):
                QuestionBox(question: question, position: more, floats: floats, windowID: windowID, model: model)
            case .waiting(let pane):
                WaitingLine(ask: ask, name: (model.agents[pane]?.ai ?? .claude).name, isClaude: model.agents[pane]?.ai == nil,
                            fallback: model.agents[pane]?.waitingFor, floats: floats, words: ask.map { model.typedAnswer(to: $0, in: pane) },
                            send: { if let ask { model.sendTypedAnswer(to: ask, in: pane) } }, pick: { pick($0, in: pane) }, open: { openChat(pane) })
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
            case .stuck(let command):
                AskBar(question: CommandWatch.Stuck.question, detail: command.why, floats: floats) {
                    Button("Keep waiting") { CommandWatch.shared.keepWaiting(for: command) }.buttonStyle(.look)
                    Button("Stop it") { CommandWatch.shared.stop(command) }.buttonStyle(.look(.main))
                }
                .help(command.shell.command)
            case .done(let pane):
                SayPill {
                    HStack(spacing: 10) {
                        VoiceRing(mode: .done).frame(width: 14, height: 14)
                        Text("\((model.agents[pane]?.ai ?? .claude).name) is done").lineLimit(1).truncationMode(.tail)
                    }
                } buttons: {
                    Button("Read answer") { openChat(pane) }.buttonStyle(.look(.plain, height: 28))
                    LookIcon("xmark", "Dismiss", size: 11) { model.markSeen(pane: pane) }
                }
            case .nothing: EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.snappy(duration: 0.22), value: shown)
        .animation(.snappy(duration: 0.22), value: model.foldedQuestions)
        .accessibilityElement(children: .contain)
        .task(id: shown.waitingPane) {
            ask = nil
            guard let pane = shown.waitingPane else { return }
            while !Task.isCancelled {
                // Gemini's sign-in is answered in its chat, where the card for it is.
                let now = model.sessions.existing(pane)?.openDialog(waiting: true).flatMap { $0.geminiSignIn == nil ? $0.ask : nil }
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
        // Beside the page you're on, which stays.
        if place == .alone { model.toggleChat(in: windowID) }
        model.open(tab.id)
    }
}

// MARK: - A question

/// What an AI needs from you: the yellow circle, the question, what it means, and under them how to answer.
struct AskCard<Rest: View>: View {
    let question: String
    var detail: String?
    var floats = false
    @ViewBuilder let rest: Rest

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                AskWords(question: question, detail: detail)
                Spacer(minLength: 0)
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
    var lines: Int?

    var body: some View {
        VoiceRing(mode: .needsYou).frame(width: 22, height: 22)
        VStack(alignment: .leading, spacing: 2) {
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
            .overlay { if floats { shape.strokeBorder(.look(Look.needsYou).opacity(0.45)) } }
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
    /// The answer being written in the card.
    let words: Binding<String>?
    let send: () -> Void
    let pick: (DialogOption) -> Void
    let open: () -> Void

    var body: some View {
        if let ask, ask.isPermission, ask.isPlain || isClaude, let allow = ask.allow, let refuse = ask.refuse {
            if let subject = ask.subject {
                // The command or the file always shows: nobody says yes to what they can't see. All of it is in the chat.
                AskBar(question: ask.question, detail: ask.about?.replacingOccurrences(of: "\n\n", with: " "), subject: ask.isPlain || subject.contains("/") ? subject : nil, floats: floats) {
                    LookIcon("arrow.up.left.and.arrow.down.right", "Show all of it in the chat", size: 12, action: open)
                    Button("Not now") { pick(refuse) }.buttonStyle(.look)
                    Button(ask.yes) { pick(allow) }.buttonStyle(.look(.main))
                }
                .help(subject)
            } else {
                // A plan, a tool of another app: what it's about is over the question, in the chat.
                AskBar(question: ask.title, floats: floats) { Button("Answer in chat", action: open).buttonStyle(.look(.main)) }
            }
        } else if let ask, ask.picksSeveral {
            AskBar(question: ask.title, floats: floats) { Button("Answer in chat", action: open).buttonStyle(.look(.main)) }
        } else if let ask, let words, !ask.options.isEmpty || ask.isSimple {
            ChoiceBox(ask: ask, words: words, floats: floats, open: open, send: send, pick: pick)
        } else {
            AskBar(question: fallback.map { isClaude ? "Claude is waiting for \($0)" : "\(name) asks: \($0)" } ?? "\(name) is asking you something", floats: floats) {
                Button("Answer in chat", action: open).buttonStyle(.look(.main))
            }
        }
    }
}

/// An AI's own question: its answers to click, and where it takes your own words, a field for them as the last one.
struct ChoiceBox: View {
    let ask: ClaudeAsk
    @Binding var words: String
    /// Leaving it without picking ("Skip", "Back"), where it says a key does that.
    var leave: KeyHint?
    var floats = false
    var press: (KeyHint) -> Void = { _ in }
    /// Over a page or a terminal: opens the chat.
    var open: (() -> Void)?
    let send: () -> Void
    let pick: (DialogOption) -> Void

    var body: some View {
        AskCard(question: ask.title, detail: ask.note, floats: floats) {
            if !ask.wordsOnly {
                AnswerGrid {
                    ForEach(ask.options.filter(\.submits), id: \.number) { option in
                        AnswerButton(option.label, detail: ask.details[option.number], marked: option.number == ask.current && words.isEmpty) { pick(option) }
                    }
                }
            }
            if ask.ownWords != nil || ask.wordsOnly {
                AnswerField(prompt: ask.wordsOnly ? "Type your answer" : AnswerField.other, text: $words, marked: ask.ownWords?.number == ask.current, send: send)
                    .padding(.top, ask.wordsOnly ? 0 : -4) // as far from the answers as they are from each other
            }
            if open != nil || leave != nil {
                HStack(spacing: 12) {
                    Spacer(minLength: 0)
                    if let open { Button("Answer in chat", action: open).buttonStyle(.look(.quiet, height: 28)) }
                    if let leave { Button(leave.label) { press(leave) }.buttonStyle(.look(.quiet, height: 28)) }
                }
            }
        }
    }
}

/// Gemini has no way in yet: what works, and the key right here. Its own list offers a personal Google account first,
/// which Google turns away.
struct GeminiKeyCard: View {
    let ask: GeminiSignIn
    let useKey: (String) -> Void
    let pick: (DialogOption) -> Void
    @State private var key = ""

    private var detail: String {
        if let problem = ask.problem { return problem }
        return (ask.refusedPersonal ? "Google no longer takes personal accounts in Gemini’s app, also with Google AI Pro or Ultra. " : "")
            + "Make a key on Google’s site and paste it here. It stays on your Mac."
    }

    var body: some View {
        AskCard(question: ask.refusedPersonal ? "Google didn’t accept that account. Use a key instead" : ask.problem != nil ? "That didn’t work" : "Gemini needs a key", detail: detail) {
            HStack(spacing: 8) {
                LookField("Google API key", text: $key, height: 32, secret: true, submit: save)
                Button("Get one") { WebBrowser.openHere(AIProvider.google.apiKeyPage) }.buttonStyle(.look(.plain))
                Button("Use this key", action: save).buttonStyle(.look(.main)).disabled(trimmed.isEmpty)
            }
            HStack(spacing: 4) {
                if let google = ask.google {
                    Button("Sign in with a work account") { pick(google) }.buttonStyle(.look(.quiet, height: 28))
                        .help("For a company with Gemini Code Assist Standard or Enterprise")
                }
                if let vertex = ask.vertex { Button("Use Google Cloud") { pick(vertex) }.buttonStyle(.look(.quiet, height: 28)).help("Vertex AI, with a project of yours") }
            }
            .padding(.leading, -8)
        }
    }

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func save() {
        guard !trimmed.isEmpty else { return }
        useKey(trimmed)
        key = ""
    }
}

/// Something Claude wants to do, in the chat: what it's for, all of the command, and every way to answer.
struct CommandBox: View {
    let ask: ClaudeAsk
    let pick: (DialogOption) -> Void

    var body: some View {
        AskCard(question: ask.question, detail: ask.about) {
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

/// A question from an AI in the browser: who asks, what it needs, what you do step by step, and the answers. The same
/// card in every window, on its page too, until you answer or fold it to a line. Your own words go in its last row.
private struct QuestionBox: View {
    let question: BrowserQuestion
    let position: (Int, Int)?
    let floats: Bool
    let windowID: UUID
    let model: AppModel

    private var atlast: AtlastWindow { model.atlast(windowID) }
    private var onItsPage: Bool { atlast.isShowing(question) && model.stage(windowID).showsPage }

    var body: some View {
        if model.foldedQuestions.contains(question.id) { folded.transition(.opacity) } else { card.transition(.opacity) }
    }

    private var folded: some View {
        SayPill {
            VoiceRing(mode: .needsYou).frame(width: 14, height: 14)
            Text(question.words.title).lineLimit(1).truncationMode(.tail)
        } buttons: {
            Button("Open") { model.foldedQuestions.remove(question.id) }.buttonStyle(.look(.plain, height: 28)).help("See what it needs")
            if onItsPage, atlast.watchesAITab { Button("Back to your page") { atlast.backToYourPage() }.buttonStyle(.look(.quiet, height: 28)) }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                VoiceRing(mode: .needsYou).frame(width: 18, height: 18)
                Text("Needs you").font(Look.labelStrong).foregroundStyle(VoiceRing.Mode.needsYou.ink()).fixedSize()
                if let profile = question.profile, !atlast.isIn(profile: profile) { AtlastHost.profileBadge(profile, size: 18) }
                Text(question.title).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if let position, position.1 > 1 { Text("\(position.0) of \(position.1)").font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize() }
                LookIcon("chevron.down", "Fold to one line", size: 12) { model.foldedQuestions.insert(question.id) }
            }
            .frame(height: 20)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(question.words.title).font(Look.readingStrong).foregroundStyle(.look(Look.text))
                    ForEach([question.words.rest, question.detail].compactMap { $0 }, id: \.self) {
                        Text($0).font(Look.body).foregroundStyle(.look(Look.text)).lineSpacing(2)
                    }
                }
                if !question.words.steps.isEmpty { steps }
            }
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            // One plain answer ("Done") is a button at the foot; a choice between several is a grid.
            let options = question.yes == nil ? question.choices.filter { $0 != question.no } : []
            if !options.isEmpty {
                AnswerGrid {
                    ForEach(options) { choice in AnswerButton(choice.title, profile: choice.profile) { question.answer(choice) } }
                }
            }
            // A code: its own field, where macOS offers the one Messages just got.
            let code = !question.permission && CodeField.isAsked(by: question)
            if !question.permission, !code {
                AnswerField(prompt: question.choices.isEmpty ? "Type your answer" : AnswerField.other, text: model.typedAnswer(to: question)) { model.sendTypedAnswer(to: question) }
                    .padding(.top, options.isEmpty ? 0 : -6) // as far from the answers as they are from each other
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { if code { CodeField(question: question) }; Spacer(minLength: 8); pageButtons.fixedSize(); answers.fixedSize() }
                VStack(alignment: .leading, spacing: 10) {
                    if code { CodeField(question: question) }
                    HStack(spacing: 8) { pageButtons.fixedSize(); Spacer(minLength: 8); answers.fixedSize() }
                }
                // Several sites, in a narrow chat.
                VStack(alignment: .leading, spacing: 8) { if code { CodeField(question: question) }; pageButtons; answers }
            }
        }
        .padding(16)
        .modifier(AskBox(floats: floats))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Needs you")
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(question.words.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)").font(Look.labelStrong).monospacedDigit().foregroundStyle(VoiceRing.Mode.needsYou.ink())
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(.look(Look.needsYou).opacity(0.16)))
                    Text(step).font(Look.body).foregroundStyle(.look(Look.text)).lineSpacing(2)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The way to its page; there, the way back.
    @ViewBuilder private var pageButtons: some View {
        if onItsPage {
            if atlast.watchesAITab {
                Button("Back to your page") { atlast.backToYourPage() }.buttonStyle(.look(.quiet))
                Button("Take over") { atlast.takeOverWatched() }.buttonStyle(.look(.quiet)).help("Make it your own tab. The AI can’t use it any more.")
            }
        } else if question.pages.count > 1 {
            // A question about several pages: a button for each, by its site.
            ForEach(Array(question.pages.enumerated()), id: \.element.id) { index, page in
                Button("Show \(page.site)") { atlast.showPage(of: question, at: index) }.buttonStyle(.look(.quiet))
            }
        }
    }

    /// No, then yes. Before you've been to its page, going there is what comes next.
    @ViewBuilder private var answers: some View {
        let goes = !onItsPage && question.pages.count == 1
        Button(question.no?.title ?? "Not now") { if let no = question.no { question.answer(no) } else { question.dismiss() } }.buttonStyle(.look)
        if let yes = question.yes { Button(yes.title) { question.answer(yes) }.buttonStyle(.look(goes ? .plain : .main)) }
        if goes { Button("Show the page") { atlast.showPage(of: question) }.buttonStyle(.look(.main)) }
    }
}

/// Your own words, as the last of the answers: where the AI's app has "Type something" or "Other".
struct AnswerField: View {
    static let other = "Something else"
    let prompt: String
    @Binding var text: String
    /// The one ⏎ picks in the AI's app.
    var marked = false
    /// Its own arrow; without, a button beside it sends.
    var hasArrow = true
    let send: () -> Void
    @FocusState private var focused: Bool
    @State private var hovering = false

    private var written: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TextField("", text: $text, axis: .vertical).textFieldStyle(.plain).lineLimit(1...6).font(Look.bodyOn).foregroundStyle(.look(Look.text))
                .focused($focused).onSubmit(send)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty { Text(prompt).font(Look.bodyOn).foregroundStyle(.look(Look.muted)).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
                }
                .accessibilityLabel(prompt)
                .padding(.vertical, 9)
            if written, hasArrow {
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(.look(Look.card))
                        .frame(width: 24, height: 24).background(Circle().fill(.look(Look.text))).contentShape(Circle())
                }
                .buttonStyle(.pointer).help("Send this answer").accessibilityLabel("Send this answer").padding(.vertical, 6)
            }
        }
        .padding(.leading, 12).padding(.trailing, written && hasArrow ? 6 : 12)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).brightness(hovering && !focused ? 0.04 : 0))
        .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.muted), lineWidth: 1.5).opacity(focused || marked ? 1 : 0))
        .contentShape(.rect)
        .onTapGesture { focused = true }
        .onHover { hovering = $0 }
        .pointerStyle(.horizontalText)
    }
}

/// A code sent by text or email, or from an app: sent as soon as it's in.
private struct CodeField: View {
    let question: BrowserQuestion
    @State private var words = ""

    static func isAsked(by question: BrowserQuestion) -> Bool {
        let text = (question.text + " " + (question.detail ?? "")).lowercased()
        return ["code", "passcode", "verification", "2fa", "one-time", "otp"].contains { text.contains($0) }
    }

    var body: some View {
        LookField("Code", text: $words) { send() }
            .textContentType(.oneTimeCode)
            .onChange(of: words) { before, now in
                // Filled in one go (macOS's suggestion from Messages, or a paste): sent as it is.
                let digits = now.filter(\.isNumber)
                if now.count - before.count >= 4, digits.count >= 4, digits.count <= 8, digits.count == now.filter({ !$0.isWhitespace }).count { send() }
            }
            .frame(maxWidth: 180)
    }

    private func send() {
        let answer = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if !answer.isEmpty { question.reply(answer); words = "" }
    }
}

/// Answers, two to a row.
struct AnswerGrid<Answers: View>: View {
    @ViewBuilder let answers: Answers
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(minimum: 120), spacing: 8), GridItem(.flexible(minimum: 120), spacing: 8)], spacing: 8) { answers }
    }
}

struct AnswerButton: View {
    let title: String
    let detail: String?
    let profile: String?
    /// The one ⏎ picks.
    let marked: Bool
    /// One of several that fit, with a box to tick; nil: a click is the answer.
    let ticked: Bool?
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, detail: String? = nil, profile: String? = nil, marked: Bool = false, ticked: Bool? = nil, action: @escaping () -> Void) {
        self.title = title; self.detail = detail; self.profile = profile; self.marked = marked; self.ticked = ticked; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let ticked { LookCheck(on: ticked) }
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
        .modifier(SaysTicked(ticked: ticked))
    }
}

/// VoiceOver reads it as a checkbox.
private struct SaysTicked: ViewModifier {
    let ticked: Bool?
    func body(content: Content) -> some View {
        if let ticked { content.accessibilityAddTraits(.isToggle).accessibilityValue(ticked ? "ticked" : "not ticked") } else { content }
    }
}

// MARK: - What shows

enum Attention: Equatable {
    case question(BrowserQuestion, (Int, Int)?)
    case waiting(UUID)
    case working(BrowserWork)
    case stuck(CommandWatch.Stuck)
    case done(UUID)
    case nothing

    @MainActor var waitingPane: UUID? { if case .waiting(let pane) = self { pane } else { nil } }

    nonisolated static func == (a: Attention, b: Attention) -> Bool {
        switch (a, b) {
        case (.question(let x, let i), .question(let y, let j)): x.id == y.id && i?.0 == j?.0 && i?.1 == j?.1
        case (.waiting(let x), .waiting(let y)): x == y
        case (.working(let x), .working(let y)): x == y
        case (.stuck(let x), .stuck(let y)): x == y
        case (.done(let x), .done(let y)): x == y
        case (.nothing, .nothing): true
        default: false
        }
    }
}

extension AppModel {
    /// The pane a window's line speaks for: the Claude you'd talk to, else the pane you're in.
    func speaker(in windowID: UUID) -> UUID? {
        guard let tab = window(windowID)?.activeTab else { return nil }
        return ([tab.focusedPaneID] + tab.paneIDs).first(where: hasClaude) ?? tab.focusedPaneID
    }
    func hasClaude(_ pane: UUID) -> Bool { agents[pane] != nil }


    /// Stacked with the page on top: the chat, and what it asks, is under it.
    private func hidesChat(_ windowID: UUID) -> Bool {
        let stage = stage(windowID)
        return stage.view == .stack && stage.side == .page
    }

    /// Its chat is in an open window, which says that it needs you.
    private func hasAPlace(_ question: BrowserQuestion) -> Bool {
        question.chat.flatMap { layout.location(ofPane: $0)?.windowID }.map { windows?.isOpen($0) != false } ?? false
    }

    /// The chat and the page share the window, and the page you see is the one it's about: the question is there.
    private func asksOnPage(_ question: BrowserQuestion, in windowID: UUID) -> Bool {
        let stage = stage(windowID)
        return (stage.view == .both || hidesChat(windowID)) && atlast(windowID).isShowing(question)
    }

    /// The question's card says what the pill on an AI's page would, with the same buttons.
    func cardSpeaksForPage(in windowID: UUID, place: AttentionLine.Place) -> Bool {
        if case .question(let question, _) = attention(in: windowID, pane: speaker(in: windowID), place: place) {
            return atlast(windowID).watchesAITab && atlast(windowID).isShowing(question)
        }
        return false
    }

    /// The most urgent thing about a pane's Claude, or a question from a Claude with nowhere else to ask.
    func attention(in windowID: UUID, pane: UUID?, place: AttentionLine.Place) -> Attention {
        let all = AtlastHost.questions
        let mine = all.filter { $0.chat == pane && pane != nil }
        // Another chat's isn't this one's business: its row in the sidebar, its profile's picture there and the circle at
        // the top of the Mac say that it needs you. A page has the one it's about, and one from no chat in a window has
        // nowhere else to be.
        let others = !place.inChat || pane == speaker(in: windowID)
            ? all.filter { q in q.chat != pane && (!hasAPlace(q) || (!place.inChat && atlast(windowID).isShowing(q))) } : []
        // Beside or under the chat, a page has the question it's about, or all of them while it hides the chat; the
        // chat has the rest. Folded ones come last, and the one about the page on show first.
        let found = (mine + others).filter { q in
            switch place {
            case .shared: hidesChat(windowID) || asksOnPage(q, in: windowID)
            case .chat, .terminal: !asksOnPage(q, in: windowID)
            default: true
            }
        }
        func rank(_ q: BrowserQuestion) -> Int { foldedQuestions.contains(q.id) ? 2 : atlast(windowID).isShowing(q) ? 0 : 1 }
        let questions = [0, 1, 2].flatMap { r in found.filter { rank($0) == r } }
        let agent = pane.flatMap { agents[$0] }
        let work = AtlastHost.work.first { $0.chat == pane && pane != nil && !(stage(windowID).showsPage && atlast(windowID).isWatching($0)) }
        let stuck = pane.flatMap { CommandWatch.shared.stuck[$0] }
        switch AttentionKind.pick(question: !questions.isEmpty,
                                  waiting: !place.inChat && (place != .shared || hidesChat(windowID)) && agent?.status == .waiting, // in the chat, the whole dialog shows
                                  // In the chat, what it does is at the end of it.
                                  working: work != nil && (place == .terminal || place == .alone),
                                  stuck: stuck != nil && place != .shared,
                                  done: !place.inChat && place != .shared && agent?.status == .idle && pane.map(attentionPanes.contains) == true) {
        case .question: return .question(questions[0], questions.count > 1 ? (1, questions.count) : nil)
        case .waiting: return .waiting(pane!)
        case .working: return .working(work!)
        case .stuck: return .stuck(stuck!)
        case .done: return .done(pane!)
        case .nothing: return .nothing
        }
    }
}
