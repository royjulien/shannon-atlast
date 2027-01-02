import SwiftUI

/// You: how much of your plan is used, what the chats show, the Mac, its plugins and the settings.
struct AccountView: View {
    let link: MacLink
    @Environment(\.dismiss) private var dismiss
    @Environment(Way.self) private var way
    @AppStorage("profile") private var profile = ""
    private enum Page: Hashable { case plugins, settings }

    private var list: ChatList { link.list ?? ChatList() }
    private var picked: String { list.profiles.contains { $0.id == profile } ? profile : "" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let limits = link.places?.limits, !limits.isEmpty { LimitsBox(limits: limits, severalAIs: Set(limits.map(\.ai)).count > 1).padding(.bottom, 24) }
                    if list.profiles.count > 1 {
                        Heading("Browser profile").padding(.bottom, 10)
                        Box {
                            pick("Everything", "")
                            ForEach(list.profiles) { pick($0.name, $0.id) }
                        }
                        .padding(.bottom, 24)
                    }
                    Box {
                        HStack(spacing: 14) {
                            Image(systemName: "laptopcomputer").font(.system(size: 17)).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) { Text(link.pair?.name ?? "Your Mac"); Text(link.trouble ?? now).font(.subheadline).foregroundStyle(Ink.muted) }
                        }
                        .boxRow(64).accessibilityElement(children: .combine)
                        NavigationLink(value: Page.plugins) { line("Plugins", "powerplug") }.buttonStyle(.plain)
                        NavigationLink(value: Page.settings) { line("Settings", "slider.horizontal.3") }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 24)
            }
            .background(Ink.sheet.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 14) {
                    Face(link: link, size: 52)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(link.places.flatMap { $0.person.isEmpty ? nil : $0.person } ?? "You").font(Ink.title(24)).lineLimit(1).accessibilityAddTraits(.isHeader)
                        if let account = link.places?.account { Text(account).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.middle) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    CircleButton("Close", "xmark") { dismiss() }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12).background(Ink.sheet)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Page.self) { page in
                Group {
                    switch page {
                    case .plugins: PluginsView(link: link).onAppear { way.showsPlugins = true }.onDisappear { way.showsPlugins = false }
                    case .settings: SettingsView(link: link)
                    }
                }
                .toolbar(.visible, for: .navigationBar)
            }
        }
    }

    private func pick(_ name: String, _ id: String) -> some View {
        Button { profile = id } label: {
            HStack(spacing: 14) { if !id.isEmpty { ProfilePicture(link: link, profile: id, size: 26) }; Text(name).frame(maxWidth: .infinity, alignment: .leading); if picked == id { Image(systemName: "checkmark").fontWeight(.semibold) } }.boxRow()
        }
        .buttonStyle(.plain).accessibilityAddTraits(picked == id ? .isSelected : [])
    }

    private func line(_ name: String, _ symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 24)
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.faint)
        }
        .boxRow()
    }

    private var now: String {
        switch link.reach { case .near: "Connected on the same Wi-Fi"; case .far: "Connected through iCloud"; case .looking: "Looking for it"; case .silent: "Not answering" }
    }
}

private struct LimitsBox: View {
    let limits: [Places.Limit]
    let severalAIs: Bool

    var body: some View {
        Box {
            ForEach(limits) { limit in
                let used = min(max(limit.percent, 0), 100)
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(severalAIs ? "\(limit.ai), \(limit.title.prefix(1).lowercased() + limit.title.dropFirst())" : limit.title); Spacer(); Text("\(Int(used.rounded()))% used").foregroundStyle(Ink.muted).monospacedDigit() }
                    Capsule().fill(Ink.raised).frame(height: 6).overlay(alignment: .leading) {
                        GeometryReader { space in Capsule().fill(used >= 90 ? Ink.danger : Ink.text).frame(width: max(used > 0 ? 6 : 0, space.size.width * used / 100)) }
                    }
                    if let resets = limit.resetsAt { Text("Starts again \(resets.spoken.lowercasedDay).").font(.subheadline).foregroundStyle(Ink.muted) }
                }
                .padding(.vertical, 4).boxRow().accessibilityElement(children: .combine)
            }
        }
    }
}

private extension String {
    /// "Today at…" in the middle of a sentence. Weekdays and months keep their capital.
    var lowercasedDay: String { hasPrefix("Today") || hasPrefix("Tomorrow") || hasPrefix("Yesterday") ? prefix(1).lowercased() + dropFirst() : self }
}

/// Claude's plugins on the Mac, on or off.
private struct PluginsView: View {
    let link: MacLink

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Skills and tools for Claude. They run on your Mac, and a change counts for chats started after it.").font(.subheadline).foregroundStyle(Ink.muted)
                if let problem = link.problems[nil] { ProblemCard(text: problem) { link.dismissProblem(nil) } }
                if let plugins = link.places?.plugins, !plugins.isEmpty {
                    Box {
                        ForEach(plugins) { one in
                            Toggle(isOn: Binding(get: { one.isOn }, set: { link.give(.plugin(one.id, isOn: $0)) })) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(one.name).fontWeight(.semibold)
                                    if let what = one.what, !what.isEmpty { Text(what).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(2) }
                                }
                            }
                            .tint(Ink.running).boxRow(68)
                        }
                    }
                } else { Waiting(link: link, isReading: link.places?.plugins == nil, title: "No plugins", words: "Add some in Shannon on your Mac, under Plugins.") }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        }
        .background(Ink.sheet.ignoresSafeArea())
        .navigationTitle("Plugins").navigationBarTitleDisplayMode(.inline)
    }
}
