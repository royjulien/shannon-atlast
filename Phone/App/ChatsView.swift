import SwiftUI

/// Every chat on the Mac: those that need you first, then by project, as in its sidebar.
struct ChatsPlace: View {
    let link: MacLink
    @Environment(Way.self) private var way
    @AppStorage("profile") private var profile = ""
    @AppStorage(MacSize.key) private var sizedAsMac = true
    /// What the iPhone's own text size makes of a point.
    @ScaledMetric(relativeTo: .body) private var unit = 1.0

    private var list: ChatList { link.list ?? ChatList() }
    /// The one picked, if the Mac still has it.
    private var shown: String? { list.profiles.contains { $0.id == profile } && list.profiles.count > 1 ? profile : nil }
    private var chats: [ChatList.Chat] { list.chats.filter { $0.isUnlisted != true && (shown == nil || $0.profile == shown) } }

    var body: some View {
        PlacePage("Chats") {
            Button { way.sheet = .account } label: { Face(link: link, size: 34).frame(width: 44, height: 44).contentShape(.circle) }.buttonStyle(.plain).padding(.trailing, -5)
                .accessibilityLabel("Your account")
        } content: {
            Button { withAnimation(.snappy(duration: 0.2)) { way.searches = true } } label: {
                HStack(spacing: 10) { Image(systemName: "magnifyingglass"); Text("Search"); Spacer() }
                    .foregroundStyle(Ink.muted).padding(.horizontal, 14).frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.raised)).contentShape(.rect)
            }
            .buttonStyle(.plain).padding(.top, 10)
            if link.isDemo, !isPictured { ExampleCard(link: link).padding(.top, 20) }
            ReachCard(link: link).padding(.top, link.reach == .silent ? 20 : 0)
            ForEach(homeless, id: \.self) { chat in ProblemCard(text: link.problems[chat] ?? "") { link.dismissProblem(chat) }.padding(.top, 12) }
            ForEach(link.sent.filter { $0.chat == nil || ($0.again != nil && isGone($0.chat)) }) { StartingRow(link: link, new: $0).padding(.top, 14) }
            if !asking.isEmpty { heading("Needs you").padding(.top, size.above) }
            VStack(spacing: size.isCompact ? 8 : 12) {
                ForEach(asking) { chat in AskingCard(link: link, chat: chat, size: size, project: list.projects.first { $0.id == chat.project }?.name) }
            }
            if chats.isEmpty, link.sent.isEmpty {
                VStack(spacing: 10) {
                    Text("No chats yet").font(Ink.title(24))
                    Text("Start one here, and your Mac gets to work.").foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                    Button("New Chat") { way.sheet = .new(project: nil) }.buttonStyle(WideButton(isMain: true)).frame(maxWidth: 260).padding(.top, 10)
                }
                .frame(maxWidth: .infinity).padding(.top, 90)
            }
            ForEach(list.projects.filter { shown == nil || $0.profiles.contains(shown ?? "") }) { section($0) }
            let others = rest.filter { !$0.isRun && !isKnown($0.project) }, runs = rest.filter { $0.isRun && !isKnown($0.project) }
            if !others.isEmpty || !runs.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if !list.projects.isEmpty, !others.isEmpty { heading("Other chats") }
                    rows(others)
                    scheduled(runs, in: nil)
                }
                .padding(.top, list.projects.isEmpty ? 14 : size.above)
            }
        }
        .animation(.snappy(duration: 0.2), value: rest.map(\.id))
        .animation(.snappy(duration: 0.2), value: link.folds.all)
        .animation(.snappy(duration: 0.2), value: size)
    }

    private var asking: [ChatList.Chat] { chats.filter { $0.state == .needsYou } }

    /// What went wrong with a new chat, or one that isn't on the Mac any more: there's no other place to say it.
    private var homeless: [UUID?] {
        let schedules = Set((link.places?.schedules ?? []).map(\.id))
        return link.problems.keys.filter { id in isGone(id) && !(id.map(schedules.contains) ?? false) }.sorted { ($0?.uuidString ?? "") < ($1?.uuidString ?? "") }
    }
    private func isGone(_ chat: UUID?) -> Bool { chat == nil || !list.chats.contains { $0.id == chat } }

    // MARK: As in the Mac's sidebar

    private var size: RowSize { RowSize(list.look, follows: sizedAsMac, unit: unit) }
    private var rest: [ChatList.Chat] { chats.filter { $0.state != .needsYou } }
    private func isKnown(_ project: UUID?) -> Bool { list.projects.contains { $0.id == project } }
    private func isFolded(_ key: String, _ mac: Bool?) -> Bool { link.folds.all.isFolded(key, onMac: mac ?? false) }
    private func toggle(_ key: String, _ mac: Bool?) { link.folds.toggle(key, onMac: mac ?? false) }

    private func heading(_ words: String) -> some View {
        Text(words).font(.system(size: size.small, weight: .semibold)).foregroundStyle(Ink.faint).lineLimit(1).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, minHeight: size.row, alignment: .leading)
    }

    private func section(_ project: ChatList.Project) -> some View {
        let its = rest.filter { $0.project == project.id }, key = project.id.uuidString, folded = isFolded(key, project.isFolded)
        // Folded, it still says when one of its chats works or is done.
        let state = ChatState.together(its.map(\.state))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button { toggle(key, project.isFolded) } label: {
                    HStack(spacing: 8) {
                        Text(project.name).font(.system(size: size.small, weight: .semibold)).lineLimit(1)
                        if folded, state != .quiet { ChatCircle(state, size: size.circle) }
                        Fold(isFolded: folded, size: size)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Ink.faint).frame(minHeight: size.row).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore).accessibilityLabel(project.name).accessibilityValue(folded ? "Folded" : "Open").accessibilityAddTraits([.isHeader, .isButton])
                Button { way.sheet = .new(project: project.id) } label: {
                    Image(systemName: "plus").font(.system(size: size.small, weight: .medium)).foregroundStyle(Ink.muted).frame(width: 44, height: size.row).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.trailing, -12).accessibilityLabel("New chat in \(project.name)")
            }
            if !folded {
                rows(its.filter { !$0.isRun })
                scheduled(its.filter(\.isRun), in: project)
            }
        }
        .padding(.top, size.above)
    }

    /// Groups on their color, and the chats between them.
    private func rows(_ chats: [ChatList.Chat]) -> some View {
        ForEach(list.blocks(of: chats)) { block in
            if let group = block.group {
                let folded = isFolded(group.id.uuidString, group.isFolded), state = ChatState.together(block.chats.map(\.state))
                VStack(alignment: .leading, spacing: 0) {
                    Button { toggle(group.id.uuidString, group.isFolded) } label: {
                        HStack(spacing: 8) {
                            HStack(spacing: 5) {
                                if group.name.isEmpty { Circle().frame(width: 7, height: 7) } else { Text(group.name).lineLimit(1) }
                                if folded { Text("\(block.chats.count)").monospacedDigit().opacity(0.8) }
                            }
                            .font(.system(size: size.small * 0.93, weight: .semibold)).foregroundStyle(Ink.pair(group.inkDark, group.inkLight))
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Ink.pair(group.dark, group.light)))
                            if folded, state != .quiet { ChatCircle(state, size: size.circle) }
                            Fold(isFolded: folded, size: size)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Ink.faint).frame(minHeight: size.row).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore).accessibilityLabel("Group \(group.name), \(block.chats.count == 1 ? "1 chat" : "\(block.chats.count) chats")").accessibilityValue(folded ? "Folded" : "Open").accessibilityAddTraits(.isButton)
                    if !folded { ForEach(block.chats) { row($0) } }
                }
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.pair(group.dark, group.light).opacity(0.10)))
                // Its circles stay in line with the others.
                .padding(.horizontal, -8).padding(.bottom, 3)
            } else { ForEach(block.chats) { row($0) } }
        }
    }

    @ViewBuilder private func scheduled(_ runs: [ChatList.Chat], in project: ChatList.Project?) -> some View {
        if !runs.isEmpty {
            let key = ChatList.scheduledKey(project?.id), mac = project == nil ? list.isScheduledFolded : project?.isScheduledFolded, folded = isFolded(key, mac), state = ChatState.together(runs.map(\.state))
            Button { toggle(key, mac) } label: {
                HStack(spacing: size.circle * 0.8) {
                    Image(systemName: "clock").font(.system(size: size.small * 0.93, weight: .medium)).frame(width: size.circle)
                    HStack(spacing: 8) {
                        Text("Scheduled").font(.system(size: size.text)).foregroundStyle(Ink.muted)
                        Text("\(runs.count)").font(.system(size: size.small))
                        Fold(isFolded: folded, size: size)
                    }
                    Spacer(minLength: 0)
                    if folded, state != .quiet { ChatCircle(state, size: size.circle) }
                }
                .foregroundStyle(Ink.faint).frame(minHeight: size.row).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore).accessibilityLabel("Scheduled, \(runs.count)").accessibilityValue(folded ? "Folded" : "Open").accessibilityAddTraits(.isButton)
            if !folded { ForEach(runs) { row($0) } }
        }
    }

    private func row(_ chat: ChatList.Chat) -> some View {
        Button { way.path = [chat.id] } label: { ChatRow(chat: chat, list: list, size: size) }.buttonStyle(.plain)
    }
}

