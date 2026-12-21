import SwiftUI

extension Color {
    /// Claude's orange, used only for Claude.
    static let claude = Color(nsColor: Look.claude)
}

/// Claude's spark mark, drawn as a vector so it stays crisp at any size.
struct ClaudeSpark: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        // Twelve slightly irregular rays, like a hand-cut asterisk.
        let rays: [(angle: Double, length: Double, width: Double)] = [
            (0, 1.0, 0.17), (29, 0.86, 0.15), (61, 0.97, 0.16), (90, 0.9, 0.15),
            (118, 1.0, 0.17), (151, 0.84, 0.15), (180, 0.98, 0.16), (209, 0.88, 0.15),
            (241, 1.0, 0.17), (270, 0.86, 0.15), (299, 0.96, 0.16), (331, 0.9, 0.15),
        ]
        var result = Path()
        for item in rays {
            let width = radius * item.width
            let bar = Path(roundedRect: CGRect(x: -width / 2, y: -width / 2,
                                               width: radius * item.length + width / 2, height: width),
                           cornerRadius: width / 2)
            let transform = CGAffineTransform(translationX: center.x, y: center.y)
                .rotated(by: CGFloat(item.angle * .pi / 180))
            result.addPath(bar, transform: transform)
        }
        return result
    }
}

// MARK: - Claude's tabs

/// Claude's tabs at the end of the tab strip: one group per chat, and only those signed in as the profile
/// you're in. A group says which chat it is while you point at it or watch one of its tabs; once that
/// Claude is done it turns grey and offers to keep or close them.
struct ClaudeGroups: View {
    /// Your own tabs leave room for words here.
    var roomy = true
    @Environment(Browser.self) private var browser

    var body: some View {
        let groups = browser.claudeGroups
        let elsewhere = browser.claudeElsewhere
        HStack(spacing: 6) {
            ForEach(groups) { ClaudeGroup(session: $0, roomy: roomy && groups.count == 1) }
            if !elsewhere.isEmpty { ClaudeElsewhere(places: elsewhere) }
        }
        .animation(.snappy(duration: 0.2), value: groups.map { "\($0.id)\($0.tabs.count)\($0.isDone)\($0.folded)" })
        .fixedSize()
    }
}

private struct ClaudeGroup: View {
    let session: Session
    /// Alone in the strip: room for words on its buttons.
    let roomy: Bool
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    static let height: CGFloat = 30

    var body: some View {
        let tabs = browser.claudeTabs(of: session)
        let done = session.isDone
        let watching = tabs.contains { $0.id == browser.focusedClaudeTabID }
        HStack(spacing: 2) {
            Button { withAnimation(.snappy(duration: 0.2)) { session.folded.toggle() } } label: {
                HStack(spacing: 5) {
                    if done {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.look(Look.muted))
                    } else {
                        ClaudeSpark().fill(Color.claude).frame(width: 12, height: 12)
                    }
                    if session.folded { Text("\(tabs.count)").font(Look.labelStrong.monospacedDigit()).foregroundStyle(.look(Look.text)) }
                }
                .frame(minWidth: 24)
                .frame(height: Self.height)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(session.folded ? "Show the \(tabs.count) tab\(tabs.count == 1 ? "" : "s") of “\(session.title)”" : "Fold the tabs of “\(session.title)”")
            .accessibilityLabel(session.folded ? "Show Claude’s tabs, \(session.title)" : "Fold Claude’s tabs, \(session.title)")
            if !session.folded {
                if watching || (roomy && (hovering || done)) {
                    Text(done ? "\(session.title) is done" : session.title)
                        .font(Look.label).foregroundStyle(.look(Look.text)).lineLimit(1)
                        .frame(maxWidth: 190).fixedSize()
                        .padding(.horizontal, 4)
                        .transition(.opacity)
                }
                if tabs.count > ClaudeTabStack.most {
                    ClaudeTabStack(tabs: tabs, session: session)
                } else {
                    ForEach(tabs) { ClaudeTabTile(tab: $0, title: session.title) }
                }
                if done, !roomy {
                    LookIcon("xmark", "Close the tabs of “\(session.title)”, which is done", size: 10, box: 24) {
                        withAnimation(.snappy(duration: 0.2)) { browser.closeClaudeTabs(of: session) }
                    }
                } else if done {
                    Button("Keep tabs") { browser.keepTabs(of: session) }
                        .buttonStyle(GroupButton())
                        .help("Make them your own tabs")
                        .padding(.leading, 4)
                    Button("Close") { withAnimation(.snappy(duration: 0.2)) { browser.closeClaudeTabs(of: session) } }
                        .buttonStyle(GroupButton())
                        .help("Close the tabs of “\(session.title)”")
                }
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, 4)
        .frame(height: Self.height)
        .background(Capsule().fill(done ? Color.look(Look.hover) : Color.claude.opacity(0.16)))
        .onHover { hovering = $0 }
        .contextMenu { ClaudeTabsMenu(session: session) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Claude’s tabs, \(session.title)")
    }
}

private struct GroupButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.text))
            .padding(.horizontal, 9).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .padding(.vertical, 2)
            .contentShape(.rect)
            .fixedSize()
    }
}

