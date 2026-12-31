import SwiftUI

/// One chat: what was said, what it does now, what it asks, and the field to write in.
struct ChatView: View {
    @Bindable var link: MacLink
    let chat: UUID
    /// The latest is in sight and stays there as more comes, until you scroll away from it.
    @Environment(Way.self) private var way
    @State private var follows = true
    /// By your finger.
    @State private var isScrolling = false
    /// To the end, by the arrow or because you sent something.
    @State private var isGoing = false
    @State private var ups = 0
    @State private var wantsEarlier = false
    @State private var position = ScrollPosition(idType: String.self, edge: .bottom)

    private var entry: ChatList.Chat? { link.list?.chats.first { $0.id == chat } }
    private var talk: Talk? { link.talks[chat] }
    private var question: Talk.Question? { talk?.question.flatMap { link.answered.contains($0.id) ? nil : $0 } }
    private var project: ChatList.Project? { link.list?.projects.first { $0.id == entry?.project } }
    private var ai: String { entry.map { AIName.of($0.ai) } ?? "the AI" }

    var body: some View {
        ScrollView {
            // Not a lazy one: that guesses how tall the parts out of sight are, and "the end" was somewhere in the middle.
            VStack(alignment: .leading, spacing: 18) {
                ReachCard(link: link)
                if let talk {
                    if talk.hasEarlier {
                        Button("Show earlier messages") { wantsEarlier = true; link.askForEarlier() }.font(.subheadline).foregroundStyle(Ink.muted)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    ForEach(talk.parts) { PartView(part: $0, runs: talk.runs) { link.give(.run(chat: chat, command: $0)) } }
                    ForEach(talk.waiting, id: \.self) { YouView(text: $0, pictures: 0, note: "Waiting until \(ai) is ready") }
                    ForEach(talk.unsent, id: \.self) { text in UnsentView(text: text) { link.give(.sendAgain(chat: chat, text)) } }
                }
                if let talk, talk.state != .working, talk.question == nil {
                    ForEach(talk.things ?? []) { thing in Button { way.shown = .thing(thing) } label: { MadeCard(link: link, key: thing.picture, symbol: thing.kind.symbol, name: thing.title, isVideo: false) }.buttonStyle(.plain) }
                    ForEach(talk.videos ?? []) { video in Button { way.shown = .video(video) } label: { MadeCard(link: link, key: video.picture, symbol: "film", name: video.name, isVideo: true) }.buttonStyle(.plain) }
                }
                ForEach(mine) { message in
                    if message.again != nil { UnsentView(text: message.text, pictures: message.photos, again: { link.sendAgain(message) }, remove: { link.remove(message) }) }
                    else { YouView(text: message.text, pictures: message.photos, note: message.isHeard ? nil : link.reach == .silent ? "Waiting for your Mac" : "Sending").opacity(0.65) }
                }
                if let talk, talk.state == .working || talk.doing != nil, talk.question == nil { DoingView(words: talk.doing ?? "Thinking", since: talk.since) }
                if let problem = link.problems[chat] { ProblemCard(text: problem) { link.dismissProblem(chat) } }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 18).padding(.vertical, 12)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
        // A short one starts at the top, like a letter.
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollEdgeEffectStyle(.hard, for: .top)
        .defaultScrollAnchor(follows ? .bottom : .top, for: .sizeChanges)
        .scrollPosition($position)
        .scrollDismissesKeyboard(.interactively)
        // What you just sent is in sight, wherever you were reading.
        .onChange(of: mine.map(\.id)) { old, new in if new.count > old.count { goToEnd() } }
        // Earlier ones come in above what you were reading, which stays in sight.
        .onChange(of: talk?.parts.first?.id) { old, _ in
            guard wantsEarlier, let old else { return }
            (wantsEarlier, follows) = (false, false)
            position.scrollTo(id: old, anchor: .top)
        }
        // Only you leave the end: more words, the keyboard or a question never do.
        .onScrollPhaseChange { _, phase, context in
            let was = isScrolling
            isScrolling = phase == .tracking || phase == .interacting || phase == .decelerating
            if phase != .animating { isGoing = false }
            if was || isScrolling { follows = Self.isAtEnd(context.geometry) }
        }
        .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { was, now in
            let isAtEnd = Self.isAtEnd(now)
            // A tap on the clock goes to the top, and iOS doesn't call that scrolling: it's up, step after step, with
            // nothing else changed. One step up can be the keyboard settling.
            let isUp = !isGoing && now.contentOffset.y < was.contentOffset.y && now.contentSize == was.contentSize
                && now.containerSize == was.containerSize && now.contentInsets == was.contentInsets
            if ups != 0 || isUp { ups = isUp && !isAtEnd ? ups + 1 : 0 }
            if isScrolling || isAtEnd || ups > 2 { if follows != isAtEnd { follows = isAtEnd } } else if follows, ups == 0 { position.scrollTo(edge: .bottom) }
        }
        .overlay {
            if talk?.parts.isEmpty != false, mine.isEmpty { empty }
        }
        // Over the chat, not over the bar: what sticks out of the bar can't be tapped.
        .overlay(alignment: .bottom) { if !follows { down.padding(.bottom, 10).transition(.opacity) } }
        .animation(.snappy(duration: 0.2), value: follows)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let question { QuestionView(question: question, ai: ai) { option in
                    link.give(.pick(chat: chat, question: question.id, option: option.id, label: option.label))
                } }
                if entry == nil, link.list != nil {
                    Text("This chat isn’t on your Mac any more.").font(.subheadline).foregroundStyle(Ink.muted).padding(.vertical, 16)
                } else if question.map({ $0.takesWords }) != false {
                    Composer(link: link, chat: chat, question: question, isWorking: talk?.state == .working || entry?.state == .working, ai: ai, sent: goToEnd)
                        .id(chat)
                }
            }
            // One card for the question, its answers and your own words.
            .padding(.bottom, question?.takesWords == false ? 16 : question == nil ? 0 : 6)
            .background { if question != nil { RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Ink.needsBox).strokeBorder(Ink.needsEdge) } }
            .padding(.horizontal, 10).padding(.bottom, 8)
            .frame(maxWidth: 720)
            .animation(.snappy(duration: 0.25), value: question?.id)
        }
        .sizedAsOnMac(link.list?.look)
        .background(Ink.page.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    HStack(spacing: 7) {
                        if let entry { ChatCircle(entry, in: link.list, size: 14) } else { ChatCircle(.quiet, size: 14) }
                        Text(entry?.title ?? "Chat").font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    if let project {
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2.5).fill(Ink.pair(project.dark, project.light)).frame(width: 8, height: 8)
                            Text(project.name).font(.caption).foregroundStyle(Ink.muted).lineLimit(1)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([entry?.title, entry?.state.words, project?.name].compactMap { $0 }.joined(separator: ", "))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    if let answer { Button("Copy Last Answer", systemImage: "doc.on.doc") { UIPasteboard.general.string = answer } }
                    Button(project.map { "New Chat in \($0.name)" } ?? "New Chat", systemImage: "plus") { way.sheet = .new(project: project?.id) }
                    if talk?.state == .working { Button("Stop", systemImage: "stop", role: .destructive) { link.give(.stop(chat: chat)) } }
                }
            }
        }
    }

    private var answer: String? { talk?.parts.lazy.reversed().compactMap { if case .said(let text, _) = $0.kind { text } else { nil } }.first }

    private var mine: [MacLink.Sent] { link.sent.filter { $0.chat == chat } }

    private func goToEnd() {
        (follows, isScrolling, isGoing) = (true, false, true)
        withAnimation { position.scrollTo(edge: .bottom) }
    }

    private static func isAtEnd(_ g: ScrollGeometry) -> Bool {
        // The container is what's between the bars.
        g.contentSize.height - g.contentOffset.y - g.contentInsets.top - g.containerSize.height < 60
    }

    private var down: some View {
        Button("Latest", systemImage: "arrow.down", action: goToEnd)
            .labelStyle(.iconOnly).font(.system(size: 17, weight: .semibold)).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
    }

    @ViewBuilder private var empty: some View {
        if entry == nil, link.list != nil {
            EmptyView()
        } else if talk == nil || talk?.isLoading == true {
            if link.reach != .silent { VoiceRing(mode: .working).frame(width: 40, height: 40).accessibilityLabel("Reading the chat") }
        } else if talk?.question == nil {
            Text("Nothing said yet. Write the first message.").foregroundStyle(Ink.muted).multilineTextAlignment(.center).padding(32)
        }
    }
}

