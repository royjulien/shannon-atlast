import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AtlastKit
import ShannonCore

/// The left sidebar, with one job: your sessions. A new one and search at the top; then those that need you;
/// then each project with its sessions; the places (Library…), and your account with Settings at the bottom.
/// Folded, a tile per project (ProjectRail). Drag a session onto another, a group or a project to move it.
struct TabSidebar: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    @Bindable var model: AppModel
    /// Only the tiles: folded by you, or by a window too narrow for more.
    let folded: Bool
    /// Its edge drags; not in a window where it's over the rest.
    let canWiden: Bool
    /// What it floats on, as a card of its own; nil: beside the rest, on the window itself.
    enum Over { case page, window }
    var over: Over?
    /// The space to its right, where its edge is dragged.
    var gap: CGFloat = 0
    let open: () -> Void
    let fold: () -> Void

    static let minWidth: CGFloat = 210
    static let maxWidth: CGFloat = 420
    @AppStorage("tabSidebarWidth") private var width: Double = WindowContentView.usualSidebar
    @AppStorage(SidebarDensity.key) private var compact = false
    @State private var dragStart: Double?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: over == nil ? 0 : Look.large, style: .continuous)
        Group {
            if folded { ProjectRail(windowID: windowID, model: model, floats: over != nil, open: open) }
            else { expanded.frame(width: over == .window ? 248 : over == .page ? width - 4 : width) }
        }
        .background {
            if over != nil {
                ZStack {
                    if over == .page { BehindBlur() }
                    Rectangle().fill(.look(Look.card)).opacity(over == .page ? 0.94 : 1)
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(.look(Look.hairline)))
                .compositingGroup()
                .shadow(color: .black.opacity(0.28), radius: 17, y: 10)
            }
        }
        .overlay(alignment: .trailing) {
            if canWiden {
                EdgeResizer(drag: resize, ended: { dragStart = nil }, toggle: { if folded { open() } else { fold() } })
                    .offset(x: (EdgeResizer.grab + gap) / 2)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sessions")
    }

    /// Narrower than this and it folds; wider again and it opens.
    private static let foldAt: CGFloat = 150

    private func resize(_ dx: CGFloat) {
        let start = dragStart ?? (folded ? ProjectRail.width : width)
        dragStart = start
        let wanted = start + dx, small = wanted < Self.foldAt
        if small != folded { if small { fold() } else { open() } }
        if !small { width = min(Self.maxWidth, max(Self.minWidth, wanted)) }
    }

    private var expanded: some View {
        let window = model.window(windowID)
        let projects = model.projects(in: windowID)
        let needing = model.tabsAsking(in: windowID)
        let moved = Set(needing.map(\.id))
        let others = Self.itemsInNoProject(window, projects: projects).without(moved)
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                NavRow(symbol: "plus", title: "New session", keys: "⇧⌘N") { model.newSession(in: windowID) }
                    .contextMenu {
                        Button("New Session") { model.newSession(in: windowID) }
                        Button("New Web Tab") { model.showPage(in: windowID); model.atlast(windowID).newTab() }
                        Button("New Routine…") { RoutineBook.shared.startNew(in: windowID) }
                    }
                NavRow(symbol: "magnifyingglass", title: "Search", keys: "⌘K") { model.searching = windowID }
                if Onboarding.shared.listed { GettingStarted(windowID: windowID, model: model).padding(.top, 10) }
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        if !needing.isEmpty {
                            SidebarHeading(title: "Needs you", compact: compact)
                            VStack(spacing: 4) {
                                ForEach(needing) { tab in
                                    SidebarTabRow(windowID: windowID, tab: tab, isActive: window?.activeTabID == tab.id && model.place(of: windowID) == nil, model: model, asks: true).id(tab.id)
                                }
                            }
                        }
                        ForEach(projects) { project in
                            ProjectCard(windowID: windowID, project: project,
                                        items: (window?.stripItems(inProject: project.id) ?? []).without(moved), model: model)
                                .projectDropZone(project.id, model: model, gap: 0)
                        }
                        if projects.isEmpty {
                            VStack(spacing: 0) { StripRows(windowID: windowID, items: others, model: model) }.padding(.top, 14)
                        } else if !others.isEmpty || model.currentDrag != nil {
                            LooseTabs(windowID: windowID, items: others, model: model).padding(.top, others.isEmpty ? 10 : 0)
                        }
                        let looseRuns = model.listedRuns(inProject: nil, in: windowID)
                        if !looseRuns.isEmpty {
                            ScheduledRuns(windowID: windowID, project: nil, runs: looseRuns, model: model).padding(.top, 6)
                        }
                        NavRow(symbol: "folder", title: "New project", help: "A folder, its sessions, and who Claude browses as", quiet: true) { model.newProject(in: windowID) }
                            .landmark(.project)
                            .padding(.top, 12)
                        EndDropArea(windowID: windowID, model: model, target: projects.isEmpty ? .end : .intoProject(nil))
                    }
                    .animation(.snappy(duration: 0.18), value: window?.stripItems ?? [])
                    .animation(.snappy(duration: 0.18), value: projects.map(\.id))
                    .animation(.snappy(duration: 0.18), value: needing.map(\.id))
                }
                .onChange(of: window?.activeTabID) { _, id in
                    guard let id else { return }
                    // A session chosen in a folded project (⌘1…9, a notification) opens the project.
                    if let p = window?.tab(id)?.projectID, model.project(p)?.isCollapsed == true {
                        model.toggleProjectCollapsed(p)
                    }
                    withAnimation { proxy.scrollTo(id) }
                }
            }
            VStack(spacing: 0) {
                ForEach(WindowStage.Place.allCases, id: \.self) { place in
                    NavRow(symbol: place.symbol, title: place.title, help: place.help, muted: true, selected: model.place(of: windowID) == place) {
                        withAnimation(.snappy(duration: 0.18)) { model.go(to: place, in: windowID) }
                    }
                }
            }
            .padding(.vertical, 8)
            .overlay(alignment: .top) { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
            ElsewhereLine(windowID: windowID, model: model)
            AccountRow(windowID: windowID, model: model)
        }
        .padding(.top, over == nil ? 4 : 8)
        .padding(.leading, over == nil ? 12 : 8)
        .padding(.trailing, 8)
    }

    /// Group chips and sessions in no project (or one that's gone).
    static func itemsInNoProject(_ window: WindowLayout?, projects: [Project]) -> [StripItem] {
        let known = Set(projects.map(\.id))
        return (window?.stripItems ?? []).filter { item in
            switch item {
            case .chip(let g, _): window?.project(ofGroup: g.id).map { !known.contains($0) } ?? true
            case .tab(let t): (t.projectID.map { !known.contains($0) } ?? true) && t.routineID == nil
            }
        }
    }
}

