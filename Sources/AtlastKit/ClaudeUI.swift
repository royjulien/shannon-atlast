import SwiftUI

extension Color {
    /// Claude's orange, used only for Claude.
    static let claude = Color(nsColor: Look.claude)
}

extension Session {
    /// The circle that says what this chat does with its tabs.
    var ring: VoiceRing.Mode { question != nil ? .needsYou : isDone ? .done : paused ? .quiet : .working }

    /// What it's doing in one of its tabs, in words; nil when it isn't in that one. It goes back and forth between
    /// several, so one it was in a moment ago still counts.
    func doing(in tab: BrowserTab) -> String? {
        guard !isDone else { return nil }
        if let question { return tab.id == (question.tab ?? activeTab?.id) ? "Needs you" : nil }
        if tab.id == activeTab?.id { return paused ? "Paused" : status }
        guard !paused, let did = tab.claudeDid, did.at.timeIntervalSinceNow > -15 else { return nil }
        return did.line
    }
}

/// Claude's tabs, after yours: one group per chat, and only those signed in as the profile you're in. Pointing at one
/// lists its tabs, a click shows them all at once. Once that Claude is done, the group turns gray and offers to keep
/// or close them.
struct ClaudeGroups: View {
    var height: CGFloat = 32
    var room = Room.full
    @Environment(Browser.self) private var browser

    /// What a group shows when several chats share the row: first the buttons go (its list has them too), then all
    /// but one site.
    enum Room: CaseIterable { case full, noButtons, oneSite }

    var body: some View {
        let groups = browser.claudeGroups
        HStack(spacing: 6) {
            ForEach(groups) { ClaudeGroup(session: $0, height: height, room: room) }
        }
        .animation(.snappy(duration: 0.2), value: groups.map { "\($0.id)\($0.tabs.count)\($0.isDone)" })
        .fixedSize()
    }
}

private struct ClaudeGroup: View {
    let session: Session
    let height: CGFloat
    let room: ClaudeGroups.Room
    @Environment(Browser.self) private var browser
    @State private var overGroup = false
    @State private var overList = false
    @State private var listed = false
    @State private var pending: Task<Void, Never>?

    var body: some View {
        let tabs = browser.claudeTabs(of: session)
        let done = session.isDone, buttons = done && room == .full
        let watching = browser.seen == session.id || tabs.contains { $0.id == browser.focusedClaudeTabID }
        HStack(spacing: 4) {
            Button { listed = false; browser.see(session) } label: {
                HStack(spacing: session.ai == nil ? 9 : 5) {
                    AIRing(session: session)
                    HStack(spacing: 3) { ForEach(Self.sites(tabs, most: room == .oneSite ? 1 : 3)) { Favicon(url: $0.address, title: $0.displayTitle) } }
                    Text("\(tabs.count)").font(Look.bodyStrong.monospacedDigit()).foregroundStyle(.look(Look.text))
                }
                .padding(.leading, session.ai == nil ? 10 : 4)
                .padding(.trailing, buttons ? 6 : 12)
                .frame(height: height)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel("\(session.who)’s \(tabs.count) tab\(tabs.count == 1 ? "" : "s"), \(session.title)")
            if buttons {
                Button("Keep") { browser.keepTabs(of: session) }.buttonStyle(GroupButton()).help("Make them your own tabs")
                Button("Close") { browser.closeClaudeTabs(of: session) }.buttonStyle(GroupButton()).help("Close the tabs of “\(session.title)”")
                    .padding(.trailing, 4)
            }
        }
        .background(Capsule().fill(done ? Color.look(Look.raised) : Color.claude.opacity(0.17)))
        .overlay { if watching { Capsule().strokeBorder(.look(done ? Look.fieldEdge : Look.claude), lineWidth: 1.5) } }
        .onHover { overGroup = $0; follow() }
        .pops($listed, width: 320, align: .trailing) {
            ClaudeTabList(session: session) { listed = false }.onHover { overList = $0; follow() }
        }
        .contextMenu { ClaudeTabsMenu(session: session) }
        .accessibilityElement(children: .contain)
    }

    /// The first of each site, three at most.
    private static func sites(_ tabs: [BrowserTab], most: Int) -> [BrowserTab] {
        var seen = Set<String>()
        return Array(tabs.filter { seen.insert($0.address?.host() ?? $0.displayTitle).inserted }.prefix(most))
    }

    /// The list opens a moment after the pointer arrives, and goes a moment after it leaves both.
    private func follow() {
        pending?.cancel()
        let inside = overGroup || (listed && overList)
        guard inside != listed else { return }
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(inside ? 120 : 280))
            guard !Task.isCancelled, NSEvent.pressedMouseButtons == 0 || !inside else { return }
            listed = inside
            if !inside { overList = false }
        }
    }
}

