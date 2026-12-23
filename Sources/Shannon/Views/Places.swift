import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

extension WindowStage.Place {
    var title: String {
        switch self {
        case .library: "Library"
        case .design: "Design"
        case .scheduled: "Scheduled"
        case .plugins: "Plugins"
        }
    }

    var symbol: String {
        switch self {
        case .library: "books.vertical"
        case .design: "pencil"
        case .scheduled: "clock"
        case .plugins: "powerplug"
        }
    }

    /// What it's for, in the sidebar's tooltip.
    var help: String {
        switch self {
        case .library: "Pages, designs and docs Claude made"
        case .design: "Ask Claude to design something"
        case .scheduled: "What Claude does on a schedule"
        case .plugins: "Skills and tools for Claude"
        }
    }
}

/// Marks a place's own views: the keyboard may stay in them (AppModel.isInPlace).
enum PlaceKeys {
    static let identifier = "shannon.place"
}

/// A place from the sidebar over the window's chat and page, which stay as they were underneath.
struct PlaceView: View {
    let windowID: UUID
    let place: WindowStage.Place
    let model: AppModel

    var body: some View {
        Group {
            if let viewed = model.viewing[windowID], place == .library || place == .design {
                MadeViewer(viewed: viewed, place: place, windowID: windowID, model: model)
            } else {
                pages
            }
        }
        .animation(.snappy(duration: 0.18), value: model.viewing[windowID] == nil)
        .background(PlaceMarker())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Without the sidebar there's no session to click: a way back.
        .overlay(alignment: .topTrailing) {
            if !model.tabsOnLeft, model.viewing[windowID] == nil {
                LookIcon("xmark", "Back to your session", keys: "⌘W") { withAnimation(.snappy(duration: 0.18)) { model.leavePlace(in: windowID) } }
                    .padding(12)
            }
        }
        .background(.look(Look.card))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(place.title)
    }

    @ViewBuilder private var pages: some View {
        Group {
            switch place {
            case .library: LibraryPage(windowID: windowID, model: model)
            case .design: DesignPage(windowID: windowID, model: model)
            case .scheduled: ScheduledPage(windowID: windowID, model: model)
            case .plugins: PluginsPage(windowID: windowID, model: model)
            }
        }
    }
}

/// Names the place's AppKit view, so its fields count as the place's.
private struct PlaceMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.identifier = NSUserInterfaceItemIdentifier(PlaceKeys.identifier)
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - The parts every place has

/// The page's title, what it's for, and its main button; then its content, in a readable column.
struct PlacePage<Content: View, Actions: View>: View {
    let title: String
    let subtitle: String
    /// The AI this place is about, when you use several: Design, Plugins and the Library are Claude's.
    var ai: AIProvider? = nil
    @ViewBuilder let actions: Actions
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(title).font(Look.page).foregroundStyle(.look(Look.text)).accessibilityAddTraits(.isHeader)
                            if let ai, AIAccounts.shared.added.count > 1 {
                                HStack(spacing: 5) {
                                    AIBadge(ai: ai, size: 14)
                                    Text(ai.name).font(Look.label).foregroundStyle(.look(Look.muted))
                                }
                                .help("\(title) works with \(ai.name)")
                            }
                        }
                        Text(subtitle).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    actions
                }
                content
            }
            .padding(.horizontal, 32)
            .padding(.top, 28)
            .padding(.bottom, 40)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
    }
}

/// A heading over a list in a place.
struct PlaceHeading: View {
    let title: String
    var detail: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1) }
            Spacer(minLength: 0)
        }
        .padding(.top, 6)
    }
}

/// What a place says when it has nothing to list yet: what will be here, and how it gets here.
struct PlaceEmpty<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 26, weight: .regular)).foregroundStyle(.look(Look.faint))
                .padding(.bottom, 4).accessibilityHidden(true)
            Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
            Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.center)
                .frame(maxWidth: 420).fixedSize(horizontal: false, vertical: true)
            actions.padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .accessibilityElement(children: .combine)
    }
}

extension PlaceEmpty where Actions == EmptyView {
    init(symbol: String, title: String, detail: String) {
        self.init(symbol: symbol, title: title, detail: detail) { EmptyView() }
    }
}