extension [StripItem] {
    /// Without the sessions listed under "Needs you", which move there until you answer.
    func without(_ moved: Set<UUID>) -> [StripItem] {
        moved.isEmpty ? self : filter { if case .tab(let tab) = $0 { !moved.contains(tab.id) } else { true } }
    }
}

/// What's behind the window's own content, blurred: under the sidebar floating on a page.
struct BehindBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .withinWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A row that does something, with its shortcut: New session, Search; or a place: Library, Scheduled…
private struct NavRow: View {
    @Environment(\.interfaceScale) private var scale
    let symbol: String
    let title: String
    var keys: String?
    var help: String?
    /// Its words a shade back (a place), or two (New project).
    var muted = false
    var quiet = false
    var selected = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10 * scale) {
                Image(systemName: symbol).font(.system(size: 14 * scale, weight: .medium)).frame(width: 16 * scale)
                    .foregroundStyle(.look(quiet ? Look.faint : Look.text))
                Text(title).font(.system(size: 13 * scale)).foregroundStyle(.look(quiet ? Look.faint : muted && !selected ? Look.muted : Look.text))
                Spacer(minLength: 4)
                if let keys { Text(keys).font(.system(size: 12 * scale)).foregroundStyle(.look(Look.faint)) }
            }
            .padding(.horizontal, 8)
            .frame(height: 32 * scale)
            .lookRow(selected: selected, hovering: hovering, onWindow: true)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help(keys.map { "\(help ?? title) (\($0))" } ?? help ?? title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct SidebarHeading: View {
    @Environment(\.interfaceScale) private var scale
    let title: String
    let compact: Bool
    var body: some View {
        Text(title).font(.system(size: 12 * scale, weight: .semibold)).foregroundStyle(.look(Look.faint)).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 8)
            .frame(height: (compact ? 24 : 28) * scale)
            .padding(.top, compact ? 8 : 14)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Your account with the AI new chats start with, and Settings.
private struct AccountRow: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let model: AppModel
    @State private var hovering = false
    private var account: ClaudeAccount { .shared }

    var body: some View {
        let status = account.status, ai = AIAccounts.shared.defaultAI, ready = AIAccounts.shared.status(ai).ready
        // Someone who only uses ChatGPT isn't told to sign in to Claude, nor is Claude with your API key.
        let other = status?.signedIn != true && (ai != .claude || ready)
        let name = other ? (ready ? ai.name : "Set up \(ai.name)") : Self.name(status)
        HStack(spacing: 4) {
            Button { SettingsPanel.shared.show(tab: other ? "ai" : "setup", model: model) } label: {
                HStack(spacing: 10 * scale) {
                    if other { AIBadge(ai: ai, size: 26 * scale) } else {
                        Text(String(name.prefix(1)).uppercased()).font(.system(size: 13 * scale, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 26 * scale, height: 26 * scale).background(Circle().fill(Color(NSColor(hex: 0x6B4E9B))))
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(name).font(.system(size: 13 * scale, weight: .semibold)).foregroundStyle(.look(Look.text))
                        // Signed out, the name already says what to do.
                        if other ? ready : status?.signedIn == true { Text(other ? "Ready" : "Claude account").font(.system(size: 12 * scale)).foregroundStyle(.look(Look.faint)) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(height: 40 * scale)
                .lookRow(selected: false, hovering: hovering, onWindow: true)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .onHover { hovering = $0 }
            .help(other ? "Your AIs" : status?.email.map { "\($0)\nYour Claude account" } ?? "Your Claude account")
            .accessibilityLabel(other ? name : "Claude account: \(name)")
            SettingsButton(windowID: windowID, model: model)
        }
        .padding(.trailing, 4)
        .frame(height: 48 * scale)
        .overlay(alignment: .top) { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
    }

    /// "ana.lopez@…" is Ana.
    static func name(_ status: ClaudeAccountStatus?) -> String {
        guard let status, status.signedIn else { return "Sign in to Claude" }
        guard let first = status.email?.split(separator: "@").first?.split(whereSeparator: { ".+_-0123456789".contains($0) }).first else { return "Claude" }
        return first.prefix(1).uppercased() + first.dropFirst()
    }
}

/// One session in the sidebar: its circle and its name. Under "Needs you", on yellow, with what it asks.
struct SidebarTabRow: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let tab: TerminalTab
    let isActive: Bool
    let model: AppModel
    var asks = false
    /// What it asks, once its question is on its screen.
    @State private var question: String?
    @State private var hovering = false
    /// Over the close button, whose click the row gets too: closing a tab isn't opening it.
    @State private var overClose = false
    @State private var height: CGFloat = 30
    @State private var draft = ""
    @AppStorage(SidebarDensity.key) private var compact = false
    @FocusState private var fieldFocused: Bool

    private var isRenaming: Bool { model.renamingTabID == tab.id }

    var body: some View {
        let status = model.status(ofTab: tab)
        // One line: what it's doing as a circle, and its name. What it was asked, and the folder, are in the tooltip.
        HStack(alignment: asks ? .top : .center, spacing: 10 * scale) {
            StatusDot(status: status, active: false, tint: Color(Theme.blue),
                      background: model.hasBackgroundWork(tab))
                .padding(.top, asks ? 2 * scale : 0)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8 * scale) {
                    if isRenaming { nameField } else {
                        Text(tab.displayTitle)
                            .font(.system(size: 13 * scale, weight: asks || status == .finished ? .semibold : .regular))
                            .foregroundStyle(.look(Look.text))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    marks
                    Spacer(minLength: 0)
                }
                if asks {
                    Text(question ?? "Has a question for you").font(.system(size: 13 * scale)).foregroundStyle(.look(Look.muted)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            trailing(status)
        }
        .padding(.horizontal, asks ? 10 : 8)
        .padding(.vertical, asks ? 9 : 0)
        .frame(height: asks ? nil : (compact ? 26 : 32) * scale)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookRow(selected: isActive && !asks, hovering: hovering && !asks, onWindow: true)
        .background {
            if asks {
                RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.needsBox))
                    .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(Look.needsYou)).opacity(isActive ? 1 : 0))
            }
        }
        .task(id: asks) {
            // Its question comes a moment after it says it has one, and another can follow it.
            while asks, !Task.isCancelled {
                let now = model.question(in: tab)
                if now != question { question = now }
                try? await Task.sleep(for: .milliseconds(question == nil ? 250 : 1000))
            }
        }
        .background(GeometryReader { g in Color.clear.onAppear { height = g.size.height }
            .onChange(of: g.size.height) { _, h in height = h } })
        // Where a dragged session would land, the rows move apart to make room for it, as in Finder.
        .opacity(model.currentDrag == .tab(tab.id) ? 0.4 : 1)
        .padding(.top, hint == .beforeTab(tab.id) ? DropGap.size(compact) : 0)
        .padding(.bottom, hint == .afterTab(tab.id) ? DropGap.size(compact) : 0)
        .animation(.snappy(duration: 0.22), value: hint)
        .contentShape(Rectangle())
        .onHover { hovering = $0; if !$0 { overClose = false } }
        .onChange(of: model.currentDrag) { _, _ in hovering = false; overClose = false }
        .onTapGesture(count: 2) { model.renamingTabID = tab.id }
        .handCursor()
        .simultaneousGesture(TapGesture().onEnded { if !overClose { model.open(tab.id) } })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.displayTitle)
        .accessibilityValue(status == .needsYou ? "Needs you" : status == .working ? "Working" : status == .finished ? "Done"
            : status == .background ? "Running in the background" : "")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.open(tab.id) }
        .accessibilityAction(named: "Close session") { model.requestCloseTab(tab.id) }
        .onDrag {
            model.beginDrag(.tab(tab.id))
            return NSItemProvider(item: tab.id.uuidString as NSString,
                                  typeIdentifier: UTType.shannonTab.identifier)
        }
        .onDrop(of: [.shannonTab, .shannonGroup],
                delegate: StripDropDelegate(windowID: windowID, model: model) { point in
                    // The row itself, not the room opened above it, decides: no flicker as it opens.
                    let above = hint == .beforeTab(tab.id) ? DropGap.size(compact) : 0
                    return point.y < above + height / 2 ? .beforeTab(tab.id) : .afterTab(tab.id)
                })
        .contextMenu { TabContextMenu(tab: tab, windowID: windowID, model: model) }
        .help(([subtitle] + [model.currentDirectory(of: tab).map(Folder.short), tab.linkedPage.flatMap(URL.init(string:))?.host().map { "Kept with \($0)" }])
            .compactMap { $0 }.joined(separator: "\n"))
    }

    private var nameField: some View {
        TextField("Name", text: $draft)
            .textFieldStyle(.plain)
            .font(.system(size: 13 * scale))
            .focused($fieldFocused)
            .onSubmit(commitRename)
            .onExitCommand { model.renamingTabID = nil }
            .onChange(of: fieldFocused) { _, focused in if !focused { commitRename() } }
            .onAppear {
                draft = tab.customTitle ?? tab.displayTitle
                DispatchQueue.main.async { fieldFocused = true }
            }
    }

    /// Small, after the name: another AI, pinned, split.
    @ViewBuilder private var marks: some View {
        if let ai = model.ai(ofTab: tab), ai != .claude {
            AIBadge(ai: ai, size: 14).help("Runs \(ai.name)")
        }
        if tab.important == true {
            Image(systemName: "pin")
                .font(.system(size: 11 * scale, weight: .medium))
                .foregroundStyle(.look(Look.faint))
                .help("Pinned to the top of its project")
        }
        if tab.isSplit {
            // One dot per pane, in its status color.
            HStack(spacing: 3) {
                ForEach(tab.paneIDs, id: \.self) { pane in
                    let s = model.status(ofPane: pane, in: tab)
                    Circle().fill(dotColor(s, focused: isActive && pane == tab.focusedPaneID))
                        .frame(width: 5 * scale, height: 5 * scale)
                }
            }
        }
    }

    /// The close button on hover; else the command running in it.
    @ViewBuilder private func trailing(_ status: AppModel.PaneStatus) -> some View {
        if hovering {
            Button { model.requestCloseTab(tab.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11 * scale, weight: .medium))
                    .foregroundStyle(.look(overClose ? Look.text : Look.muted))
                    .frame(width: 28 * scale, height: (asks ? 18 : compact ? 24 : 28) * scale)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pointer)
            .onHover { overClose = $0 }
            .help("Close session")
            .padding(.trailing, asks ? -6 : -7)
        } else if !asks, let command = runningCommand {
            Text(command)
                .font(.system(size: 12 * scale))
                .foregroundStyle(.look(Look.faint))
                .lineLimit(1)
                .layoutPriority(1)
        }
    }

    /// In a terminal; what an AI does shows in the circle at the start of the row.
    private var runningCommand: String? {
        guard model.agent(inTab: tab) == nil, let command = model.titleBars[tab.focusedPaneID]?.command, !command.hasPrefix("-") else { return nil }
        return command.split(separator: " ").first.map(String.init) ?? command
    }

    /// What's going on, in a line: Claude's question, its last prompt, or the running command.
    private var subtitle: String? {
        if let agent = model.agent(inTab: tab) {
            switch agent.status {
            case .waiting: return "Needs you: " + (question ?? agent.waitingFor ?? agent.lastPrompt ?? "a question")
            case .busy: return agent.lastPrompt.map { "Working: " + $0 } ?? "Working…"
            case .idle where agent.backgroundWork:
                return "Answered, " + (agent.backgroundSummary ?? "") + (agent.lastPrompt.map { ": " + $0 } ?? "")
            case .idle: return agent.lastPrompt ?? "Nothing going on"
            }
        }
        guard let command = model.titleBars[tab.focusedPaneID]?.command, !command.hasPrefix("-") else { return nil }
        return command
    }

    private func dotColor(_ s: AppModel.PaneStatus, focused: Bool) -> Color {
        if let alert = StatusStyle.alertColor(s) { return alert }
        if s == .working { return Color(Theme.claudeOrange) }
        if s == .background { return .look(Look.running) }
        return focused ? Color(Theme.accent) : Color(Theme.dot)
    }

    private var hint: DropTarget? {
        model.activeDropHint?.windowID == windowID ? model.activeDropHint?.target : nil
    }

    private func commitRename() {
        guard isRenaming else { return }
        let value = draft == tab.autoTitle ? nil : draft
        model.rename(tab: tab.id, to: value)
        model.renamingTabID = nil
    }
}

/// A group's chip (click to collapse, double-click to edit, drag to move) with its
/// tab count and a "+" for a new tab in it.
struct GroupRow: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let group: TabGroup
    let count: Int
    let model: AppModel
    @State private var hovering = false
    @AppStorage(SidebarDensity.key) private var compact = false

    var body: some View {
        HStack(spacing: 4) {
            GroupChipView(windowID: windowID, group: group, tabCount: count, model: model, compact: compact)
            Button { withAnimation(.snappy(duration: 0.2)) { model.toggleCollapsed(group.id) } } label: {
                Image(systemName: group.isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 11 * scale, weight: .medium))
                    .foregroundStyle(.look(Look.faint))
                    .frame(width: 28 * scale, height: 28 * scale)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pointer)
            .help(group.isCollapsed ? "Expand group" : "Collapse group")
            Spacer()
            SidebarButton(symbol: "plus", help: "New session in this group") { model.newTab(inGroup: group.id) }
                .opacity(hovering ? 1 : 0)
        }
        .padding(.top, compact ? 2 : 6)
        .padding(.trailing, 2)
        .onHover { hovering = $0 }
    }
}