/// One of Claude's tabs: its icon; its title when you point at it.
private struct ClaudeTabTile: View {
    let tab: BrowserTab
    let title: String
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    var body: some View {
        let selected = browser.focusedClaudeTabID == tab.id
        Button { browser.focusClaudeTab(tab) } label: {
            Favicon(url: tab.address, title: tab.displayTitle)
                .opacity(tab.isLoading ? 0.35 : 1)
                .overlay { if tab.isLoading { ProgressView().controlSize(.mini) } }
                .frame(width: 30, height: 28)
                .background(Capsule().fill(Color.primary.opacity(selected ? 0.16 : hovering ? 0.08 : 0)).padding(.vertical, 1))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(tab.displayTitle)\n\(title)")
        .accessibilityLabel("Claude’s tab: \(tab.displayTitle)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .contextMenu {
            Button("Open in New Window") { browser.openInNewWindow(claudeTab: tab) }
            Button("Take Over") { browser.takeOver(tab) }
            Button("Close Tab") { browser.close(tab) }
            if let session = browser.session(owning: tab) {
                Divider()
                ClaudeTabsMenu(session: session)
            }
        }
    }
}

/// More tabs than fit nicely: their icons stacked, with how many. Pointing at it lists them all, by title;
/// one click goes to one.
struct ClaudeTabStack: View {
    /// Up to this many show one by one.
    static let most = 4
    let tabs: [BrowserTab]
    let session: Session
    @Environment(Browser.self) private var browser
    @State private var overChip = false
    @State private var overList = false
    @State private var open = false
    @State private var pending: Task<Void, Never>?

    var body: some View {
        let selected = tabs.first { $0.id == browser.focusedClaudeTabID }
        let front = Array(([selected].compactMap { $0 } + tabs.filter { $0.id != selected?.id }).prefix(3))
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    ForEach(Array(front.enumerated()).reversed(), id: \.element.id) { i, tab in
                        Favicon(url: tab.address, title: tab.displayTitle)
                            .padding(1.5)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.look(Look.chrome)))
                            .offset(x: CGFloat(i) * 11)
                    }
                }
                .frame(width: 19 + CGFloat(front.count - 1) * 11, alignment: .leading)
                Text("\(tabs.count)").font(Look.labelStrong.monospacedDigit()).foregroundStyle(.look(Look.text))
            }
            .padding(.horizontal, 7)
            .frame(height: 28)
            .background(Capsule().fill(Color.primary.opacity(selected != nil || open ? 0.16 : overChip ? 0.08 : 0)).padding(.vertical, 1))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { overChip = $0; follow() }
        .accessibilityLabel("\(tabs.count) Claude tabs, \(session.title)")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            ClaudeTabList(tabs: tabs, session: session) { open = false }
                .environment(browser)
                .onHover { overList = $0; follow() }
        }
    }

    /// Opens a moment after the pointer arrives, closes a moment after it leaves both the stack and the list.
    private func follow() {
        pending?.cancel()
        let inside = overChip || overList
        guard inside != open else { return }
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(inside ? 120 : 280))
            guard !Task.isCancelled, (overChip || overList) == inside else { return }
            open = inside
        }
    }
}

/// All of one chat's tabs, by title.
private struct ClaudeTabList: View {
    let tabs: [BrowserTab]
    let session: Session
    let done: () -> Void
    @Environment(Browser.self) private var browser

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(session.title) · \(tabs.count) tabs")
                .font(Look.labelStrong).foregroundStyle(.look(Look.muted)).lineLimit(1)
                .padding(.horizontal, 8).padding(.bottom, 4)
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(tabs) { tab in ClaudeTabListRow(tab: tab, done: done) }
                }
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(width: 320)
    }
}