private extension ChatList.Chat {
    /// A schedule's run, listed under Scheduled. One you put in a group stays in it.
    var isRun: Bool { scheduled && group == nil }
}

/// The arrow of what folds.
private struct Fold: View {
    let isFolded: Bool, size: RowSize
    var body: some View { Image(systemName: "chevron.down").font(.system(size: size.small * 0.75, weight: .semibold)).rotationEffect(.degrees(isFolded ? -90 : 0)) }
}

private struct ChatRow: View {
    let chat: ChatList.Chat, list: ChatList, size: RowSize

    var body: some View {
        HStack(spacing: size.circle * 0.8) {
            ChatCircle(chat, in: list, size: size.circle)
            HStack(spacing: 7) {
                Text(chat.title).font(.system(size: size.text, weight: chat.state == .done ? .semibold : .regular)).lineLimit(1)
                if chat.isPinned == true { Image(systemName: "pin").font(.system(size: size.small * 0.8, weight: .medium)).foregroundStyle(Ink.faint) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: size.row)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([chat.title, chat.ai == list.usualAI ? nil : AIName.of(chat.ai), chat.isPinned == true ? "pinned" : nil, chat.state.words].compactMap { $0 }.joined(separator: ", "))
    }
}

/// A chat that waits for you, with its answer at hand when all of the question fits here.
private struct AskingCard: View {
    let link: MacLink
    let chat: ChatList.Chat, size: RowSize
    let project: String?
    @Environment(Way.self) private var way

    private var question: Talk.Question? { chat.question.flatMap { link.answered.contains($0.id) ? nil : $0 } }
    /// At work again from the moment you answered.
    private var asking: ChatList.Chat { var now = chat; if isAnswered { now.state = .working }; return now }
    private var isAnswered: Bool { chat.question.map { link.answered.contains($0.id) } == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { way.path = [chat.id] } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    ChatCircle(asking, in: link.list, size: size.circle * 1.1).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chat.title).font(.system(size: size.text, weight: .semibold)).lineLimit(2)
                        Text(question?.title ?? chat.asks ?? "It needs you").font(.system(size: size.small)).foregroundStyle(Ink.muted).lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .multilineTextAlignment(.leading).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint("Opens the chat")
            if let question, let answers = QuickAnswers(question) {
                if let code = question.code { CodeText(code, wraps: true, on: Ink.page) }
                HStack(spacing: 8) {
                    if let no = answers.no { Button("No") { pick(question, no) }.buttonStyle(WideButton(height: 44)) }
                    Button(answers.word) { pick(question, answers.yes) }.buttonStyle(WideButton(isMain: true, height: 44))
                }
            }
        }
        .padding(size.isCompact ? 12 : 16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.needsBox))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Ink.needsEdge))
    }

    private func pick(_ question: Talk.Question, _ option: Talk.Option) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        link.give(.pick(chat: chat.id, question: question.id, option: option.id, label: option.label))
    }
}