/// Space under the last session: drop here to move one to the end; double-click for a new terminal.
struct EndDropArea: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let model: AppModel
    var target: DropTarget = .end

    var body: some View {
        let hinted = model.activeDropHint == DropHint(windowID: windowID, target: target)
        Rectangle()
            .fill(Color.clear)
            .frame(maxWidth: .infinity, minHeight: 80)
            .contentShape(Rectangle())
            .padding(.top, hinted ? DropGap.size(false) : 0)
            .animation(.snappy(duration: 0.22), value: hinted)
            .onTapGesture(count: 2) { model.newTab(in: windowID, nextToActive: false) }
            .onDrop(of: [.shannonTab, .shannonGroup],
                    delegate: StripDropDelegate(windowID: windowID, model: model) { _ in target })
    }
}

/// The room the sidebar opens where a dragged session or project would land.
enum DropGap {
    static func size(_ compact: Bool) -> CGFloat { compact ? 24 : 32 }
}

/// The horizontal insertion marker while dragging in the sidebar.
struct DropLine: View {
    @Environment(\.interfaceScale) private var scale
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.radius).fill(Color(Theme.accent)).frame(height: 3 * scale).padding(.horizontal, 6).offset(y: -1.5)
    }
}

/// A small icon in the sidebar.
struct SidebarButton: View {
    @Environment(\.interfaceScale) private var scale
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View { LookIcon(symbol, help, size: 12, action: action) }
}

/// Group chips and tabs, in order.
struct StripRows: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let items: [StripItem]
    let model: AppModel

    var body: some View {
        let window = model.window(windowID)
        ForEach(items) { item in
            switch item {
            case .chip(let group, let count):
                GroupRow(windowID: windowID, group: group, count: count, model: model)
                    .id(group.id)
            case .tab(let tab):
                SidebarTabRow(windowID: windowID, tab: tab,
                              isActive: window?.activeTabID == tab.id && model.place(of: windowID) == nil, model: model)
                    .id(tab.id)
            }
        }
    }
}

/// Compact sidebar (Settings): smaller text and tighter rows, for a long list of tabs.
enum SidebarDensity {
    static let key = "compactSidebar"
}
