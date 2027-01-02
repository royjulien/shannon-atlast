import SwiftUI

/// The chats, one at a time: a card for each, the ones that ask first, the next one a swipe away.
struct ChatsPlace: View {
    let link: MacLink
    @Environment(Way.self) private var way
    @Environment(\.scenePhase) private var phase
    @AppStorage("profile") private var profile = ""
    @State private var deck = Deck()
    @State private var card: UUID?
    /// The last card: every chat there is.
    private static let last = UUID()

    private var list: ChatList { link.list ?? ChatList() }
    private var chats: [ChatList.Chat] { list.chats(in: profile) }

    var body: some View {
        if way.showsAll { AllChatsView(link: link) } else {
            VStack(spacing: 10) {
                ChatsNotes(link: link)
                if chats.isEmpty, link.sent.isEmpty {
                    Says("No chats yet", "Start one here, and your Mac gets to work.") { Button("New Chat") { way.sheet = .new(project: nil) }.buttonStyle(WideButton(isMain: true)).frame(maxWidth: 260) }
                } else { cards }
            }
            .padding(.bottom, 6)
            .onChange(of: chats, initial: true) { old, new in
                // The Mac's first word since you came: what asks goes first, unless you already moved on.
                let isFirst = old != new && Date().timeIntervalSince(cameAt) < 10 && card == deck.cards.first && !way.isWriting
                if isFirst { cameAt = .distantPast; card = nil }
                deal(at: card)
            }
            .onChange(of: profile) { card = nil; deal(at: nil) }
            // Back after a while: what asks is first again.
            .onChange(of: phase) { old, new in if new == .background { leftAt = Date() } else if new == .active, let leftAt, Date().timeIntervalSince(leftAt) > 60 { (self.leftAt, cameAt) = (nil, Date()); card = nil; deal(at: nil) } }
            .onChange(of: way.place) { _, place in if place == .chats, way.path.isEmpty { card = nil; deal(at: nil) } }
            .onChange(of: card, initial: true) { _, card in way.card = card }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .init("tried.card"))) { note in withAnimation { card = note.object as? UUID ?? Self.last } }
            #endif
        }
    }
    @State private var leftAt: Date?
    /// When you came, until the Mac's list has arrived.
    @State private var cameAt = Date()

    private func deal(at current: UUID?) {
        deck.deal(chats, at: current)
        if card.map({ $0 != Self.last && !deck.cards.contains($0) }) ?? true { card = deck.cards.first }
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(deck.cards, id: \.self) { id in
                    if let chat = list.chats.first(where: { $0.id == id }) { ChatCard(link: link, chat: chat).modifier(CardSized()) }
                }
                if chats.count > deck.cards.count {
                    Button { withAnimation(.snappy(duration: 0.2)) { way.showsAll = true } } label: {
                        VStack(spacing: 14) { Image(systemName: "list.bullet").font(.system(size: 26)).foregroundStyle(Ink.muted); Text("All \(chats.count) chats").font(Ink.title(24)) }
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Ink.card)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).modifier(CardSized()).id(Self.last)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $card)
        .scrollIndicators(.hidden)
        .animation(.snappy(duration: 0.25), value: deck.cards)
    }
}

/// As wide as the screen, less what shows of the next one.
private struct CardSized: ViewModifier {
    func body(content: Content) -> some View { content.containerRelativeFrame(.horizontal) { width, _ in min(width, 560) } }
}

/// What there's to know before the chats: the Mac doesn't answer, something went wrong, a new one is starting.
struct ChatsNotes: View {
    let link: MacLink

    var body: some View {
        let all = VStack(spacing: 10) {
            if link.isDemo, !isPictured { ExampleCard(link: link) }
            ReachCard(link: link)
            ForEach(homeless, id: \.self) { chat in ProblemCard(text: link.problems[chat] ?? "") { link.dismissProblem(chat) } }
            ForEach(link.sent.filter { $0.chat == nil || ($0.again != nil && isGone($0.chat)) }) { StartingRow(link: link, new: $0) }
        }
        all.padding(.horizontal, 20)
    }

    /// What went wrong with a new chat, or one that isn't on the Mac any more: there's no other place to say it.
    private var homeless: [UUID?] {
        let schedules = Set((link.places?.schedules ?? []).map(\.id))
        return link.problems.keys.filter { id in isGone(id) && !(id.map(schedules.contains) ?? false) }.sorted { ($0?.uuidString ?? "") < ($1?.uuidString ?? "") }
    }
    private func isGone(_ chat: UUID?) -> Bool { chat == nil || link.list?.chats.contains { $0.id == chat } != true }
}

/// One chat: what it made, what it said last, and what you'd do about it at the bottom. It looks the same whatever its
/// state is; its small circle says that.
private struct ChatCard: View {
    let link: MacLink, chat: ChatList.Chat
    @Environment(Way.self) private var way
    @ScaledMetric(relativeTo: .title2) private var titleSize = 29.0

