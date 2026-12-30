import SwiftUI

/// One chat: what was said, what it does now, what it asks, and the field to write in.
struct ChatView: View {
    @Bindable var link: MacLink
    let chat: UUID
    /// The latest is in sight and stays there as more comes, until you scroll away from it.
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
    private var project: String? { link.list?.projects.first { $0.id == entry?.project }?.name }
    private var ai: String { entry.map { AIName.of($0.ai) } ?? "the AI" }

    var body: some View {
        ScrollView {
            // Not a lazy one: that guesses how tall the parts out of sight are, and "the end" was somewhere in the middle.
            VStack(alignment: .leading, spacing: 18) {
                if link.reach == .silent { ReachLine(link: link).padding(14).background(RoundedRectangle(cornerRadius: 16).fill(Ink.card)) }
                if let talk {
                    if talk.hasEarlier {
                        Button("Show earlier messages") { wantsEarlier = true; link.askForEarlier() }.font(.subheadline).foregroundStyle(Ink.muted)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    ForEach(talk.parts) { PartView(part: $0, runs: talk.runs) { link.give(.run(chat: chat, command: $0)) } }
                    ForEach(talk.waiting, id: \.self) { YouView(text: $0, pictures: 0, note: "Waiting until \(ai) is ready") }
                    ForEach(talk.unsent, id: \.self) { text in UnsentView(text: text) { link.give(.sendAgain(chat: chat, text)) } }
                }
                ForEach(mine) { message in
                    if message.again != nil { UnsentView(text: message.text, pictures: message.photos, again: { link.sendAgain(message) }, remove: { link.remove(message) }) }
                    else { YouView(text: message.text, pictures: message.photos, note: message.isHeard ? nil : link.reach == .silent ? "Waiting for your Mac" : "Sending").opacity(0.65) }
                }
                if let talk, talk.state == .working || talk.doing != nil, talk.question == nil { DoingView(words: talk.doing ?? "Thinking", since: talk.since) }
                if let problem = link.problems[chat] { ProblemLine(text: problem) { link.dismissProblem(chat) }.padding(14).background(RoundedRectangle(cornerRadius: 16).fill(Ink.card)) }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 18).padding(.vertical, 12)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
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
            VStack(spacing: 10) {
                if let question { QuestionView(question: question, ai: ai) { option in
                    link.give(.pick(chat: chat, question: question.id, option: option.id, label: option.label))
                } }
                if entry == nil, link.list != nil {
                    Text("This chat isn’t on your Mac any more.").font(.subheadline).foregroundStyle(Ink.muted).padding(.vertical, 16)
                } else {
                    Composer(link: link, chat: chat, question: question, isWorking: talk?.state == .working || entry?.state == .working, ai: ai, sent: goToEnd)
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
            .frame(maxWidth: 720)
            .animation(.snappy(duration: 0.25), value: question?.id)
        }
        .background(Ink.page.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    HStack(spacing: 7) {
                        VoiceRing(entry?.state ?? .quiet).frame(width: 14, height: 14)
                        Text(entry?.title ?? "Chat").font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    if let project { Text(project).font(.caption).foregroundStyle(Ink.faint).lineLimit(1) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([entry?.title, entry?.state.words, project].compactMap { $0 }.joined(separator: ", "))
            }
        }
    }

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
                    if let code = question.code { CodeText(code, wraps: !code.contains("\n")) }
                    if question.onMac { Text("Answer this one on your Mac.").font(.subheadline).foregroundStyle(Ink.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(height, 260))
            if !question.options.isEmpty { options }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Ink.needsBox))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Ink.needsEdge))
        .transition(.opacity)
    }

    @ViewBuilder private var options: some View {
        let column = VStack(spacing: 8) {
            ForEach(question.options) { option in
                Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); pick(option) } label: {
                    VStack(spacing: 2) {
                        Text(option.label)
                        if let detail = option.detail, detail != option.label { Text(detail).font(.footnote).fontWeight(.regular).opacity(0.75) }
                    }
                }
                .buttonStyle(WideButton(isMain: option.isMain))
            }
        }
        if question.options.count > 4 { ScrollView { column }.frame(maxHeight: 250) } else { column }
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