private struct GroupButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.text))
            .padding(.horizontal, 9).frame(height: 24)
            .background(Capsule().fill(.look(Look.on)))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .padding(.vertical, 2)
            .contentShape(.rect)
            .fixedSize()
    }
}

/// All of one chat's tabs, by title, with what Claude does in each.
private struct ClaudeTabList: View {
    let session: Session
    let done: () -> Void
    @Environment(Browser.self) private var browser

    var body: some View {
        let tabs = browser.claudeTabs(of: session)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                AIMarkView(ai: session.ai, size: 13)
                Text(session.ai.map { "\($0.name): \(session.title)" } ?? session.title).font(Look.labelStrong).foregroundStyle(.look(Look.faint)).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            ScrollView {
                VStack(spacing: 0) { ForEach(tabs) { ClaudeTabRow(tab: $0, session: session, done: done) } }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 396)
            .fixedSize(horizontal: false, vertical: true)
            Button { done(); browser.see(session) } label: {
                Text(tabs.count == 1 ? "See it" : tabs.count == 2 ? "See both at once" : "See all \(tabs.count) at once").frame(maxWidth: .infinity)
            }
            .buttonStyle(.look)
            .padding(.horizontal, 2).padding(.top, 6).padding(.bottom, 2)
            if session.isDone {
                HStack(spacing: 6) {
                    Button { done(); browser.keepTabs(of: session) } label: { Text("Keep them").frame(maxWidth: .infinity) }.help("Make them your own tabs")
                    Button { done(); browser.closeClaudeTabs(of: session) } label: { Text("Close them").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.look)
                .padding(.horizontal, 2).padding(.top, 4).padding(.bottom, 2)
            }
        }
        .contentShape(.rect)
    }
}

private struct ClaudeTabRow: View {
    let tab: BrowserTab
    let session: Session
    let done: () -> Void
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    var body: some View {
        let doing = session.doing(in: tab)
        LookMenuRow(tab.displayTitle, detail: doing ?? tab.site, selected: browser.focusedClaudeTabID == tab.id, height: 44) {
            Favicon(url: tab.address, title: tab.displayTitle)
                .opacity(tab.isLoading ? 0.3 : 1)
                .overlay { if tab.isLoading { ProgressView().controlSize(.mini) } }
        } trailing: {
            if hovering { Color.clear.frame(width: 22, height: 1) }
            else if doing != nil { VoiceRing(mode: session.ring).frame(width: 14, height: 14) }
            else if session.isDone { Image(systemName: "checkmark").font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.muted)) }
        } action: { done(); browser.focusClaudeTab(tab) }
            .overlay(alignment: .trailing) {
                if hovering { LookIcon("xmark", "Close tab", size: 11) { browser.close(tab) }.padding(.trailing, 6) }
            }
            .onHover { hovering = $0 }
            .contextMenu { ClaudeTabMenu(tab: tab) }
    }
}

extension BrowserTab {
    /// Its site, as people write it.
    var site: String { address?.host()?.withoutWWW ?? "New tab" }
}

/// For one of Claude's tabs.
struct ClaudeTabMenu: View {
    let tab: BrowserTab
    @Environment(Browser.self) private var browser
    var body: some View {
        Button("Watch in a New Window") { browser.openInNewWindow(claudeTab: tab) }
        Button("Take Over") { browser.takeOver(tab) }
        Button("Close Tab") { browser.close(tab) }
    }
}

/// For all the tabs of one chat.
struct ClaudeTabsMenu: View {
    let session: Session
    @Environment(Browser.self) private var browser

    var body: some View {
        if session.chat != nil { Button("Go to “\(session.title)”") { session.showChat() } }
        Button("See All Its Tabs at Once") { browser.see(session) }
        if session.paused || !session.isDone { Button(session.paused ? "Go On" : "Pause") { session.paused.toggle() } }
        Divider()
        Button("Keep Tabs") { browser.keepTabs(of: session) }
        Button(session.isDone ? "Close Tabs" : "Close Tabs, Even While \(session.who) Works") { browser.closeClaudeTabs(of: session) }
    }
}