/// One line in a place's list: an icon, a title and a line under it, and what to do with it on the right.
struct PlaceRow<Trailing: View>: View {
    let symbol: String
    var tint: NSColor = Look.muted
    let title: String
    let detail: String
    var dimmed = false
    let action: () -> Void
    @ViewBuilder var trailing: (_ hovering: Bool) -> Trailing
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.look(tint))
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.tail)
                    Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(2).truncationMode(.tail)
                }
                .opacity(dimmed ? 0.6 : 1)
                Spacer(minLength: 8)
            }
            // For VoiceOver, the row itself is one button; what's on its right stays apart.
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
            trailing(hovering)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hovering ? 1 : 0))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .handCursor()
        .accessibilityElement(children: .contain)
    }
}

/// A search field that may keep the keyboard over the chat. It takes it when the place opens.
struct PlaceSearch: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        LookField(prompt, text: $text, symbol: "magnifyingglass", focus: $focused)
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
            .onExitCommand { text = "" }
    }
}

// MARK: - Library

/// Everything Claude made in your chats on this Mac: pages, designs, docs. A click opens it in Shannon's
/// browser; "Open chat" goes back to the chat that made it.
struct LibraryPage: View {
    let windowID: UUID
    let model: AppModel
    @State private var query = ""
    @State private var kind: MadeThing.Kind?
    private var library: ClaudeLibrary { .shared }

    var body: some View {
        let all = library.things
        let kinds = MadeThing.Kind.allCases.filter { k in all.contains { $0.kind == k } }
        let shown = MadeList.filter(all, kind: kind, query: query, model: model)
        PlacePage(title: "Library", subtitle: "Pages, designs and docs Claude made in your chats on this Mac.", ai: .claude) {
            EmptyView()
        } content: {
            if all.isEmpty {
                if library.firstLook { MadeList.lookingThrough }
                else {
                    PlaceEmpty(symbol: "books.vertical", title: "Nothing here yet",
                               detail: "When Claude makes a page, a design or a doc in one of your chats, it shows up here, with the chat it came from.")
                }
            } else {
                HStack(spacing: 10) {
                    PlaceSearch(prompt: "Search your library", text: $query)
                    if kinds.count > 1 {
                        LookSwitch([.init(Optional<MadeThing.Kind>.none, "All")] + kinds.map { .init(Optional($0), MadeList.plural($0)) },
                                   on: kind) { kind = $0 }
                            .fixedSize()
                    }
                }
                MadeList(things: shown, windowID: windowID, model: model, emptyText: query.isEmpty ? "Nothing of this kind yet." : "Nothing matches “\(query)”.")
            }
        }
    }
}

/// The rows of things Claude made, as Library and Design list them.
struct MadeList: View {
    let things: [MadeThing]
    let windowID: UUID
    let model: AppModel
    let emptyText: String

