import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// ⌘K: one search for everything: sessions, open web tabs, what Claude made, your routines, places you've been,
/// your commands, what the window can do, Settings. Or hand what you typed to Claude, or to the web.
struct SearchPalette: View {
    let windowID: UUID
    @Bindable var model: AppModel
    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { geo in palette(in: geo.size.height).frame(width: geo.size.width, height: geo.size.height, alignment: .top) }
            .ignoresSafeArea()
            .onAppear { focused = true; model.lookForPastChats(); if let words = model.searchStart { query = words; model.searchStart = nil } }
            .onChange(of: query) { selection = 0 }
            .transition(.opacity)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
    }

    private func palette(in height: CGFloat) -> some View {
        let sections = results
        let flat = sections.flatMap(\.items)
        let top = min(96, height * 0.11)
        return ZStack(alignment: .top) {
            Color.look(Look.dim).contentShape(.rect).onTapGesture { close() }.accessibilityHidden(true)
                .background(EscapeKey { close() })
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(.look(Look.text))
                    TextField("", text: $query)
                        .textFieldStyle(.plain).focused($focused)
                        .lookPrompt("Find a session, a tab, a site or a command", query)
                        .font(Look.reading)
                        .onSubmit { run(flat, at: selection) }
                        .onKeyPress(.downArrow) { move(1, flat.count) }
                        .onKeyPress(.upArrow) { move(-1, flat.count) }
                        .onKeyPress(.return, phases: .down) { press in
                            guard !typed.isEmpty, press.modifiers.contains(.shift) || press.modifiers.contains(.command) else { return .ignored }
                            if press.modifiers.contains(.shift) { askClaude() } else { searchWeb() }
                            return .handled
                        }
                        .accessibilityLabel("Search sessions, tabs, sites and commands")
                    Button("esc") { close() }.buttonStyle(.look(.plain, height: 28)).accessibilityLabel("Close search")
                }
                .padding(.leading, 18)
                .padding(.trailing, 12)
                .frame(height: 56)
                Rectangle().fill(.look(Look.hairline)).frame(height: 1)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(sections) { section in
                                Text(section.title).font(Look.labelStrong).foregroundStyle(.look(Look.faint))
                                    .padding(.leading, 12).padding(.top, section.id == sections.first?.id ? 8 : 14).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                                ForEach(section.items) { item in
                                    let index = flat.firstIndex { $0.id == item.id } ?? 0
                                    PaletteRow(item: item, selected: index == selection) { run(flat, at: index) }
                                        .id(item.id)
                                        .onHover { if $0 { selection = index } }
                                }
                            }
                            if flat.isEmpty { Text("Nothing found").font(Look.body).foregroundStyle(.look(Look.muted)).padding(12) }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: min(520, max(height - top - 24 - 57, 80)))
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: selection) { _, i in if flat.indices.contains(i) { proxy.scrollTo(flat[i].id) } }
                }
            }
            .frame(maxWidth: 640)
            .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.hairline)))
            .clipShape(.rect(cornerRadius: Look.large, style: .continuous))
            .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 30, y: 14))
            .padding(.horizontal, 24)
            .padding(.top, top)
            .padding(.bottom, 24)
        }
    }

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func close() { withAnimation(.snappy(duration: 0.12)) { model.searching = nil } }

    private func move(_ step: Int, _ count: Int) -> KeyPress.Result {
        guard count > 0 else { return .handled }
        selection = (selection + step + count) % count
        return .handled
    }

    private func run(_ items: [PaletteItem], at index: Int) {
        guard items.indices.contains(index) else { return }
        close()
        items[index].action()
    }

    private func askClaude() { let text = typed; close(); model.newSession(with: model.askedAI, in: windowID, message: text) }
    private func searchWeb() { let text = typed; close(); model.atlast(windowID).search(text) }

    // MARK: What's found

    private var results: [PaletteSection] {
        let text = typed, atlast = model.atlast(windowID)
        func matches(_ words: String...) -> Bool {
            text.isEmpty || text.split(separator: " ").allSatisfy { part in words.contains { $0.localizedCaseInsensitiveContains(part) } }
        }
        // Every window's sessions, this one's first.
        let windows = model.layout.windows.filter { $0.id == windowID } + model.layout.windows.filter { $0.id != windowID }
        // Of a routine's runs, the latest, as in the sidebar: they all have its name.
        let all = windows.flatMap(\.tabs).filter { tab in model.listedRuns(with: tab).map { $0.latest.id == tab.id } ?? true }
        // What needs you first.
        let asking = all.filter { model.status(ofTab: $0) == .needsYou }, rest = all.filter { model.status(ofTab: $0) != .needsYou }
        let sessions = (asking + rest).filter { matches($0.displayTitle, model.project(ofTab: $0)?.name ?? "") }.prefix(text.isEmpty ? 5 : 8).map { tab in
            PaletteItem(id: "s-\(tab.id)", icon: .status(model.status(ofTab: tab)), title: tab.displayTitle, detail: model.project(ofTab: tab)?.name) {
                if let home = model.windowID(containingTab: tab.id), home != windowID { model.windows?.focusWindow(for: home) }
                model.open(tab.id)
            }
        }
        let past = model.pastChats.filter { matches($0.title, $0.ai.name, $0.ai == .openai ? "ChatGPT" : "", model.projectName(ofFolder: $0.folder)) }.prefix(text.isEmpty ? 4 : 8).map { chat in
            PaletteItem(id: "e-\(chat.id)", icon: .ai(chat.ai), title: chat.title,
                        detail: "\(model.projectName(ofFolder: chat.folder)), \(chat.last.formatted(.relative(presentation: .named)))") { model.openPast(chat, in: windowID) }
        }
        // Written and not sent: in a chat you closed, or one still open.
        let closed = model.draftStore.closed.filter { matches($0.draft.words, $0.chat) }.prefix(text.isEmpty ? 3 : 6).map { kept in
            PaletteItem(id: "d-\(kept.id)", icon: .symbol("pencil.line"), title: Self.line(kept.draft.words), detail: "\(kept.chat), closed") { model.open(kept, in: windowID) }
        }
        let written = model.openDrafts.filter { matches($0.words, $0.tab.displayTitle) }.prefix(text.isEmpty ? 3 : 6).map { draft in
            PaletteItem(id: "o-\(draft.pane)", icon: .symbol("pencil.line"), title: Self.line(draft.words), detail: draft.tab.displayTitle) {
                if let home = model.windowID(containingTab: draft.tab.id), home != windowID { model.windows?.focusWindow(for: home) }
                model.open(draft.tab.id)
            }
        }
        let pages = atlast.openPages.filter { matches($0.title, $0.address, $0.chat ?? "") }.prefix(text.isEmpty ? 4 : 6).map { page in
            PaletteItem(id: "t-\(page.id)", icon: .page(page), title: page.title, detail: page.chat.map { "Claude’s, for \($0)" } ?? page.host) { atlast.show(page: page) }
        }
        let places = text.isEmpty ? [] : atlast.places(matching: text).map { page in
            PaletteItem(id: "p-\(page.address)", icon: .page(page), title: page.title, detail: page.host) { if let url = URL(string: page.address) { atlast.open(url) } }
        }
        let commands = text.isEmpty ? [] : model.commands.items.filter { matches($0.title, $0.text) }.map { command in
            PaletteItem(id: "c-\(command.id)", icon: .symbol("bolt"), title: command.title, detail: command.name == nil ? "Your command" : command.text) { model.leavePlace(in: windowID); model.run(command, inWindow: windowID) }
        }
        let made = text.isEmpty ? [] : ClaudeLibrary.shared.things.filter { matches($0.title) }.prefix(5).map { thing in
            PaletteItem(id: "m-\(thing.id)", icon: .symbol(Made.symbol(thing.kind)), title: thing.title,
                        detail: model.chatTitle(session: thing.session).map { "Made in \($0)" } ?? "In your library") { model.view(thing, in: windowID) }
        }
        let videos = text.isEmpty ? [] : VideoShelf.shared.videos.filter { $0.finished && matches($0.name) }.prefix(5).map { video in
            PaletteItem(id: "v-\(video.path)", icon: .symbol("film"), title: video.name,
                        detail: model.chatTitle(of: video).map { "Made in \($0)" } ?? "In your videos") { model.watch(video, in: windowID) }
        }
        let routines = text.isEmpty ? [] : RoutineBook.shared.routines.filter { matches($0.name, $0.prompt) }.prefix(4).map { routine in
            PaletteItem(id: "r-\(routine.id)", icon: .symbol("clock"), title: routine.name, detail: routine.schedule()) { model.go(to: .scheduled, in: windowID) }
        }
        let actions = text.isEmpty ? self.usual : Array(self.actions.filter { matches($0.title, $0.detail ?? "") }.prefix(6))
        var out = [PaletteSection(title: "Sessions", items: Array(sessions)), PaletteSection(title: "Not sent yet", items: Array(written) + Array(closed)),
                   PaletteSection(title: "Earlier sessions", items: Array(past)), PaletteSection(title: "Web tabs", items: Array(pages)),
                   PaletteSection(title: "Library", items: Array(made)), PaletteSection(title: "Videos", items: Array(videos)), PaletteSection(title: "Scheduled", items: Array(routines)),
                   PaletteSection(title: "Sites", items: places), PaletteSection(title: "Your commands", items: commands),
                   PaletteSection(title: "Do something", items: actions)].filter { !$0.items.isEmpty }
        if AtlastWindow.isAddress(text) {
            out.insert(PaletteSection(title: "Go to", items: [PaletteItem(id: "go", icon: .symbol("globe"), title: text, detail: nil, action: searchWeb)]), at: 0)
        }
        if !text.isEmpty {
            out.append(PaletteSection(title: "Or", items: [
                PaletteItem(id: "ask", icon: .claude, title: "Ask \(model.askedAI.name) “\(text)”", detail: newSessionPlace, keys: "⇧↩", action: askClaude),
            ] + (AtlastWindow.isAddress(text) ? [] : [
                PaletteItem(id: "web", icon: .symbol("globe"), title: "Search the web for “\(text)”", detail: nil, keys: "⌘↩", action: searchWeb),
            ])))
        }
        return out
    }

    private static func line(_ words: String) -> String { String(words.split(whereSeparator: \.isWhitespace).prefix(30).joined(separator: " ").prefix(90)) }

    private var newSessionPlace: String {
        let project = model.window(windowID)?.activeTab.flatMap(model.project(ofTab:))
        return "New session" + (project.map { " in \($0.name)" } ?? "")
    }

    private func act(_ title: String, _ symbol: String, keys: String? = nil, detail: String? = nil, _ action: @escaping () -> Void) -> PaletteItem {
        PaletteItem(id: "a-\(detail ?? "")-\(title)", icon: .symbol(symbol), title: title, detail: detail, keys: keys, action: action)
    }

    /// Before you type: two things with no button of their own in the window.
    private var usual: [PaletteItem] {
        let light = Appearance.shared.showsLight
        return [
            PaletteItem(id: "a-private", icon: .secret, title: "Open a private window", detail: nil, keys: "⌥⌘N") { model.openPrivate(in: windowID) },
            act(light ? "Use dark mode" : "Use light mode", light ? "moon" : "sun.max") { model.setLightMode(!light) },
        ]
    }

    /// What the window can do, and the pages of Settings.
    private var actions: [PaletteItem] {
        let atlast = model.atlast(windowID)
        return usual + [
            act("New session", "plus", keys: "⇧⌘N") { model.newSession(in: windowID) },
            act("New terminal", "terminal", keys: "⌥⌘T") { model.newTab(in: windowID) },
            act("New web tab", "globe", keys: "⌘T") { model.showPage(in: windowID); atlast.newTab() },
            act("New project", "folder.badge.plus") { model.newProject(in: windowID) },
            act("New routine", "clock.badge.plus", detail: "Scheduled") { RoutineBook.shared.startNew(in: windowID) },
        ] + WindowStage.Place.allCases.map { place in
            act(place.title, place.symbol, detail: place.help) { model.go(to: place, in: windowID) }
        } + [
            act("Chat", "bubble.left", detail: "View") { model.pick(.chat, in: windowID) },
            act("Side by side", "rectangle.split.2x1", detail: "View") { model.pick(.both, in: windowID) },
            act("Stacked", "rectangle.on.rectangle", detail: "View") { model.pick(.stack, in: windowID) },
            act("Web", "globe", detail: "View") { model.pick(.web, in: windowID) },
            act("History", "clock", keys: "⌘Y") { atlast.showLibrary(.history) },
            act("Bookmarks", "star", keys: "⌥⌘B") { atlast.showLibrary(.bookmarks) },
            act("Downloads", "arrow.down.to.line") { atlast.showLibrary(.downloads) },
            act("Your project’s files and changes", "sidebar.right", keys: "⌃⌘S", detail: "Right panel") { model.setSidebar(windowID, open: true) },
        ] + SettingsView.allPages.map { page in
            act(page.title, page.symbol, detail: "Settings") { SettingsPanel.shared.show(tab: page.id, model: model) }
        }
    }
}

