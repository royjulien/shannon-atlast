import SwiftUI
import AtlastKit
import ShannonCore

/// Under the circle at the top of the Mac: the one chat that asks, answered right there, or all that ask, work and are
/// done. You stay in the app and the profile you're in.
struct BarPanel: View {
    let model: AppModel
    /// How tall it can be.
    let room: CGFloat
    let fit: (CGSize) -> Void
    /// The last one, while it goes.
    @State private var page: MenuBarCircle.Page?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.large, style: .continuous)
        Group {
            switch MenuBarCircle.shared.page ?? page ?? .all {
            case .chat(let id): OneChat(id: id, model: model, room: room).id(id).frame(width: 384)
            case .all: AllChats(model: model, room: room).frame(width: 416)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(shape.fill(.look(Look.card)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(.look(Look.fieldEdge)))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { fit($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: MenuBarCircle.shared.page, initial: true) { _, now in if let now { page = now } }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - One chat

private struct OneChat: View {
    let id: UUID
    let model: AppModel
    let room: CGFloat
    @State private var ask: ChatAsk?
    @State private var answer: (title: String, rest: String?)?
    /// The question you answered here, and what came of it.
    @State private var answered: (ask: String, said: ChatAsk.Said)?

    var body: some View {
        let chat = model.news.chat(id), window = model.windowID(containingTab: id), tab = window.flatMap { model.window($0)?.tab(id) }
        let elsewhere = window.map { model.atlast($0).homeProfileID }.flatMap { $0 == model.news.home ? nil : $0 }
        let sent = answered.map { $0.ask == ask?.id || chat?.state != .asking } == true && chat?.state != .done
        let ring: VoiceRing.Mode = sent ? (answered?.said == .stopped ? .quiet : .working) : chat?.state.mode ?? .quiet
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                if let tab, let window {
                    let project = model.project(ofTab: tab)?.name
                    HStack(spacing: 12) {
                        if let elsewhere { RingPicture(profile: elsewhere, ring: ring, size: 32) } else { VoiceRing(mode: ring).frame(width: 18, height: 18) }
                        if elsewhere != nil {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tab.displayTitle).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                                Text([model.atlast(window).homeProfileName, project].compactMap { $0 }.joined(separator: ", ")).font(Look.label).foregroundStyle(.look(Look.muted))
                            }
                        } else {
                            Text(tab.displayTitle).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).layoutPriority(1)
                            if let project { Text(project).font(Look.body).foregroundStyle(.look(Look.muted)) }
                        }
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1)
                    if sent, let answered { said(answered.said, in: elsewhere == nil ? nil : model.atlast(window).homeProfileName, tab: tab) }
                    else if chat?.state == .done { result }
                    else if let ask { AskParts(ask: ask, model: model, room: room - 240, wide: true) { answered = (ask.id, $0) } }
                    else { Text("One moment…").font(Look.body).foregroundStyle(.look(Look.muted)) }
                }
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            HStack(spacing: 4) {
                Button { MenuBarCircle.shared.close(); model.go(toChat: id) } label: {
                    HStack(spacing: 5) {
                        Text(elsewhere == nil ? "Open this chat" : "Open this chat in \(window.map { model.atlast($0).homeProfileName } ?? "")")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    }
                }
                Spacer(minLength: 8)
                if model.news.chats.contains(where: { $0.id != id }) { Button("All chats") { MenuBarCircle.shared.showAll() }.fixedSize() }
            }
            .buttonStyle(.look(.quiet, height: 28))
            .padding(.horizontal, 6)
            .frame(height: 44)
        }
        .reads(id, model, $ask)
        .task(id: chat?.state) {
            // Answered somewhere else, or read: there's nothing here anymore.
            if chat?.state != .asking, chat?.state != .done, answered == nil { MenuBarCircle.shared.showAll() }
            if chat?.state == .done, let tab { answer = await model.answer(in: tab) }
        }
    }

    @ViewBuilder private var result: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(answer?.title ?? "It’s done.").font(.system(size: 16, weight: .semibold)).lineLimit(3)
            if let rest = answer?.rest { Text(rest).font(Look.body).foregroundStyle(.look(Look.muted)).lineSpacing(2).lineLimit(6) }
        }
        .foregroundStyle(.look(Look.text))
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }

    private func said(_ said: ChatAsk.Said, in profile: String?, tab: TerminalTab) -> some View {
        let name = (model.agent(inTab: tab)?.ai ?? .claude).name
        let words = switch said {
        case .sent: profile.map { "Sent. \(name) goes on in \($0). You stay here." } ?? "Sent. \(name) goes on."
        case .stopped: "Stopped. \(name) hears about it."
        case .kept: "OK. It goes on."
        }
        return Text(words).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
    }
}