    var body: some View {
        if things.isEmpty {
            Text(emptyText).font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 24).frame(maxWidth: .infinity)
        } else {
            LazyVStack(spacing: 2) {
                ForEach(things) { thing in
                    PlaceRow(symbol: Self.symbol(thing.kind), tint: thing.kind == .design ? Look.claude : Look.muted, title: thing.title,
                             detail: Self.detail(thing, model: model), action: { open(thing) }) { hovering in
                        Button("Open chat") { model.openChat(session: thing.session, folder: thing.folder, in: windowID) }
                            .buttonStyle(.look(.plain, height: 28))
                            .opacity(hovering ? 1 : 0)
                            .help("Go to the chat that made it")
                            .accessibilityLabel("Open the chat that made \(thing.title)")
                    }
                    .contextMenu {
                        Button("Open") { open(thing) }
                        Button("Open Chat") { model.openChat(session: thing.session, folder: thing.folder, in: windowID) }
                        Divider()
                        Button("Copy Link") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(thing.url.absoluteString, forType: .string)
                        }
                        Divider()
                        Button("Remove from Library") { withAnimation(.snappy(duration: 0.15)) { ClaudeLibrary.shared.remove(thing) } }
                    }
                    .help(thing.url.absoluteString)
                }
            }
        }
    }

    private func open(_ thing: MadeThing) { withAnimation(.snappy(duration: 0.18)) { model.view(thing, in: windowID) } }

    static func symbol(_ kind: MadeThing.Kind) -> String {
        switch kind {
        case .design: "paintpalette"
        case .page: "doc.richtext"
        case .doc: "doc.text"
        }
    }

    static func plural(_ kind: MadeThing.Kind) -> String {
        switch kind {
        case .design: "Designs"
        case .page: "Pages"
        case .doc: "Docs"
        }
    }

    /// "Price import · Shop · 2 hours ago": the chat that made it, its project, when it last changed.
    static func detail(_ thing: MadeThing, model: AppModel) -> String {
        var parts: [String] = []
        if let chat = model.chatTitle(session: thing.session) { parts.append(chat) }
        if let folder = thing.folder { parts.append(Project.holding(folder: folder, in: model.projects)?.name ?? URL(fileURLWithPath: folder).lastPathComponent) }
        parts.append(thing.changed.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }

    static func filter(_ things: [MadeThing], kind: MadeThing.Kind?, query: String, model: AppModel) -> [MadeThing] {
        let words = query.trimmingCharacters(in: .whitespaces)
        return things.filter { thing in
            (kind == nil || thing.kind == kind)
                && (words.isEmpty || thing.title.localizedCaseInsensitiveContains(words)
                    || (model.chatTitle(session: thing.session)?.localizedCaseInsensitiveContains(words) ?? false))
        }
    }

    static var lookingThrough: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Looking through your chats…").font(Look.body).foregroundStyle(.look(Look.muted))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

/// A design or page Claude made, open inside the Library: its name and the chat it came from above it,
/// a way back to the list, to the chat, or into the browser's tabs.
private struct MadeViewer: View {
    let viewed: AppModel.Viewed
    let place: WindowStage.Place
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let thing = viewed.thing
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                LookIcon("chevron.left", "Back to \(place.title)", keys: "⌘W") { withAnimation(.snappy(duration: 0.18)) { model.closeViewer(in: windowID) } }
                VStack(alignment: .leading, spacing: 1) {
                    Text(thing.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Text(MadeList.detail(thing, model: model)).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
                }
                Spacer(minLength: 8)
                Button("Beside its chat") { withAnimation(.snappy(duration: 0.2)) { model.openBeside(in: windowID) } }
                    .buttonStyle(.look(.main, height: 28))
                    .help("The chat that made it on the left, this on the right, kept together: it reloads when Claude changes it")
                LookIcon("arrow.clockwise", "Reload") { viewed.page.reload() }
                LookIcon("arrow.up.right.square", "Open in the browser") { model.moveViewerToTabs(in: windowID) }
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .frame(height: 52)
            // Its empty part still moves the window, as a title bar does.
            .background(TitleBarArea())
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            viewed.page.view
        }
        .id(thing.id)
    }
}

// MARK: - Design

/// Ask for a design in a new session; the designs Claude made are listed under it.
struct DesignPage: View {
    let windowID: UUID
    let model: AppModel
    @State private var idea = ""
    @FocusState private var focused: Bool
    private var library: ClaudeLibrary { .shared }

    var body: some View {
        let designs = library.things.filter { $0.kind == .design }
        PlacePage(title: "Design", subtitle: "Describe what you want. Claude designs it in a new session, and keeps it here.", ai: .claude) {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                TextField("A landing page for a bakery, warm and simple…", text: $idea, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Look.reading)
                    .lineLimit(3...8)
                    .focused($focused)
                    .onSubmit(start)
                    .accessibilityLabel("What to design")
                HStack(spacing: 8) {
                    Text(whereItStarts).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Start designing", action: start)
                        .buttonStyle(.look(.main))
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("Start designing (⌘↩)")
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.field)))
            .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
            PlaceHeading(title: "Your designs", detail: designs.isEmpty ? nil : "\(designs.count)")
            if designs.isEmpty {
                if library.firstLook { MadeList.lookingThrough }
                else { Text("The designs Claude makes show up here.").font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 8) }
            } else {
                MadeList(things: designs, windowID: windowID, model: model, emptyText: "")
            }
        }
    }

    /// "Starts a new session in Shop": the project of the session you're on.
    private var whereItStarts: String {
        let project = model.window(windowID)?.activeTab.flatMap(model.project(ofTab:))
        return "Starts a new session" + (project.map { " in \($0.name)" } ?? "")
    }

    private func start() {
        let words = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        idea = ""
        // A design to look at, not changes to the project the session starts in.
        model.newSession(in: windowID, message: "Design this as a visual design I can look at, without changing this project’s files: " + words, anyAI: false)
    }
}

