import SwiftUI

/// Every chat on the Mac: those that need you first, then by project, as in its sidebar.
struct ChatsView: View {
    @Bindable var link: MacLink
    @State private var path: [UUID] = []
    @State private var starts = false
    @State private var settings = false
    @AppStorage("profile") private var profile = ""

    private var list: ChatList { link.list ?? ChatList() }
    /// The one picked, if the Mac still has it.
    private var shown: String? { list.profiles.contains { $0.id == profile } && list.profiles.count > 1 ? profile : nil }
    private var chats: [ChatList.Chat] { list.chats.filter { shown == nil || $0.profile == shown } }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .background(Ink.page.ignoresSafeArea())
                .navigationTitle("Chats")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Settings", systemImage: "gearshape") { settings = true } }
                    if list.profiles.count > 1 { ToolbarItem(placement: .topBarTrailing) { profiles } }
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    ToolbarItem(placement: .topBarTrailing) { Button("New Chat", systemImage: "square.and.pencil") { starts = true }.disabled(link.list == nil || link.isGone) }
                }
                .navigationDestination(for: UUID.self) { ChatView(link: link, chat: $0) }
        }
        .sheet(isPresented: $starts) { NewChatView(link: link, profile: shown) }
        .sheet(isPresented: $settings) { SettingsView(link: link) }
        .onChange(of: path) { _, path in link.chat = path.last }
        .onChange(of: link.started) { _, chat in
            guard let chat else { return }
            starts = false
            path = [chat]
            link.openedStarted()
        }
        .onChange(of: link.reach) { openWhatYouCameFor() }
        .onChange(of: link.list) { openWhatYouCameFor() }
        .onChange(of: link.cameFor) { openWhatYouCameFor() }
        #if DEBUG
        .onAppear { if let open = Demo.opens { path = [open] }; if Demo.shows("new") { starts = true }; if Demo.shows("settings") { settings = true } }
        #endif
    }

    /// The notification can't say which chat: when there's only one it can be, that one opens.
    private func openWhatYouCameFor() {
        guard let state = link.cameFor, link.reach == .near || link.reach == .far else { return }
        link.cameFor = nil
        let those = list.chats.filter { $0.state == state }
        if those.count == 1 { path = [those[0].id] } else if !those.isEmpty { path = []; profile = "" }
    }

    private var profiles: some View {
        Menu {
            Picker("Profile", selection: $profile) {
                Text("All profiles").tag("")
                ForEach(list.profiles) { Text($0.name).tag($0.id) }
            }
        } label: { Label("Profile", systemImage: shown == nil ? "person.crop.circle" : "person.crop.circle.fill") }
            .accessibilityValue(list.profiles.first { $0.id == shown }?.name ?? "All profiles")
    }

    @ViewBuilder private var content: some View {
        if link.isGone {
            ContentUnavailableView {
                Text("This iPhone was disconnected").font(Ink.title(24))
            } description: { Text("Someone disconnected it in Shannon’s Settings on your Mac. Scan a new code to connect it again.") } actions: {
                Button("Connect Again") { link.disconnect() }.buttonStyle(WideButton(isMain: true)).frame(maxWidth: 280)
            }
        } else if link.list == nil {
            VStack(spacing: 18) {
                VoiceRing(mode: .working).frame(width: 56, height: 56)
                Text(link.reach == .silent ? "Your Mac isn’t answering" : "Looking for your Mac").font(Ink.title(22))
                if link.reach == .silent {
                    Text(link.trouble ?? "It may be asleep, or Shannon isn’t open on it.").font(.callout).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                    Button("Connect Again") { link.disconnect() }.buttonStyle(WideButton()).frame(maxWidth: 240).padding(.top, 8)
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if chats.isEmpty {
            ContentUnavailableView {
                Text("No chats yet").font(Ink.title(24))
            } description: { Text("Start one here, and your Mac gets to work.") } actions: {
                Button("New Chat") { starts = true }.buttonStyle(WideButton(isMain: true)).frame(maxWidth: 280)
            }
        } else { rows }
    }

    /// What went wrong with a new chat, or one that isn't on the Mac any more: there's no other place to say it.
    private var homeless: [UUID?] { link.problems.keys.filter(isGone).sorted { ($0?.uuidString ?? "") < ($1?.uuidString ?? "") } }
    private func isGone(_ chat: UUID?) -> Bool { chat == nil || !list.chats.contains { $0.id == chat } }

    private struct Group: Identifiable { let id: String, title: String, color: Color?, chats: [ChatList.Chat] }

    private var groups: [Group] {
        let rest = chats.filter { $0.state != .needsYou }, asking = chats.filter { $0.state == .needsYou }
        var groups: [Group] = []
        if !asking.isEmpty { groups.append(Group(id: "asking", title: "Needs you", color: nil, chats: asking)) }
        for project in list.projects {
            let its = rest.filter { $0.project == project.id && !$0.scheduled }
            if !its.isEmpty { groups.append(Group(id: project.id.uuidString, title: project.name, color: Ink.pair(project.dark, project.light), chats: its)) }
        }
        let known = Set(list.projects.map(\.id)), others = rest.filter { !$0.scheduled && !($0.project.map(known.contains) ?? false) }
        if !others.isEmpty { groups.append(Group(id: "others", title: "Other chats", color: nil, chats: others)) }
        let scheduled = rest.filter(\.scheduled)
        if !scheduled.isEmpty { groups.append(Group(id: "scheduled", title: "Scheduled", color: nil, chats: scheduled)) }
        return groups
    }

    private var rows: some View {
        List {
            ReachLine(link: link)
            ForEach(homeless, id: \.self) { chat in ProblemLine(text: link.problems[chat] ?? "") { link.dismissProblem(chat) } }
            ForEach(link.sent.filter { $0.chat == nil || ($0.again != nil && isGone($0.chat)) }) { new in
                HStack(spacing: 14) {
                    VoiceRing(mode: new.again == nil ? .working : .quiet).frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(new.text.isEmpty ? "Photo" : new.text).lineLimit(1)
                        Text(new.again != nil ? "Not sent" : link.reach == .silent ? "Waiting for your Mac" : "Starting on your Mac").font(.subheadline).foregroundStyle(new.again == nil ? Ink.muted : Ink.danger)
                    }
                    if new.again != nil {
                        Spacer(minLength: 0)
                        Button(new.chat == nil ? "Send again" : "Copy") {
                            if new.chat == nil { link.sendAgain(new) } else { UIPasteboard.general.string = new.text }
                        }
                        .font(.subheadline.weight(.semibold)).buttonStyle(.plain).frame(minHeight: 44)
                    }
                }
                .swipeActions { if new.again != nil { Button("Remove", role: .destructive) { link.remove(new) } } }
                .row()
            }
            ForEach(groups) { group in
                Section {
                    ForEach(group.chats) { chat in
                        NavigationLink(value: chat.id) { ChatRow(chat: chat, place: group.id == "asking" ? project(of: chat) : nil, severalAIs: severalAIs) }.row()
                    }
                } header: {
                    HStack(spacing: 8) {
                        if let color = group.color { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10) }
                        Text(group.title).font(.subheadline.weight(.semibold)).foregroundStyle(group.id == "asking" ? Ink.needsYou : Ink.faint)
                    }
                    .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .animation(.snappy, value: groups.map { $0.chats.map(\.id) })
    }

    private var severalAIs: Bool { Set(list.chats.map(\.ai)).count > 1 }
    private func project(of chat: ChatList.Chat) -> String? { list.projects.first { $0.id == chat.project }?.name }
}

private extension View {
    func row() -> some View { listRowBackground(Ink.card).listRowSeparatorTint(Ink.line) }
}

private struct ChatRow: View {
    let chat: ChatList.Chat
    let place: String?
    let severalAIs: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            VoiceRing(chat.state).frame(width: 20, height: 20).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
            VStack(alignment: .leading, spacing: 3) {
                Text(chat.title).font(.body.weight(chat.state == .done || chat.state == .needsYou ? .semibold : .regular)).lineLimit(2)
                if let asks = chat.asks { Text(asks).font(.subheadline).foregroundStyle(Ink.text).lineLimit(3) }
                if let small { Text(small).font(.footnote).foregroundStyle(Ink.faint).lineLimit(1) }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([chat.title, chat.state.words, chat.asks, small].compactMap { $0 }.joined(separator: ", "))
    }

    private var small: String? {
        let words = [place, severalAIs ? AIName.of(chat.ai) : nil].compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: ", ")
    }
}

enum AIName {
    @MainActor static func of(_ id: String) -> String { MacLink.shared.list?.ais.first { $0.id == id }?.name ?? id.prefix(1).uppercased() + id.dropFirst() }
}

/// When the Mac can't be reached, over what it last showed.
struct ReachLine: View {
    let link: MacLink

    var body: some View {
        if link.reach == .silent {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "moon.zzz").foregroundStyle(Ink.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(link.pair?.name ?? "Your Mac") isn’t answering").font(.subheadline.weight(.semibold))
                    Text(link.trouble ?? "It may be asleep, or Shannon isn’t open on it. What you send waits until it’s back.").font(.subheadline).foregroundStyle(Ink.muted)
                }
            }
            .padding(.vertical, 4)
            .listRowBackground(Ink.raised)
            .accessibilityElement(children: .combine)
        }
    }
}

struct ProblemLine: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(Ink.danger)
            Text(text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", systemImage: "xmark", action: close).labelStyle(.iconOnly).font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted)
                .frame(width: 32, height: 32).contentShape(.rect).buttonStyle(.plain)
        }
        .listRowBackground(Ink.raised)
    }
}
