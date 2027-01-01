import SwiftUI

/// Every chat on the Mac, by project, as in its sidebar.
struct AllChatsView: View {
    let link: MacLink
    @Environment(Way.self) private var way
    @AppStorage("profile") private var profile = ""
    @AppStorage(MacSize.key) private var sizedAsMac = true
    /// What the iPhone's own text size makes of a point.
    @ScaledMetric(relativeTo: .body) private var unit = 1.0

    private var list: ChatList { link.list ?? ChatList() }
    /// The one picked, if the Mac still has it.
    private var shown: String? { list.profiles.contains { $0.id == profile } && list.profiles.count > 1 ? profile : nil }
    private var chats: [ChatList.Chat] { list.chats(in: profile) }

    var body: some View {
        PlacePage("All chats") { SearchButton() } content: {
            VStack(spacing: 0) { ChatsNotes(link: link).padding(.horizontal, -20) }.padding(.top, 6)
            if chats.isEmpty { Text("No chats yet").foregroundStyle(Ink.muted).padding(.top, 20) }
            ForEach(list.projects.filter { shown == nil || $0.profiles.contains(shown ?? "") }) { section($0) }
            let others = chats.filter { !$0.isRun && !isKnown($0.project) }, runs = chats.filter { $0.isRun && !isKnown($0.project) }
            if !others.isEmpty || !runs.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if !list.projects.isEmpty, !others.isEmpty { heading("Other chats") }
                    rows(others)
                    scheduled(runs, in: nil)
                }
                .padding(.top, list.projects.isEmpty ? 14 : size.above)
            }
        }
        .animation(.snappy(duration: 0.2), value: chats.map(\.id))
        .animation(.snappy(duration: 0.2), value: link.folds.all)
        .animation(.snappy(duration: 0.2), value: size)
    }

    // MARK: As in the Mac's sidebar

    private var size: RowSize { RowSize(list.look, follows: sizedAsMac, unit: unit) }
    private func isKnown(_ project: UUID?) -> Bool { list.projects.contains { $0.id == project } }
    private func isFolded(_ key: String, _ mac: Bool?) -> Bool { link.folds.all.isFolded(key, onMac: mac ?? false) }
    private func toggle(_ key: String, _ mac: Bool?) { link.folds.toggle(key, onMac: mac ?? false) }

    private func heading(_ words: String) -> some View {
        Text(words).font(.system(size: size.small, weight: .semibold)).foregroundStyle(Ink.faint).lineLimit(1).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, minHeight: size.row, alignment: .leading)
    }

    private func section(_ project: ChatList.Project) -> some View {
        let its = chats.filter { $0.project == project.id }, key = project.id.uuidString, folded = isFolded(key, project.isFolded)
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
                    if !folded { threads(block.chats) }
                }
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.pair(group.dark, group.light).opacity(0.10)))
                // Its circles stay in line with the others.
                .padding(.horizontal, -8).padding(.bottom, 3)
            } else { threads(block.chats) }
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

    /// Each chat, and under it those it's linked with.
    private func threads(_ chats: [ChatList.Chat]) -> some View {
        ForEach(ChatList.rows(of: chats) { isFolded($0.id.uuidString, $0.foldsHelpers) }, id: \.chat.id) { row($0.chat, $0.place) }
    }

    @ViewBuilder private func row(_ chat: ChatList.Chat, _ place: ChatList.Place? = nil) -> some View {
        let button = Button { way.path = [chat.id] } label: { ChatRow(link: link, chat: chat, list: list, size: size, stands: stands(chat, place), isLinked: place?.isHelper == true) }.buttonStyle(.plain)
        switch place {
        case nil: button
        case .lead(let helpers):
            let folded = isFolded(chat.id.uuidString, chat.foldsHelpers)
            HStack(spacing: 0) {
                button
                Button { toggle(chat.id.uuidString, chat.foldsHelpers) } label: {
                    HStack(spacing: 6) {
                        if folded { Text("\(helpers.count)").font(.system(size: size.small)).monospacedDigit() }
                        Fold(isFolded: folded, size: size)
                    }
                    .foregroundStyle(Ink.faint).frame(minWidth: 44, minHeight: size.row).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.trailing, -12)
                .accessibilityLabel(helpers.count == 1 ? "1 linked chat" : "\(helpers.count) linked chats").accessibilityValue(folded ? "Folded" : "Open")
            }
        case .helper(_, let isLast):
            button.padding(.leading, size.circle * 1.8)
                .overlay { ThreadLine(isLast: isLast, x: size.circle / 2, end: size.circle * 1.3).stroke(Ink.pair(0x4A443E, 0xB9B1A9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }

    /// The chats a folded row's circle speaks for, besides its own.
    private func stands(_ chat: ChatList.Chat, _ place: ChatList.Place?) -> [ChatList.Chat] {
        if case .lead(let helpers)? = place, isFolded(chat.id.uuidString, chat.foldsHelpers) { helpers } else { [] }
    }
}

private extension ChatList.Chat {
    /// A schedule's run, listed under Scheduled. One you put in a group stays in it.
    var isRun: Bool { scheduled && group == nil }
}

private extension ChatList.Place {
    var isHelper: Bool { if case .helper = self { true } else { false } }
}

/// From the chat above to this one, and on to the next: as in the Mac's sidebar.
private struct ThreadLine: Shape {
    let isLast: Bool, x: CGFloat, end: CGFloat

    func path(in rect: CGRect) -> Path {
        let middle = rect.midY, bend = min(7, end - x)
        return Path { path in
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: isLast ? middle - bend : rect.maxY))
            path.move(to: CGPoint(x: x, y: middle - bend))
            path.addQuadCurve(to: CGPoint(x: x + bend, y: middle), control: CGPoint(x: x, y: middle))
            path.addLine(to: CGPoint(x: end, y: middle))
        }
    }
}

/// The arrow of what folds.
private struct Fold: View {
    let isFolded: Bool, size: RowSize
    var body: some View { Image(systemName: "chevron.down").font(.system(size: size.small * 0.75, weight: .semibold)).rotationEffect(.degrees(isFolded ? -90 : 0)) }
}

private struct ChatRow: View {
    let link: MacLink, chat: ChatList.Chat, list: ChatList, size: RowSize
    /// The linked chats folded under it, and whether it's one itself.
    var stands: [ChatList.Chat] = [], isLinked = false

    var body: some View {
        HStack(spacing: size.circle * 0.8) {
            ChatCircle(chat, in: list, as: ChatState.together(([chat] + stands).map { link.state(of: $0) }), size: size.circle)
            HStack(spacing: 7) {
                Text(chat.title).font(.system(size: size.text, weight: chat.state == .done || chat.state == .needsYou ? .semibold : .regular)).lineLimit(1)
                if chat.isPinned == true { Image(systemName: "pin").font(.system(size: size.small * 0.8, weight: .medium)).foregroundStyle(Ink.faint) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let at = chat.at { TimelineView(.everyMinute) { Text(at.short($0.date)) }.font(.system(size: size.small)).foregroundStyle(Ink.faint).fixedSize() }
        }
        .frame(minHeight: size.row)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([chat.title, chat.ai == list.usualAI ? nil : AIName.of(chat.ai), isLinked ? "linked" : nil, chat.isPinned == true ? "pinned" : nil, chat.state.words].compactMap { $0 }.joined(separator: ", "))
    }
}

/// A new chat on its way to the Mac, or one that didn't make it.
struct StartingRow: View {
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

/// Yours: the profile you're in, or the first letter of your name, as on the Mac.
struct Face: View {
    let link: MacLink
    let size: CGFloat
    @AppStorage("profile") private var profile = ""

    var body: some View {
        if let list = link.list, list.profiles.count > 1, list.profiles.contains(where: { $0.id == profile }) { ProfilePicture(link: link, profile: profile, size: size) } else {
            let letter = (link.places?.person.first ?? link.pair?.name.first).map { String($0).uppercased() } ?? "S"
            Text(letter).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white).frame(width: size, height: size).background(Circle().fill(Ink.pair(0x6B4E9B, 0x6B4E9B)))
                .accessibilityHidden(true)
        }
    }
}

struct SearchButton: View {
    @Environment(Way.self) private var way
    var body: some View { CircleButton("Search", "magnifyingglass") { withAnimation(.snappy(duration: 0.2)) { way.searches = true } } }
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
var isPictured: Bool {
    #if DEBUG
    ProcessInfo.processInfo.environment["SHANNON_PICTURED"] != nil
    #else
    false
    #endif
}

struct ExampleCard: View {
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