// MARK: - Scheduled

/// Your routines, which run here, and the tasks your chats scheduled on Claude's servers.
struct ScheduledPage: View {
    let windowID: UUID
    let model: AppModel
    private var book: RoutineBook { .shared }
    private var library: ClaudeLibrary { .shared }

    static let cloudPage = URL(string: "https://claude.ai/code/routines")!

    var body: some View {
        let routines = book.routines
        let cloud = library.cloudTasks
        PlacePage(title: "Scheduled",
                  subtitle: "Routines run on this Mac while Shannon is open. One missed while it was closed runs when it opens.") {
            Button("New routine") { book.startNew(in: windowID) }.buttonStyle(.look(.main))
        } content: {
            if routines.isEmpty {
                PlaceEmpty(symbol: "clock", title: "No routines yet",
                           detail: "Tell Claude what to do and when, like “every weekday at 8, summarize yesterday’s orders”. You can also ask for one in any chat.") {
                    Button("New routine") { book.startNew(in: windowID) }.buttonStyle(.look)
                }
            } else {
                VStack(spacing: 2) {
                    ForEach(routines) { routine in RoutineRow(routine: routine, windowID: windowID, model: model) { book.edit(routine, in: windowID) } }
                }
            }
            if !cloud.isEmpty {
                PlaceHeading(title: "On Claude’s servers", detail: "Made with /schedule · as your chats last saw them")
                VStack(spacing: 2) {
                    ForEach(cloud) { task in
                        PlaceRow(symbol: "cloud", title: task.name,
                                 detail: (CronWords.describe(task.cron) ?? (task.cron.isEmpty ? "Runs once" : "A custom schedule")) + (task.enabled ? "" : " · Off"),
                                 dimmed: !task.enabled, action: { model.atlast(windowID).open(Self.cloudPage) }) { hovering in
                            Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.look(Look.muted))
                                .opacity(hovering ? 1 : 0).accessibilityHidden(true)
                        }
                        .help("Change it on claude.ai")
                    }
                }
            }
        }
    }
}

/// One routine: when it runs, where, and how its last run went.
private struct RoutineRow: View {
    let routine: Routine
    let windowID: UUID
    let model: AppModel
    let edit: () -> Void