/// A message that didn't make it, and the way to try again.
struct UnsentView: View {
    let text: String
    var pictures = 0
    let again: () -> Void
    var remove: (() -> Void)?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            YouView(text: text, pictures: pictures, note: nil)
                .contextMenu {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
                    if let remove { Button("Remove", systemImage: "trash", role: .destructive, action: remove) }
                }
            HStack(spacing: 14) {
                Label("Not sent", systemImage: "exclamationmark.circle").foregroundStyle(Ink.danger)
                Button("Send again", action: again).fontWeight(.semibold).frame(minHeight: 44)
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// The question an AI waits on, over the field: the same buttons as on the Mac.
struct QuestionView: View {
    let question: Talk.Question
    let ai: String
    let pick: (Talk.Option) -> Void
    @State private var height: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Long ones scroll, so its buttons and the field stay in reach.
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        VoiceRing(.needsYou).frame(width: 18, height: 18).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                        Text(question.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    }
                    if let more = question.more { Text(more).font(.subheadline).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true) }
                    if let code = question.code { CodeText(code, wraps: !code.contains("\n"), on: Ink.page) }
                    if question.onMac { Text("Answer this one on your Mac.").font(.subheadline).foregroundStyle(Ink.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(height, 260))
            if !question.options.isEmpty { options }
        }
        .padding(.horizontal, 16).padding(.top, 18)
        .transition(.opacity)
    }