/// Yes and no, for a question you can see all of. Anything longer, or another kind, is answered in its chat.
struct QuickAnswers {
    let yes: Talk.Option, word: String, no: Talk.Option?

    init?(_ question: Talk.Question) {
        guard !question.onMac, question.more == nil, question.title.count <= 120, let yes = question.options.first(where: \.isMain) else { return nil }
        if let code = question.code, code.count > 160 || code.filter({ $0 == "\n" }).count > 3 { return nil }
        self.yes = yes
        word = yes.label.count <= 20 ? yes.label : "Yes"
        no = question.options.last { !$0.isMain && Self.isNo($0.label) }
        if no == nil, question.options.count > 1 { return nil }
    }

    static func isNo(_ label: String) -> Bool { label == "No" || label.hasPrefix("No,") || label.hasPrefix("Don’t") || label.hasPrefix("Don't") }
}

/// A new chat on its way to the Mac, or one that didn't make it.
private struct StartingRow: View {
    let link: MacLink
    let new: MacLink.Sent

    var body: some View {
        HStack(spacing: 14) {
            VoiceRing(mode: new.again == nil ? .working : .quiet).frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(new.text.isEmpty ? "Photo" : new.text).lineLimit(1)
                Text(new.again != nil ? "Not sent" : link.reach == .silent ? "Waiting for your Mac" : "Starting on your Mac").font(.subheadline).foregroundStyle(new.again == nil ? Ink.muted : Ink.danger)
            }
            Spacer(minLength: 0)
            if new.again != nil {
                Button(new.chat == nil ? "Send Again" : "Copy") {
                    if new.chat == nil { link.sendAgain(new) } else { UIPasteboard.general.string = new.text }
                }
                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                Button("Remove", systemImage: "xmark") { link.remove(new) }.labelStyle(.iconOnly).font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted).frame(width: 36, height: 44)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Your picture's place: the first letter of your name, as on the Mac.
struct Face: View {
    let link: MacLink
    let size: CGFloat
    var body: some View {
        let letter = (link.places?.person.first ?? link.pair?.name.first).map { String($0).uppercased() } ?? "S"
        Text(letter).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white).frame(width: size, height: size).background(Circle().fill(Ink.pair(0x6B4E9B, 0x6B4E9B)))
            .accessibilityHidden(true)
    }
}

enum AIName {
    @MainActor static func of(_ id: String) -> String { MacLink.shared.list?.ais.first { $0.id == id }?.name ?? id.prefix(1).uppercased() + id.dropFirst() }
}

/// When the Mac can't be reached, over what it last showed.
struct ReachCard: View {
    let link: MacLink