    var body: some View {
        let project = routine.projectID.flatMap(model.project)
        PlaceRow(symbol: "clock", tint: routine.paused ? Look.faint : Look.done, title: routine.name,
                 detail: ([routine.schedule()] + [project?.name ?? (routine.projectID == nil ? "Home folder" : nil)].compactMap { $0 }
                          + [AIAccounts.shared.added.count > 1 ? (routine.ai ?? .claude).name : nil].compactMap { $0 }
                          + [routine.paused ? "Paused" : nil].compactMap { $0 }).joined(separator: " · "),
                 dimmed: routine.paused, action: edit) { _ in
            HStack(spacing: 6) {
                lastRun
                Menu {
                    Button("Run Now") { RoutineBook.shared.run(routine.id, in: windowID) }
                    Button(routine.paused ? "Resume" : "Pause") { RoutineBook.shared.setPaused(routine.id, !routine.paused) }
                    Button("Edit…", action: edit)
                    Divider()
                    Button("Delete…") { confirmDelete() }
                } label: {
                    LookIconLabel(symbol: "ellipsis", size: 13)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("More for \(routine.name)")
                .accessibilityLabel("More for \(routine.name)")
            }
        }
        .contextMenu {
            Button("Run Now") { RoutineBook.shared.run(routine.id, in: windowID) }
            Button(routine.paused ? "Resume" : "Pause") { RoutineBook.shared.setPaused(routine.id, !routine.paused) }
            Button("Edit…", action: edit)
        }
    }

    /// "Needs you", "Working", or when it last ran; its session opens on a click.
    @ViewBuilder private var lastRun: some View {
        if let problem = routine.problem {
            Text("Didn’t run").font(Look.label).foregroundStyle(.look(Look.danger)).help(problem)
        } else if let id = routine.lastTab, let tab = model.layout.windows.lazy.compactMap({ $0.tab(id) }).first {
            let status = model.status(ofTab: tab)
            let ran = "Ran " + (routine.lastRun ?? Date()).formatted(.relative(presentation: .named))
            let (word, color): (String, NSColor) = status == .needsYou ? ("Needs you", Look.needsYou)
                : status == .working ? ("Working", Look.claude) : status == .finished ? ("Done", Look.done)
                : status == .background ? ("Still running", Look.running) : (ran, Look.muted)
            Button { model.open(tab.id) } label: {
                HStack(spacing: 6) {
                    if color != Look.muted { LookDot(color, size: 7) }
                    Text(word).font(Look.label).foregroundStyle(.look(color))
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(Capsule().fill(.look(Look.raised)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Open its last run")
            .accessibilityLabel("Last run: \(word). Open it")
        } else if let last = routine.lastRun {
            Text("Ran " + last.formatted(.relative(presentation: .named))).font(Look.label).foregroundStyle(.look(Look.muted))
        } else {
            Text("Next " + routine.next(after: Date()).formatted(.relative(presentation: .named))).font(Look.label).foregroundStyle(.look(Look.muted))
        }
    }

    private func confirmDelete() {
        Task {
            let window = model.nsWindow(windowID)
            if await Dialogs.shared.confirm("Delete “\(routine.name)”?", "It won’t run again. Sessions it already started stay.",
                                            action: "Delete", danger: true, in: window) {
                RoutineBook.shared.remove(routine.id)
            }
        }
    }
}

/// A routine's name, what Claude does, where and when. Nothing changes until you save.
struct RoutineDialog: View {
    let isNew: Bool
    let model: AppModel
    /// As it was when the dialog opened.
    let original: Routine
    @State private var draft: Routine
    @FocusState private var naming: Bool

    init(routine: Routine, model: AppModel) {
        self.isNew = RoutineBook.shared.routine(routine.id) == nil
        self.model = model
        original = routine
        _draft = State(initialValue: routine)
    }

    /// What's being saved: made hourly here, it runs on the hour (an hourly one keeps its minute).
    private var edited: Routine {
        var r = draft
        r.name = r.name.trimmingCharacters(in: .whitespacesAndNewlines)
        r.prompt = r.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if r.repeats == .hourly, original.repeats != .hourly { r.minute = 0 }
        return r
    }

    private func close() { withAnimation(.snappy(duration: 0.15)) { RoutineBook.shared.editing = nil } }

    private var ready: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                .background(EscapeKey(close))
            DialogFrame(isNew ? "New routine" : draft.name, width: 520, close: close) {
                VStack(alignment: .leading, spacing: 14) {
                    field("Name") { LookField("Daily sales report", text: $draft.name, focus: $naming) }
                    if AIAccounts.shared.added.count > 1 {
                        row("AI") {
                            Picker("AI", selection: Binding(get: { draft.ai ?? .claude }, set: { draft.ai = $0 == .claude ? nil : $0 })) {
                                ForEach(AIAccounts.shared.added) { ai in Text(ai.name).tag(ai) }
                            }
                            .labelsHidden().fixedSize()
                            Spacer(minLength: 0)
                        }
                    }
                    field("What should \((draft.ai ?? .claude).name) do?") {
                        TextField("Check yesterday’s orders in Shopify and send me a short summary.", text: $draft.prompt, axis: .vertical)
                            .textFieldStyle(.plain).font(Look.reading).lineLimit(3...8)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.field)))
                            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
                            .accessibilityLabel("What Claude should do")
                    }
                    row("Project") {
                        Picker("Project", selection: $draft.projectID) {
                            Text("None (home folder)").tag(UUID?.none)
                            ForEach(model.projects) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .labelsHidden().fixedSize()
                        Spacer(minLength: 0)
                    }
                    row("Repeat") {
                        Picker("Repeat", selection: $draft.repeats) {
                            Text("Every hour").tag(Routine.Repeat.hourly)
                            Text("Every day").tag(Routine.Repeat.daily)
                            Text("Weekdays").tag(Routine.Repeat.weekdays)
                            Text("Every week").tag(Routine.Repeat.weekly)
                        }
                        .labelsHidden().fixedSize()
                        if draft.repeats == .weekly {
                            Picker("Day", selection: $draft.weekday) {
                                ForEach(Array(Calendar.current.weekdaySymbols.enumerated()), id: \.offset) { Text($0.element).tag($0.offset + 1) }
                            }
                            .labelsHidden().fixedSize()
                        }
                        if draft.repeats != .hourly {
                            Text("at").font(Look.body).foregroundStyle(.look(Look.muted))
                            DatePicker("Time", selection: time, displayedComponents: .hourAndMinute).labelsHidden().fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                    Text(nextRun).font(Look.label).foregroundStyle(.look(Look.muted))
                    Toggle(isOn: Binding(get: { draft.hidesRuns != true }, set: { draft.hidesRuns = $0 ? nil : true })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("List its runs in the sidebar").font(Look.body).foregroundStyle(.look(Look.text))
                            Text("Under Scheduled in its project, with a dot when one is done. Turn it off for a job that works for something else: you’ll hear from it only if it needs you.")
                                .font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            } leading: {
                if !isNew {
                    Button("Delete") { RoutineBook.shared.remove(draft.id); close() }.buttonStyle(.look(.quietDanger))
                }
            } buttons: {
                Button("Cancel", action: close).buttonStyle(.look).keyboardShortcut(.cancelAction)
                Button(isNew ? "Add routine" : "Save", action: save).buttonStyle(.look(.main)).keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }
        .ignoresSafeArea()
        .transition(.opacity)
        .background(PlaceMarker())
        .onAppear { if isNew { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { naming = true } } }
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: draft.hour, minute: draft.minute, second: 0, of: Date()) ?? Date()
        } set: { date in
            draft.hour = Calendar.current.component(.hour, from: date)
            draft.minute = Calendar.current.component(.minute, from: date)
        }
    }

    private var nextRun: String {
        let next = edited.next(after: Date())
        return "First run " + next.formatted(.relative(presentation: .named)) + ", " + next.formatted(date: .abbreviated, time: .shortened)
            + ". Shannon needs to be open."
    }

    /// Only what this dialog changes goes onto the routine as it is now: a run that happened while it was
    /// open stays recorded.
    private func save() {
        guard ready else { return }
        let e = edited
        guard !isNew, var r = RoutineBook.shared.routine(e.id) else {
            var new = e
            new.created = Date()
            RoutineBook.shared.add(new)
            return close()
        }
        // A changed time counts from now: the new one isn't "missed" already.
        if r.repeats != e.repeats || r.hour != e.hour || r.minute != e.minute || r.weekday != e.weekday { r.startsFrom = Date() }
        r.name = e.name; r.prompt = e.prompt; r.projectID = e.projectID; r.ai = e.ai; r.hidesRuns = e.hidesRuns
        r.repeats = e.repeats; r.hour = e.hour; r.minute = e.minute; r.weekday = e.weekday
        RoutineBook.shared.update(r)
        close()
    }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Look.body).foregroundStyle(.look(Look.muted))
            content()
        }
    }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(label).font(Look.body).foregroundStyle(.look(Look.muted)).frame(width: 64, alignment: .leading)
            content()
        }
        .frame(minHeight: 30)
    }
}