    private var list: ChatList { link.list ?? ChatList() }
    private var state: ChatState { link.state(of: chat) }
    private var question: Talk.Question? { link.question(of: chat) }
    /// An older Shannon on the Mac doesn't say these: what's known of the chat from when you were in it.
    private var said: String? { chat.said ?? link.talks[chat.id].flatMap { talk in talk.parts.lazy.reversed().compactMap { if case .said(let text, _) = $0.kind { AnswerWords.plain([text])?.shortened(to: 320) } else { nil } }.first } }
    /// What its last answer made: the Mac says which.
    private var made: Places.Thing? { chat.picture.flatMap { key in link.places?.things.first { $0.picture == key } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                ChatCircle(chat, in: list, as: state, size: 13)
                Text(list.projects.first { $0.id == chat.project }?.name ?? AIName.of(chat.ai)).lineLimit(1)
                Spacer(minLength: 8)
                if let at = chat.at { TimelineView(.everyMinute) { Text(at.short($0.date)) }.fixedSize() }
            }
            .font(.subheadline).foregroundStyle(Ink.muted).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button(action: open) { Text(chat.title).font(Ink.title(29)).tracking(-0.2).lineSpacing(-2).lineLimit(3).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
                        .buttonStyle(.plain).accessibilityHint("Opens the chat").accessibilityValue(state.words)
                    if let key = chat.picture {
                        Button { if let made { way.shown = .thing(made) } else { open() } } label: {
                            MadePicture(link: link, key: key, symbol: "doc.richtext", shape: 1.55).clipShape(.rect(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain).accessibilityLabel("Open \(made?.title ?? chat.title)")
                    }
                    Button(action: open) {
                        VStack(alignment: .leading, spacing: 12) {
                            words
                            if let code = question?.code { Text(code).font(.system(.footnote, design: .monospaced)).foregroundStyle(Ink.muted) }
                            if state == .working { Text(chat.doing ?? "Working").font(.subheadline).foregroundStyle(Ink.muted).lineLimit(1) }
                        }
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    ForEach(link.sent.filter { $0.chat == chat.id && !isAnswered($0) }) { message in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(message.text.isEmpty ? message.photos == 1 ? "1 photo" : "\(message.photos) photos" : message.text).lineLimit(3)
                            Text(message.again != nil ? "Not sent. Open the chat to try again." : message.isHeard ? "Sent" : link.reach == .silent ? "Waiting for your Mac" : "Sending").font(.footnote).foregroundStyle(message.again != nil ? Ink.danger : Ink.faint)
                        }
                        .foregroundStyle(Ink.muted)
                    }
                    if let problem = link.problems[chat.id] { Text(problem).font(.subheadline).foregroundStyle(Ink.danger) }
                }
                .padding(.bottom, 14)
            }
            .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
            foot
        }
        .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 18)
        .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Ink.card))
        .clipShape(.rect(cornerRadius: 30, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var words: some View {
        if let said, !said.isEmpty { Text(said).lineSpacing(2).lineLimit(state == .needsYou ? 5 : 9) }
        else if state != .needsYou, state != .working { Text("Open the chat to read it.").foregroundStyle(Ink.faint) }
        if state == .needsYou {
            VStack(alignment: .leading, spacing: 4) {
                Text(question?.title ?? chat.asks ?? "It needs you").fontWeight(.semibold)
                if let more = question?.more { Text(more).font(.subheadline).foregroundStyle(Ink.muted) }
            }
        }
    }

    @ViewBuilder private var foot: some View {
        @Bindable var way = way
        if state == .needsYou {
            if let question {
                VStack(spacing: 10) {
                    if let answers = QuickAnswers(question), question.options.count <= 2 {
                        HStack(spacing: 8) {
                            if let no = answers.no { Button("No") { pick(question, no) }.buttonStyle(CardButton()) }
                            Button(answers.word) { pick(question, answers.yes) }.buttonStyle(CardButton(isMain: true))
                        }
                    } else {
                        if question.options.count > 5 { Button("See the Answers", action: open).buttonStyle(CardButton(isMain: true)) }
                        else if !question.options.isEmpty { AnswerPills(link: link, chat: chat.id, question: question).frame(maxWidth: .infinity, alignment: .leading) }
                        if question.takesWords { QuickField(prompt: "Answer", isWriting: $way.isWriting) { words, _ in link.give(.answer(chat: chat.id, question: question.id, words)) } }
                    }
                }
            } else { Button("Answer in the Chat", action: open).buttonStyle(CardButton(isMain: true)) }
        } else {
            QuickField(prompt: state == .done ? "Ask for a change" : state == .working ? "Add something" : "Reply", isWriting: $way.isWriting, takesPhotos: true) { words, photos in link.give(.say(chat: chat.id, words, photos: photos)) }
        }
    }

    private func open() { way.path = [chat.id] }

    /// What it says above is the answer to it.
    private func isAnswered(_ message: MacLink.Sent) -> Bool { message.isHeard && message.again == nil && state != .working && (chat.at.map { $0 > message.at } ?? false) }

    private func pick(_ question: Talk.Question, _ option: Talk.Option) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        link.give(.pick(chat: chat.id, question: question.id, option: option.id, label: option.label))
    }
}

/// Round, as tall as the field it takes the place of.
private struct CardButton: ButtonStyle {
    var isMain = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8).foregroundStyle(isMain ? Ink.mainInk : Ink.text)
            .padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(isMain ? Ink.main : .clear))
            .overlay { if !isMain { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Ink.edge) } }
            .opacity(configuration.isPressed ? 0.7 : 1).contentShape(.rect)
    }
}

/// Yes and no, for a question you can see all of. Anything longer, or another kind, is answered in its chat.
struct QuickAnswers {
    let yes: Talk.Option, word: String, no: Talk.Option?

    init?(_ question: Talk.Question) {
        guard !question.onMac, question.title.count <= 200, let yes = question.options.first(where: \.isMain) else { return nil }
        self.yes = yes
        word = yes.label.count <= 20 ? yes.label : "Yes"
        no = question.options.last { !$0.isMain && $0.isNo }
        if no == nil, question.options.count > 1 { return nil }
    }
}

extension ChatList {
    /// The chats there are to see: a profile's, or everyone's.
    func chats(in profile: String) -> [Chat] {
        let picked = profiles.count > 1 && profiles.contains { $0.id == profile } ? profile : nil
        return chats.filter { $0.isUnlisted != true && (picked == nil || $0.profile == picked) }
    }
}