struct PaletteSection: Identifiable {
    let title: String
    let items: [PaletteItem]
    var id: String { title }
}

struct PaletteItem: Identifiable {
    enum Icon { case status(AppModel.PaneStatus), page(OpenPage), symbol(String), ai(AIProvider), claude, secret }
    let id: String
    let icon: Icon
    let title: String
    let detail: String?
    var keys: String?
    let action: () -> Void
}

private struct PaletteRow: View {
    let item: PaletteItem
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Group {
                    switch item.icon {
                    case .status(let status): StatusDot(status: status)
                    case .secret: VoiceRing(mode: .secret).frame(width: 14, height: 14)
                    case .page(let page): PageIcon(page)
                    case .symbol(let name): Image(systemName: name).font(.system(size: 13, weight: .medium)).foregroundStyle(.look(Look.text))
                    case .ai(let ai): AIBadge(ai: ai, size: 16)
                    case .claude: VoiceRing(mode: .quiet).frame(width: 14, height: 14)
                    }
                }
                .frame(width: 16)
                Text(item.title).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1).layoutPriority(1)
                if let detail = item.detail { Text(detail).font(Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1) }
                Spacer(minLength: 8)
                if selected, item.keys == nil { LookKey("↩") } else if let keys = item.keys { LookKey(keys) }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(selected ? 1 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