// MARK: - Plugins

/// What's installed, on or off; what the marketplaces offer, the most used first.
struct PluginsPage: View {
    let windowID: UUID
    let model: AppModel
    @State private var query = ""
    private var shelf: PluginShelf { .shared }

    var body: some View {
        let words = query.trimmingCharacters(in: .whitespaces)
        let installed = shelf.installed.filter { matches($0.name, $0.description, words) }
        let offered = Array(shelf.offered.filter { matches($0.name, $0.description, words) }.prefix(words.isEmpty ? 30 : 60))
        PlacePage(title: "Plugins", subtitle: "Add skills and tools to Claude. A change counts for the sessions you start after it.", ai: .claude) {
            EmptyView()
        } content: {
            PlaceSearch(prompt: "Search plugins", text: $query)
            if let problem = shelf.problem {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.look(Look.needsYou)).accessibilityHidden(true)
                    Text(problem).font(Look.body).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Try again") { shelf.load() }.buttonStyle(.look)
                }
            }
            if shelf.changedSince {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle").foregroundStyle(.look(Look.done)).accessibilityHidden(true)
                    Text("Start a new session to use your changes.").font(Look.body).foregroundStyle(.look(Look.text))
                    Spacer(minLength: 8)
                    Button("New session") { model.newSession(in: windowID) }.buttonStyle(.look)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.done).opacity(0.10)))
            }
            if shelf.loading && !shelf.loadedOnce {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Loading plugins…").font(Look.body).foregroundStyle(.look(Look.muted))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 48)
            } else if shelf.loadedOnce {
                PlaceHeading(title: "Installed", detail: shelf.installed.isEmpty ? nil : "\(shelf.installed.count)")
                if installed.isEmpty {
                    Text(words.isEmpty ? "None yet. Add one below." : "None installed match “\(words)”.")
                        .font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 6)
                } else {
                    VStack(spacing: 2) { ForEach(installed) { InstalledRow(plugin: $0, windowID: windowID, model: model) } }
                }
                PlaceHeading(title: words.isEmpty ? "Popular" : "Available")
                if offered.isEmpty {
                    Text(words.isEmpty ? "Nothing more to add." : "No plugin matches “\(words)”.")
                        .font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 6)
                } else {
                    VStack(spacing: 2) { ForEach(offered) { OfferedRow(plugin: $0, windowID: windowID, model: model) } }
                }
            }
        }
    }

    private func matches(_ name: String, _ description: String?, _ words: String) -> Bool {
        words.isEmpty || name.localizedCaseInsensitiveContains(words) || (description?.localizedCaseInsensitiveContains(words) ?? false)
    }
}