    @ViewBuilder private var options: some View {
        if let main = question.options.first(where: \.isMain), question.options.count == 2, let no = question.options.first(where: { !$0.isMain }),
           main.label.count <= 18, no.label.count <= 10, main.detail == nil, no.detail == nil {
            HStack(spacing: 8) { button(no); button(main) }
        } else if question.options.count > 4 { ScrollView { column }.frame(maxHeight: 250) } else { column }
    }

    private var column: some View { VStack(spacing: 8) { ForEach(question.options) { button($0) } } }

    private func button(_ option: Talk.Option) -> some View {
        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); pick(option) } label: {
            VStack(spacing: 2) {
                Text(option.label)
                if let detail = option.detail, detail != option.label { Text(detail).font(.footnote).fontWeight(.regular).opacity(0.75) }
            }
        }
        .buttonStyle(WideButton(isMain: option.isMain))
    }
}

/// Something the chat made, at its end.
private struct MadeCard: View {
    let link: MacLink
    let key: String?, symbol: String, name: String, isVideo: Bool

    var body: some View {
        VStack(spacing: 0) {
            if key != nil {
                MadePicture(link: link, key: key, symbol: symbol, shape: isVideo ? 16.0 / 9 : 16.0 / 10)
                    .overlay(alignment: .bottomLeading) { if isVideo { Image(systemName: "play.fill").foregroundStyle(.white).frame(width: 40, height: 40).background(Circle().fill(.black.opacity(0.72))).padding(12) } }
            }
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(Ink.muted)
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.faint)
            }
            .padding(.horizontal, 16).frame(minHeight: 48)
        }
        .background(Ink.card).clipShape(.rect(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.line))
        .contentShape(.rect).accessibilityElement(children: .ignore).accessibilityLabel(isVideo ? "Play \(name)" : "Open \(name)")
    }
}

/// What it does now, and for how long.
struct DoingView: View {
    let words: String
    let since: Date?

    var body: some View {
        HStack(spacing: 10) {
            VoiceRing(mode: .working).frame(width: 24, height: 24)
            Text(words).lineLimit(2)
            if let since { Text(since, style: .timer).monospacedDigit().foregroundStyle(Ink.faint) }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