/// The question, what it means, and the ways to answer it.
private struct AskParts: View {
    let ask: ChatAsk
    let model: AppModel
    var room: CGFloat = 400
    /// Alone under the circle: everything it says, and a field for your own words.
    var wide = false
    var done: (ChatAsk.Said) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: wide ? 12 : 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(ask.title).font(wide ? .system(size: 16, weight: .semibold) : Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(wide ? 8 : 3)
                if let about = ask.about { Text(about).font(wide ? Look.body : Look.label).foregroundStyle(.look(Look.muted)).lineSpacing(2).lineLimit(wide ? 10 : 2) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .help(wide ? "" : [ask.title, ask.about].compactMap { $0 }.joined(separator: "\n"))
            if wide, !ask.steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(ask.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(index + 1)").font(Look.labelStrong).foregroundStyle(VoiceRing.Mode.needsYou.ink()).monospacedDigit()
                            Text(step).font(Look.body).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if let code = ask.code { CodeBox(code: code, most: wide ? min(160, room) : 64) }
            if ask.onlyInChat {
                Button("Answer in the chat") { open() }.buttonStyle(.look(.main))
            } else if wide, ask.answers.contains(where: { $0.detail != nil }) {
                // What each means is part of the choice.
                AnswerGrid { ForEach(ask.answers) { answer in AnswerButton(answer.title, detail: answer.detail, profile: answer.profile) { pick(answer) } } }
            } else if !ask.answers.isEmpty {
                Wrap(spacing: 8) {
                    ForEach(ask.answers) { answer in
                        Button { pick(answer) } label: {
                            HStack(spacing: 7) {
                                if let profile = answer.profile { AtlastHost.profileBadge(profile, size: 18) }
                                Text(answer.title).truncationMode(.tail)
                            }
                        }
                        .buttonStyle(.look(answer.isMain ? .main : .plain))
                        .help(answer.detail ?? answer.title)
                    }
                }
            }
            if wide, let words = ask.words {
                AnswerField(prompt: ask.answers.isEmpty ? "Type your answer" : AnswerField.other, text: words) {
                    guard !words.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    note(.sent)
                    ask.send()
                }
            } else if ask.answers.isEmpty, ask.words != nil {
                Button("Answer") { if let tab = model.layout.location(ofPane: ask.pane)?.tab.id { MenuBarCircle.shared.show(tab) } }.buttonStyle(.look(.main))
            }
        }
    }

    private func open() {
        guard let tab = model.layout.location(ofPane: ask.pane)?.tab.id else { return }
        MenuBarCircle.shared.close()
        model.go(toChat: tab)
    }

    private func note(_ said: ChatAsk.Said) {
        guard let tab = model.layout.location(ofPane: ask.pane)?.tab.id else { return }
        model.news.answered(tab, ask.id, said == .sent ? "Sent" : said == .stopped ? "Stopped" : "It goes on")
        done(said)
    }

    private func pick(_ answer: ChatAsk.Answer) {
        guard let tab = model.layout.location(ofPane: ask.pane)?.tab.id else { return }
        if let after = answer.after { note(after) } else { MenuBarCircle.shared.close() }
        Task { if !(await answer.pick()) { model.news.notAnswered(tab) } }
    }
}

/// What it wants to run, all of it: it scrolls when it's long.
private struct CodeBox: View {
    let code: String
    let most: CGFloat

    var body: some View {
        ScrollView {
            Text(code).font(Look.code).foregroundStyle(.look(Look.muted)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: most)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)))
    }
}

/// Side by side, and on to the next row where there's no more room.
struct Wrap: Layout {
    var spacing: CGFloat = 8

