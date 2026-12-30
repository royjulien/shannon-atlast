import SwiftUI

/// Every chat on the Mac: those that need you first, then by project, as in its sidebar.
struct ChatsPlace: View {
    let link: MacLink
    @Environment(Way.self) private var way
    @AppStorage("profile") private var profile = ""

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
            VStack(spacing: 12) {
                ForEach(asking) { chat in AskingCard(link: link, chat: chat, project: list.projects.first { $0.id == chat.project }?.name) }
            }
            .padding(.top, asking.isEmpty ? 0 : 20)
            if chats.isEmpty, link.sent.isEmpty {
                VStack(spacing: 10) {
                    Text("No chats yet").font(Ink.title(24))
                    Text("Start one here, and your Mac gets to work.").foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                    Button("New Chat") { way.sheet = .new(project: nil) }.buttonStyle(WideButton(isMain: true)).frame(maxWidth: 260).padding(.top, 10)
                }
                .frame(maxWidth: .infinity).padding(.top, 90)
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        if let color = group.color { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10) }
                        Heading(group.title)
                        Spacer(minLength: 0)
                        if let project = group.project {
                            Button { way.sheet = .new(project: project) } label: {
                                Image(systemName: "plus").font(.system(size: 17, weight: .medium)).foregroundStyle(Ink.muted).frame(width: 44, height: 44).contentShape(.rect)
                            }
                            .buttonStyle(.plain).padding(.trailing, -12).accessibilityLabel("New chat in \(group.title)")
                        }
                    }
                    .frame(minHeight: 44)
                    ForEach(group.chats) { chat in
                        Button { way.path = [chat.id] } label: { ChatRow(chat: chat) }.buttonStyle(.plain)
                    }
                }
                .padding(.top, 18)
            }
        }
        .animation(.snappy, value: groups.map { $0.chats.map(\.id) })
    }

    private var asking: [ChatList.Chat] { chats.filter { $0.state == .needsYou } }

    /// What went wrong with a new chat, or one that isn't on the Mac any more: there's no other place to say it.
    private var homeless: [UUID?] {
        let schedules = Set((link.places?.schedules ?? []).map(\.id))
        return link.problems.keys.filter { id in isGone(id) && !(id.map(schedules.contains) ?? false) }.sorted { ($0?.uuidString ?? "") < ($1?.uuidString ?? "") }
    }
    private func isGone(_ chat: UUID?) -> Bool { chat == nil || !list.chats.contains { $0.id == chat } }

    private struct Group: Identifiable { let id: String, title: String; var color: Color?, project: UUID?; let chats: [ChatList.Chat] }

    private var groups: [Group] {
        let rest = chats.filter { $0.state != .needsYou }
        var groups: [Group] = []
        for project in list.projects {
            let its = rest.filter { $0.project == project.id && !$0.scheduled }
            if !its.isEmpty { groups.append(Group(id: project.id.uuidString, title: project.name, color: Ink.pair(project.dark, project.light), project: project.id, chats: its)) }
        }
        let known = Set(list.projects.map(\.id)), others = rest.filter { !$0.scheduled && !($0.project.map(known.contains) ?? false) }
        if !others.isEmpty { groups.append(Group(id: "others", title: "Other chats", chats: others)) }
        let scheduled = rest.filter(\.scheduled)
        if !scheduled.isEmpty { groups.append(Group(id: "scheduled", title: "Scheduled", chats: scheduled)) }
        return groups
    }
}

private struct ChatRow: View {
    let chat: ChatList.Chat

    var body: some View {
        HStack(spacing: 14) {
            VoiceRing(chat.state).frame(width: 16, height: 16)
            Text(chat.title).fontWeight(chat.state == .done ? .semibold : .regular).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 46)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(chat.title), \(chat.state.words)")
    }
}

/// A chat that waits for you, with its answer at hand when all of the question fits here.
private struct AskingCard: View {
    let link: MacLink
    let chat: ChatList.Chat
    let project: String?
    @Environment(Way.self) private var way

    private var question: Talk.Question? { chat.question.flatMap { link.answered.contains($0.id) ? nil : $0 } }
    private var isAnswered: Bool { chat.question.map { link.answered.contains($0.id) } == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { way.path = [chat.id] } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VoiceRing(isAnswered ? .working : .needsYou).frame(width: 18, height: 18).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chat.title).fontWeight(.semibold).lineLimit(2)
                        Text(question?.title ?? chat.asks ?? "It needs you").font(.subheadline).foregroundStyle(Ink.muted).lineLimit(3)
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
        .padding(16)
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