private struct ClaudeTabListRow: View {
    let tab: BrowserTab
    let done: () -> Void
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    var body: some View {
        let selected = browser.focusedClaudeTabID == tab.id
        Button { browser.focusClaudeTab(tab); done() } label: {
            HStack(spacing: 8) {
                Favicon(url: tab.address, title: tab.displayTitle)
                    .opacity(tab.isLoading ? 0.35 : 1)
                    .overlay { if tab.isLoading { ProgressView().controlSize(.mini) } }
                VStack(alignment: .leading, spacing: 0) {
                    Text(tab.displayTitle).font(selected ? Look.bodyOn : Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                    if let host = tab.address?.host() {
                        Text(host.replacingOccurrences(of: "www.", with: "")).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if hovering {
                    LookIcon("xmark", "Close Tab", size: 9, box: 20) { browser.close(tab) }
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(selected ? 0.12 : hovering ? 0.06 : 0)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .contextMenu {
            Button("Open in New Window") { browser.openInNewWindow(claudeTab: tab) }
            Button("Take Over") { browser.takeOver(tab) }
            Button("Close Tab") { browser.close(tab) }
        }
    }
}

/// For all the tabs of one chat.
private struct ClaudeTabsMenu: View {
    let session: Session
    @Environment(Browser.self) private var browser

    var body: some View {
        if session.chat != nil { Button("Go to “\(session.title)”") { session.showChat() } }
        Button(session.folded ? "Show Tabs" : "Fold Tabs") { session.folded.toggle() }
        if !session.isDone { Button(session.paused ? "Resume Claude" : "Pause Claude") { session.paused.toggle() } }
        Divider()
        Button("Keep Tabs") { browser.keepTabs(of: session) }
        Button(session.isDone ? "Close Tabs" : "Close Tabs, Even While Claude Works") { browser.closeClaudeTabs(of: session) }
    }
}

/// Claude's tabs in other profiles: how many, and where. A click goes there.
private struct ClaudeElsewhere: View {
    let places: [(profile: Profile, count: Int)]
    @Environment(Browser.self) private var browser

    var body: some View {
        if places.count == 1, let place = places.first {
            Button { browser.showProfile(place.profile) } label: { label("\(place.count) Claude tab\(place.count == 1 ? "" : "s") in \(place.profile.name)") }
                .buttonStyle(.plain)
                .help("Go to \(place.profile.name)")
        } else {
            Menu {
                ForEach(places, id: \.profile.id) { place in
                    Button("\(place.profile.name): \(place.count) tab\(place.count == 1 ? "" : "s")") { browser.showProfile(place.profile) }
                }
            } label: { label("\(places.reduce(0) { $0 + $1.count }) Claude tabs in \(places.count) other profiles") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .help("Claude’s tabs in your other profiles")
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
            .padding(.horizontal, 6).frame(height: 30).contentShape(.rect)
    }
}

// MARK: - In the toolbar

/// While you watch one of Claude's tabs: that it's Claude's, and taking it over.
struct ClaudeHerePill: View {
    let tab: BrowserTab
    /// Without the words, where there's no room.
    var short = false
    @Environment(Browser.self) private var browser

    var body: some View {
        let session = browser.session(owning: tab)
        let done = session?.isDone ?? true
        HStack(spacing: 8) {
            LookDot(done ? Look.done : Look.claude)
            if !short { Text(done ? "Claude is done here" : "Claude is here").font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1).fixedSize() }
            Button("Take over") { browser.takeOver(tab) }
                .buttonStyle(PillButton())
                .help("Make it your own tab; Claude can’t use it any more")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(height: Look.toolbarHeight)
        .background(Capsule().fill(done ? Color.look(Look.pill) : Color.claude.opacity(0.16)))
        .help(session.map { "“\($0.title)” opened this tab" } ?? "One of Claude’s tabs")
    }
}

/// On a page a chat opened for you (to sign in, say): which chat, and the way back to what you were doing.
struct OpenedByPill: View {
    let tab: BrowserTab
    let opener: PageOpener
    var short = false
    @Environment(Browser.self) private var browser

    var body: some View {
        HStack(spacing: 8) {
            LookDot(Look.needsYou)
            Button { opener.showChat() } label: {
                HStack(spacing: 5) {
                    if !short { Text("Opened by").foregroundStyle(.look(Look.muted)) }
                    Text(opener.title).fontWeight(.medium).foregroundStyle(.look(Look.text))
                }
                .font(Look.body).lineLimit(1).frame(maxWidth: short ? 120 : 260).fixedSize()
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Go to “\(opener.title)”" + (opener.project.map { " in \($0)" } ?? ""))
            if opener.goBack != nil {
                Button("Go back") { browser.leave(openedPage: tab) }
                    .buttonStyle(PillButton())
                    .help("Back to what you were doing; this page stays open in its tab")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, opener.goBack == nil ? 12 : 4)
        .frame(height: Look.toolbarHeight)
        .background(Capsule().fill(Color.look(Look.needsYou).opacity(0.14)))
    }
}

struct PillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(.look(Look.raised)).padding(.vertical, 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect)
    }
}