    private func rows(_ width: CGFloat, _ views: Subviews) -> [(views: [Int], height: CGFloat)] {
        var rows: [(views: [Int], height: CGFloat)] = [], x: CGFloat = 0
        for i in views.indices {
            let size = views[i].sizeThatFits(.init(width: width, height: nil))
            if let last = rows.indices.last, x + spacing + size.width <= width {
                rows[last].views.append(i)
                rows[last].height = max(rows[last].height, size.height)
                x += spacing + size.width
            } else {
                rows.append(([i], size.height))
                x = size.width
            }
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 340, rows = rows(width, subviews)
        return CGSize(width: width, height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.views {
                let size = subviews[i].sizeThatFits(.init(width: bounds.width, height: nil))
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: .init(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }
}

private extension View {
    /// Follows what a chat asks, off its screen, while it's drawn.
    func reads(_ chat: UUID, _ model: AppModel, _ ask: Binding<ChatAsk?>) -> some View {
        task(id: chat) {
            var tries = 0
            while !Task.isCancelled {
                let tab = model.windowID(containingTab: chat).flatMap { model.window($0)?.tab(chat) }
                let asks = tab.flatMap { model.status(ofTab: $0) == .needsYou ? $0 : nil }
                var now = asks.flatMap(model.chatAsk)
                tries = asks == nil || now != nil ? 0 : tries + 1
                // It asks, but not in words Shannon can read off its screen: the chat has them.
                if let asks, tries > 10, ask.wrappedValue == nil { now = model.unreadAsk(in: asks) }
                // Its screen can be without it for a moment, while it's drawn again.
                if let now, now.id != ask.wrappedValue?.id { ask.wrappedValue = now }
                model.news.check(chat, asks: now?.id)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }
}

// MARK: - All of them

private struct AllChats: View {
    let model: AppModel
    let room: CGFloat
    @AppStorage(NewsSound.key) private var sound = false
    @State private var height: CGFloat = 0

    var body: some View {
        let chats = model.news.chats, groups = BarNews.grouped(chats), asking = chats.count { $0.state == .asking }
        let byProfile = groups.count > 1 || groups.first.map { $0.id != model.news.home } == true
        VStack(alignment: .leading, spacing: 0) {
            Text(asking == 0 ? "Nothing needs you" : asking == 1 ? "1 needs you" : "\(asking) need you").title(Look.dialog).foregroundStyle(.look(Look.text))
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16).frame(height: 46)
            if !groups.isEmpty {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        if byProfile { ForEach(groups) { group in line; ProfileChats(group: group, model: model) } }
                        else if let group = groups.first { sections(group) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(height, room - 100))
            }
            line
            HStack {
                if !model.news.inShannon { Button("Open Shannon") { MenuBarCircle.shared.close(); openShannon() } }
                Spacer(minLength: 0)
                Button {
                    sound.toggle()
                    if sound { NewsSound.play(trying: true) }
                } label: {
                    HStack(spacing: 6) { LookSymbol(sound ? "bell.fill" : "bell.slash", size: 12); Text(sound ? "Sound on" : "Sound off") }
                }
                .help(sound ? "A soft sound plays when a chat is done or needs you. Click for none" : "Play a soft sound when a chat is done or needs you")
                .accessibilityLabel("Sound when a chat is done or needs you")
                .accessibilityValue(sound ? "On" : "Off")
            }
            .buttonStyle(.look(.quiet, height: 28))
            .padding(.horizontal, 8)
            .frame(height: 44)
        }
    }

    private var line: some View { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }

    private func openShannon() {
        if let window = model.news.home.flatMap({ home in model.news.neighbors.first { $0.id == home }?.window }) { model.go(toWindow: window) } else { FrontKeeper.shared.broughtByHand(); NSApp.activate() }
    }

    /// With one profile, there's nothing to say about it: what asks, what works, what's done.
    @ViewBuilder private func sections(_ group: BarNews.Group) -> some View {
        ForEach(group.chats(.asking)) { chat in line; ChatRow(chat: chat, model: model, ringed: true).padding(.vertical, 12) }
        ForEach([(BarNews.State.working, "Working now"), (.done, "Done")], id: \.1) { state, title in
            let chats = group.chats(state)
            if !chats.isEmpty {
                line
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(Look.labelStrong).foregroundStyle(.look(Look.muted)).padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                    ForEach(chats) { ChatRow(chat: $0, model: model, ringed: true) }
                }
                .padding(.bottom, 8)
            }
        }
    }
}

/// A profile, the way there, and its chats.
private struct ProfileChats: View {
    let group: BarNews.Group
    let model: AppModel

    var body: some View {
        let window = group.chats[0].window
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                RingPicture(profile: group.id, ring: group.state.mode, size: 28)
                Text(AtlastHost.profileName(group.id) ?? model.atlast(window).homeProfileName).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if group.id == model.news.home, model.news.inShannon {
                    Text("You’re here").font(Look.label).foregroundStyle(.look(Look.muted)).padding(.trailing, 10)
                } else {
                    Button("Open") { MenuBarCircle.shared.close(); model.go(toWindow: window) }.buttonStyle(.look(.quiet, height: 28))
                }
            }
            .padding(.leading, 12).padding(.trailing, 6)
            .frame(height: 40)
            ForEach(group.chats(.asking)) { ChatRow(chat: $0, model: model, ringed: false, gap: 19).padding(.bottom, 8) }
            ForEach(group.chats(.working)) { ChatRow(chat: $0, model: model, ringed: true, gap: 19) }
            ForEach(group.chats(.done)) { ChatRow(chat: $0, model: model, ringed: true, gap: 19) }
        }
        .padding(.top, 5).padding(.bottom, 8)
    }
}

/// A chat: what it asks, with its answers; or what it does now; or what it came back with. A click on its name opens it.
private struct ChatRow: View {
    let chat: BarNews.Chat
    let model: AppModel
    /// Its own circle; under a profile's picture, one that asks has that one.
    let ringed: Bool
    /// Its words are right under its profile's name.
    var gap: CGFloat = 12
    @State private var ask: ChatAsk?
    @State private var doing: String?
    @State private var answer: String?
    @State private var hovering = false

    var body: some View {
        if let tab = model.window(chat.window)?.tab(chat.id) {
            let asks = chat.state == .asking
            HStack(alignment: .top, spacing: gap) {
                Group { if ringed { VoiceRing(mode: chat.state.mode).frame(width: 14, height: 14) } else { Color.clear.frame(width: 14, height: 14) } }.padding(.top, 1)
                VStack(alignment: .leading, spacing: asks ? 3 : 2) {
                    Button { MenuBarCircle.shared.close(); model.go(toChat: chat.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 10) {
                                Text(tab.displayTitle).font(asks ? Look.label : Look.bodyStrong).foregroundStyle(.look(asks && !hovering ? Look.muted : Look.text)).lineLimit(1).layoutPriority(1)
                                Spacer(minLength: 0)
                                if chat.state == .working { Text(doing ?? "Working").lineLimit(1).truncationMode(.tail) }
                                else if let since = chat.since { TimelineView(.everyMinute) { Text(Self.ago(since, $0.date)).monospacedDigit() }.fixedSize() }
                            }
                            if chat.state == .done, let answer { Text(answer).lineLimit(1) }
                        }
                        .font(Look.label).foregroundStyle(.look(Look.muted))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pointer)
                    .onHover { hovering = $0 }
                    .help("Open this chat")
                    if asks {
                        if let sent = model.news.sent[chat.id], sent.ask == ask?.id {
                            Text(ask?.title ?? "").font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(2)
                            Text(sent.words).font(Look.body).foregroundStyle(.look(Look.muted)).frame(height: Look.button)
                        } else if let ask { AskParts(ask: ask, model: model) }
                        else { Text("One moment…").font(Look.body).foregroundStyle(.look(Look.muted)) }
                    }
                }
            }
            .padding(.leading, 18).padding(.trailing, 16)
            .padding(.vertical, asks ? 0 : 6)
            .background { if !asks { RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hovering ? 1 : 0).padding(.horizontal, 6) } }
            .reads(chat.id, model, $ask)
            .task(id: chat.state) { await follow(tab) }
        }
    }

    private func follow(_ tab: TerminalTab) async {
        if chat.state == .done { answer = await model.answer(in: tab)?.title; return }
        guard chat.state == .working, let path = model.agents[model.pane(of: tab, .working)]?.transcriptPath else { return }
        let feed = ConversationFeed(path: path)
        await feed.open()
        while !Task.isCancelled {
            let now = feed.conversation.turns.last?.doingNow
            // Between two steps, the one before still says it best.
            if let now, now != doing { doing = now }
            try? await Task.sleep(for: .seconds(1))
            await feed.poll(trim: true)
        }
    }

    static func ago(_ date: Date, _ now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(date)) / 60)
        return minutes < 1 ? "now" : minutes < 60 ? "\(minutes) min" : minutes < 24 * 60 ? "\(minutes / 60) h" : "\(minutes / (24 * 60)) d"
    }
}