    var body: some View {
        if link.reach == .silent {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "laptopcomputer").foregroundStyle(Ink.muted).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(link.pair?.name ?? "Your Mac") isn’t answering").fontWeight(.semibold)
                        Text(link.trouble ?? "It may be asleep, or Shannon isn’t open on it. What you send waits until it’s back.").font(.subheadline).foregroundStyle(Ink.muted)
                    }
                }
                Button("Try Again") { link.tryAgain() }.buttonStyle(WideButton(height: 44))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.card))
        }
    }
}

/// For the pictures in the App Store: the example as it is with your own Mac.
private var isPictured: Bool {
    #if DEBUG
    ProcessInfo.processInfo.environment["SHANNON_PICTURED"] != nil
    #else
    false
    #endif
}

private struct ExampleCard: View {
    let link: MacLink
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("This is an example").fontWeight(.semibold)
                Text("Try anything. Your own chats show once you connect the Mac they run on.").font(.subheadline).foregroundStyle(Ink.muted)
            }
            Button("Connect My Mac") { link.disconnect() }.buttonStyle(WideButton(height: 44))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.card))
    }
}

struct ProblemCard: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(Ink.danger).accessibilityHidden(true)
            Text(text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", systemImage: "xmark", action: close).labelStyle(.iconOnly).font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted)
                .frame(width: 32, height: 32).contentShape(.rect).buttonStyle(.plain)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.card))
    }
}