private struct InstalledRow: View {
    let plugin: PluginShelf.Installed
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let busy = PluginShelf.shared.busy.contains(plugin.id)
        // One a project turned on is that project's to change.
        let yours = plugin.scope == "user"
        PlaceRow(symbol: "puzzlepiece.extension", tint: plugin.enabled ? Look.done : Look.faint, title: PluginShelf.displayName(plugin.name),
                 detail: plugin.description ?? plugin.marketplace, dimmed: !plugin.enabled, action: toggle) { _ in
            if busy { ProgressView().controlSize(.small) }
            Toggle("", isOn: Binding(get: { plugin.enabled }, set: { PluginShelf.shared.setEnabled(plugin, $0) }))
                .toggleStyle(.switch).labelsHidden().controlSize(.small).disabled(busy || !yours)
                .accessibilityLabel(PluginShelf.displayName(plugin.name))
        }
        .help(yours ? plugin.id : "\(plugin.id)\nSet by a project: change it in that project with /plugin")
        .contextMenu {
            if yours {
                Button(plugin.enabled ? "Turn Off" : "Turn On", action: toggle)
                Divider()
                Button("Remove…") { confirmRemove() }
            }
        }
    }

    private func toggle() { if plugin.scope == "user" { PluginShelf.shared.setEnabled(plugin, !plugin.enabled) } }

    private func confirmRemove() {
        Task {
            if await Dialogs.shared.confirm("Remove \(PluginShelf.displayName(plugin.name))?", "Claude stops using it in new sessions. You can add it again from Plugins.",
                                            action: "Remove", danger: true, in: model.nsWindow(windowID)) {
                PluginShelf.shared.remove(plugin)
            }
        }
    }
}

private struct OfferedRow: View {
    let plugin: PluginShelf.Offered
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let busy = PluginShelf.shared.busy.contains(plugin.id)
        PlaceRow(symbol: "puzzlepiece.extension", title: PluginShelf.displayName(plugin.name),
                 detail: plugin.description.isEmpty ? plugin.marketplace : plugin.description, action: {}) { _ in
            if busy { ProgressView().controlSize(.small) }
            Button(busy ? "Adding…" : "Add") { add() }.buttonStyle(.look(.plain, height: 28)).disabled(busy)
                .accessibilityLabel("Add \(PluginShelf.displayName(plugin.name))")
        }
        .help(plugin.installs > 0 ? "\(plugin.id) · \(plugin.installs.formatted()) installs" : plugin.id)
    }

    private func add() {
        PluginShelf.shared.install(plugin) { command in
            // The marketplace wants you to approve something first: finish in a session, where it asks.
            model.runInNewSession(command, in: windowID)
        }
    }
}
