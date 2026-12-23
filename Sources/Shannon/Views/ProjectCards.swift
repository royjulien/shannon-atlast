import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ShannonCore
import AtlastKit

/// A project in the left sidebar: its name with a + for a new session, then its groups (each a tinted
/// block) and sessions, the pinned ones first. Click the name to fold it; drop a session or a group
/// anywhere on it to move it here.
struct ProjectCard: View {
    static let inset: CGFloat = 10
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let project: Project
    let items: [StripItem]
    let model: AppModel
    /// In the rail's popover: always open, no fold arrow.
    var alwaysOpen = false
    @State private var hovering = false
    @AppStorage(SidebarDensity.key) private var compact = false

    var body: some View {
        let hinted = model.activeDropHint == DropHint(windowID: windowID, target: .intoProject(project.id))
        let open = alwaysOpen || !project.isCollapsed
        VStack(alignment: .leading, spacing: 0) {
            header(open: open)
            if open {
                VStack(spacing: 2) {
                    ForEach(Self.blocks(items)) { block in
                        if let group = block.group {
                            VStack(spacing: 1) {
                                GroupRow(windowID: windowID, group: group, count: block.count, model: model)
                                StripRows(windowID: windowID, items: block.tabs.map { .tab($0) }, model: model)
                            }
                            .padding(.horizontal, compact ? 2 : 3)
                            .padding(.bottom, group.isCollapsed || compact ? 2 : 4)
                            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
                                .fill(group.color.color.opacity(0.10)))
                        } else {
                            StripRows(windowID: windowID, items: block.tabs.map { .tab($0) }, model: model)
                        }
                    }
                    let runs = model.listedRuns(inProject: project.id, in: windowID)
                    if !runs.isEmpty { ScheduledRuns(windowID: windowID, project: project.id, runs: runs, model: model) }
                }
                // Set in from the project's name, so its sessions, groups and runs read as its own.
                .padding(.leading, ProjectCard.inset * scale)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
            .fill(hinted ? Color(Theme.blue).opacity(0.12) : .clear).padding(.top, 8))
        .contentShape(Rectangle())
        .onDrop(of: [.shannonTab, .shannonGroup],
                delegate: StripDropDelegate(windowID: windowID, model: model) { _ in .intoProject(project.id) })
    }

    private func header(open: Bool) -> some View {
        // Folded, the project still says when one of its sessions works or is done.
        let listed = (model.window(windowID)?.tabs(inProject: project.id) ?? [])
            .filter { $0.routineID.flatMap { RoutineBook.shared.routine($0) }?.hidesRuns != true }
        let status = open ? .none : listed.map { model.status(ofTab: $0) }.max() ?? .none
        return HStack(spacing: 2) {
            HStack(spacing: 6) {
                Text(project.name)
                    .font(.system(size: 12 * scale, weight: .semibold))
                    .foregroundStyle(.look(Look.muted))
                    .lineLimit(1)
                if status > .idle { StatusDot(status: status, active: false, tint: Color(Theme.blue)) }
                if !alwaysOpen {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9 * scale, weight: .semibold))
                        .foregroundStyle(.look(Look.faint))
                        .rotationEffect(.degrees(open ? 0 : -90))
                        .opacity(hovering || !open ? 1 : 0)
                }
                Spacer(minLength: 2)
            }
            .frame(height: 28 * scale)
            .contentShape(Rectangle())
            .onTapGesture { toggle() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(project.name)
            .accessibilityValue(alwaysOpen ? "" : open ? "Open" : "Folded")
            .accessibilityAddTraits(alwaysOpen ? .isHeader : [.isHeader, .isButton])
            .accessibilityAction { toggle() }
            if hovering {
                SidebarButton(symbol: "slider.horizontal.3", help: "Edit \(project.name)") { model.editingProject = (project.id, windowID) }
            }
            SidebarButton(symbol: "plus", help: "New session in \(project.name)") {
                model.newSession(inProject: project.id, windowID: windowID)
            }
            .contextMenu {
                ForEach(model.readyAIs) { ai in
                    Button("New Session with \(ai.name)") { model.newSession(with: ai, in: windowID, project: project.id) }
                }
                ForEach(project.launchers) { l in Button(l.name) { model.run(l, of: project.id, in: windowID) } }
                Button("New Terminal") { model.newTab(inProject: project.id, windowID: windowID) }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 2)
        .frame(height: 28 * scale)
        // In the rail's popover the popover's own margin is the space above.
        .padding(.top, alwaysOpen ? 0 : compact ? 6 : 10)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(Folder.short(project.folder) + (alwaysOpen ? "" : "\nDrag to reorder"))
        .contextMenu { ProjectMenu(windowID: windowID, project: project, model: model) }
        .draggableProject(project.id, model: model, enabled: !alwaysOpen)
    }

    private func toggle() {
        guard !alwaysOpen else { return }
        withAnimation(.snappy(duration: 0.2)) { model.toggleProjectCollapsed(project.id) }
    }

    /// A group's chip with the tabs under it, or one tab on its own.
    struct Block: Identifiable {
        let id: UUID
        var group: TabGroup?
        var count = 0
        var tabs: [TerminalTab] = []
    }

    static func blocks(_ items: [StripItem]) -> [Block] {
        var out: [Block] = []
        for item in items {
            switch item {
            case .chip(let g, let count):
                out.append(Block(id: g.id, group: g, count: count))
            case .tab(let t):
                if let g = t.groupID, let last = out.indices.last, out[last].group?.id == g {
                    out[last].tabs.append(t)
                } else {
                    out.append(Block(id: t.id, tabs: [t]))
                }
            }
        }
        // Pinned ones first, in the order they were; the rest as they are.
        func pinned(_ block: Block) -> Bool { block.group == nil && block.tabs.first?.important == true }
        return out.filter(pinned) + out.filter { !pinned($0) }
    }
}

/// The project's right-click menu, on its card and its rail tile.
struct ProjectMenu: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let project: Project
    let model: AppModel

    var body: some View {
        Button("New Session") { model.newSession(inProject: project.id, windowID: windowID) }
        if model.readyAIs.count > 1 {
            Menu("New Session with") {
                ForEach(model.readyAIs) { ai in Button(ai.name) { model.newSession(with: ai, in: windowID, project: project.id) } }
            }
        }
        Button("New Terminal") { model.newTab(inProject: project.id, windowID: windowID) }
        ForEach(project.launchers) { l in
            Button(l.name) { model.run(l, of: project.id, in: windowID) }
        }
        Divider()
        Button("Edit Project…") { model.editingProject = (project.id, windowID) }
        Menu("Browser Profile") {
            BrowserProfileChoices(selected: project.browserProfile, none: "Ask When Claude Needs the Browser") {
                model.setBrowserProfile($0, project: project.id)
            }
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.folder)]) }
        Divider()
        Button("Move Up") { withAnimation(.snappy) { model.moveProject(project.id, by: -1) } }
            .disabled(model.projects.first?.id == project.id)
        Button("Move Down") { withAnimation(.snappy) { model.moveProject(project.id, by: 1) } }
            .disabled(model.projects.last?.id == project.id)
        Divider()
        Button("New Project…") { model.newProject(in: windowID) }
        Button("Delete Project…", role: .destructive) { model.askToDelete(project, in: windowID) }
    }
}

/// Tabs in no project: plain rows under the projects. While you drag a tab, dropping it here takes it out
/// of its project.
struct LooseTabs: View {
    @Environment(\.interfaceScale) private var scale
    @AppStorage(SidebarDensity.key) private var compact = false
    let windowID: UUID
    let items: [StripItem]
    let model: AppModel

    var body: some View {
        let hinted = model.activeDropHint == DropHint(windowID: windowID, target: .intoProject(nil))
        VStack(spacing: 2) {
            // Named, and set in as a project's are: under the last project they'd read as its own.
            if !items.isEmpty { SidebarHeading(title: "Other sessions", compact: compact) }
            StripRows(windowID: windowID, items: items, model: model)
                .padding(.leading, ProjectCard.inset * scale)
            if model.currentDrag != nil, items.isEmpty {
                Text("Drop here to take it out of its project")
                    .font(.system(size: 12 * scale))
                    .foregroundStyle(Color(hinted ? Theme.blue : Theme.textFaint))
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(hinted ? Color(Theme.blue).opacity(0.12) : .clear))
        .contentShape(Rectangle())
        .onDrop(of: [.shannonTab, .shannonGroup],
                delegate: StripDropDelegate(windowID: windowID, model: model) { _ in .intoProject(nil) })
    }
}

/// The sidebar folded: new session and search, then a tile per project with the most urgent of its sessions
/// as a dot. Click one for its sessions, drop one on it to move it there.
struct ProjectRail: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let model: AppModel
    var holdsWindowButtons = false
    let open: () -> Void
    @State private var shown: UUID?
    @State private var showLoose = false
    /// The list opens when the pointer rests on a tile, and closes once the pointer has been out of both the
    /// sidebar and the list for a moment. Where the pointer is gets read from the screen, not from hover
    /// events: a list that isn't the key window gets none, and closed under the pointer.
    @State private var hoverSerial = 0
    @State private var railFrame: CGRect = .zero

    @State private var watching = false

    private func rest(on key: String, _ inside: Bool) {
        guard inside else { return }
        hoverSerial += 1
        let serial = hoverSerial
        guard model.currentDrag == nil, model.projectDrag == nil else { return }
        // From one tile to the next while a list is open: at once. The first one waits a blink, so the pointer
        // passing over the rail on its way somewhere else doesn't flash lists open.
        let switching = shown != nil || showLoose
        DispatchQueue.main.asyncAfter(deadline: .now() + (switching ? 0 : 0.06)) {
            guard hoverSerial == serial, pointerIn(railFrame) else { return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                if key == "loose" { shown = nil; showLoose = true } else { showLoose = false; shown = UUID(uuidString: key) }
            }
            watchPointer()
        }
    }

    /// While a list is open: closes it as soon as the pointer is out of the sidebar and the list (two looks
    /// in a row, 40 ms apart, so crossing from a tile onto its list never closes it).
    private func watchPointer() {
        guard !watching else { return }
        watching = true
        Task { @MainActor in
            var outside = 0
            while shown != nil || showLoose {
                try? await Task.sleep(for: .milliseconds(40))
                let point = NSEvent.mouseLocation
                let inList = NSApp.windows.contains { window in
                    window.isVisible && String(describing: type(of: window)).contains("Popover") && window.frame.insetBy(dx: -6, dy: -6).contains(point)
                }
                outside = inList || pointerIn(railFrame) ? 0 : outside + 1
                if outside >= 2 {
                    var instant = Transaction()
                    instant.disablesAnimations = true
                    withTransaction(instant) { shown = nil; showLoose = false }
                }
            }
            watching = false
        }
    }

    /// Whether the pointer is over `frame`, given in the window's own coordinates from its top left.
    private func pointerIn(_ frame: CGRect) -> Bool {
        guard let window = model.nsWindow(windowID), let content = window.contentView else { return false }
        let local = NSRect(x: frame.minX, y: content.bounds.height - frame.maxY, width: frame.width, height: frame.height)
        return window.convertToScreen(local).contains(NSEvent.mouseLocation)
    }

    static let width: CGFloat = 60

    /// "Overstock Sheets" is OS, "Shannon" is Sh, "OSC" is OS: two letters tell projects apart better than one.
    static func initials(_ name: String) -> String {
        let words = name.split { !$0.isLetter && !$0.isNumber }
        if words.count >= 2 { return words.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined() }
        let word = String(words.first ?? Substring(name))
        return word.prefix(1).uppercased() + word.dropFirst().prefix(1)
    }

    var body: some View {
        let window = model.window(windowID)
        let projects = model.projects(in: windowID)
        let others = TabSidebar.itemsInNoProject(window, projects: projects)
        let active = window?.activeTab
        VStack(spacing: 4) {
            LookIcon("sidebar.left", "Show sidebar", size: 15, box: 36, action: open)
            LookIcon("plus", "New session", keys: "⇧⌘N", size: 15, box: 36) { model.newSession(in: windowID) }
            LookIcon("magnifyingglass", "Search", keys: "⌘K", size: 15, box: 36) { model.searching = windowID }
            ForEach(WindowStage.Place.allCases, id: \.self) { place in
                let on = model.place(of: windowID) == place
                LookIcon(place.symbol, place.title, size: 15, box: 36, tint: on ? Look.text : nil) {
                    withAnimation(.snappy(duration: 0.18)) { model.go(to: place, in: windowID) }
                }
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.selected)).opacity(on ? 1 : 0))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(projects) { project in
                        tile(project, active: active?.projectID == project.id && model.place(of: windowID) == nil)
                            .draggableProject(project.id, model: model)
                            .projectDropZone(project.id, model: model, gap: 3)
                    }
                    if !others.isEmpty || model.currentDrag != nil {
                        looseTile(others, active: active.map { tab in others.contains { if case .tab(let t) = $0 { t.id == tab.id } else { false } } } ?? false)
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
            }
            ElsewhereTile(windowID: windowID, model: model)
            SettingsButton(windowID: windowID, model: model).padding(.bottom, 8)
        }
        .padding(.top, holdsWindowButtons ? 40 : 8)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(alignment: .top) { if holdsWindowButtons { TitleBarArea().frame(height: 40) } }
        .onChange(of: active?.id) { _, _ in shown = nil; showLoose = false }
        // A project picked up to move: its list gets out of the way.
        .onChange(of: model.projectDrag) { _, dragging in if dragging != nil { shown = nil; showLoose = false } }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { railFrame = $0 }
    }

    /// The O the sessions' rows show, for the most urgent of them; none when nothing is going on.
    private func dot(_ tabs: [TerminalTab]) -> VoiceRing.Mode? {
        switch tabs.map({ model.status(ofTab: $0) }).max() ?? .none {
        case .needsYou: .needsYou
        case .working: .working
        case .finished: .done
        case .background: .background
        default: nil
        }
    }

    private func label(_ text: String, active: Bool, dot: VoiceRing.Mode?, hinted: Bool, tint: Color? = nil) -> some View {
        Text(text)
            .font(.system(size: 13 * scale, weight: .semibold))
            .foregroundStyle(.look(Look.text))
            .frame(width: 36 * scale, height: 36 * scale)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
                .fill(hinted ? Color(Theme.blue).opacity(0.25) : tint.map { $0.opacity(active ? 0.45 : 0.25) } ?? .look(active ? Look.selected : Look.hover))
                .opacity(active || hinted || tint != nil ? 1 : 0.6))
            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
                .strokeBorder(.look(Look.text).opacity(active && tint != nil ? 0.5 : 0), lineWidth: 1.5))
            .overlay(alignment: .topLeading) {
                if let dot { RailRing(mode: dot).offset(x: -4 * scale, y: -4 * scale) }
            }
            .contentShape(Rectangle())
    }

    private func tile(_ project: Project, active: Bool) -> some View {
        let hinted = model.activeDropHint == DropHint(windowID: windowID, target: .intoProject(project.id))
        let tabs = model.window(windowID)?.tabs(inProject: project.id) ?? []
        // Not a Button: a button keeps the mouse to itself while it's down, so the tile could never be
        // dragged to a new place. A tap does what the button did.
        let toggle = { shown = shown == project.id ? nil : project.id }
        return label(Self.initials(project.name), active: active || shown == project.id, dot: dot(tabs), hinted: hinted,
                     tint: model.color(of: project).color)
        .handCursor()
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
        .onHover { rest(on: project.id.uuidString, $0) }
        .help(hinted ? "Move to \(project.name)" : "\(project.name) · \(tabs.count) session\(tabs.count == 1 ? "" : "s")")
        .accessibilityLabel("\(project.name), \(tabs.count) session\(tabs.count == 1 ? "" : "s")")
        .popover(isPresented: Binding(get: { shown == project.id }, set: { if !$0, shown == project.id { shown = nil } }),
                 arrowEdge: .trailing) {
            ScrollView(.vertical, showsIndicators: false) {
                ProjectCard(windowID: windowID, project: project,
                            items: model.window(windowID)?.stripItems(inProject: project.id) ?? [],
                            model: model, alwaysOpen: true)
                    .padding(8)
            }
            .frame(width: 290 * scale)
            .frame(maxHeight: 560)
            .background(PopoverWithoutFade())
            .fixedSize(horizontal: false, vertical: true)
            .background(.look(Look.sidebar))
        }
        .onDrop(of: [.shannonTab, .shannonGroup],
                delegate: StripDropDelegate(windowID: windowID, model: model) { _ in .intoProject(project.id) })
        .contextMenu { ProjectMenu(windowID: windowID, project: project, model: model) }
    }

    private func looseTile(_ items: [StripItem], active: Bool) -> some View {
        let hinted = model.activeDropHint == DropHint(windowID: windowID, target: .intoProject(nil))
        let tabs = items.compactMap { if case .tab(let tab) = $0 { tab } else { nil } }
        return Button { showLoose.toggle() } label: {
            label("\(tabs.count)", active: active || showLoose, dot: dot(tabs), hinted: hinted)
        }
        .buttonStyle(.pointer)
        .onHover { rest(on: "loose", $0) }
        .help(hinted ? "Take it out of its project" : "\(tabs.count) session\(tabs.count == 1 ? "" : "s") in no project")
        .accessibilityLabel("\(tabs.count) session\(tabs.count == 1 ? "" : "s") in no project")
        .popover(isPresented: $showLoose, arrowEdge: .trailing) {
            ScrollView(.vertical, showsIndicators: false) {
                LooseTabs(windowID: windowID, items: items, model: model).padding(8)
            }
            .frame(width: 290 * scale)
            .frame(maxHeight: 520)
            .background(PopoverWithoutFade())
            .fixedSize(horizontal: false, vertical: true)
            .background(.look(Look.sidebar))
        }
        .onDrop(of: [.shannonTab, .shannonGroup],
                delegate: StripDropDelegate(windowID: windowID, model: model) { _ in .intoProject(nil) })
    }
}

/// Laid over a project's card or rail tile while a project is dragged: drops it before
/// this one (top half) or after it (bottom half). Only there during a project drag, so it
/// takes the drop wherever the pointer is on the card, over its tabs too.
struct ProjectDropZone: View {
    @Environment(\.interfaceScale) private var scale
    let project: UUID
    let model: AppModel
    /// The room open beside it now (after it, or before), which isn't the project's own height.
    var opened: (after: Bool, room: CGFloat)?

    var body: some View {
        GeometryReader { g in
            let room = opened?.room ?? 0
            Color.clear
                .contentShape(Rectangle())
                .onDrop(of: [.shannonProject], delegate: ProjectDropDelegate(project: project, model: model, height: g.size.height - room,
                                                                            above: opened?.after == false ? room : 0))
        }
    }
}

struct ProjectDropDelegate: DropDelegate {
    let project: UUID
    let model: AppModel
    /// The project's own height, and the room opened above it, if any.
    let height: CGFloat
    var above: CGFloat = 0

    private func hint(_ info: DropInfo) -> ProjectDropHint? {
        guard let dragged = model.projectDrag, dragged != project else { return nil }
        return ProjectDropHint(project: project, after: info.location.y >= above + height / 2)
    }

    func validateDrop(info: DropInfo) -> Bool {
        model.projectDrag != nil && info.hasItemsConforming(to: [.shannonProject])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard model.projectDrag != nil else { return DropProposal(operation: .cancel) }
        let h = hint(info)
        if model.projectDropHint != h { model.projectDropHint = h }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if model.projectDropHint?.project == project { model.projectDropHint = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let h = hint(info) else {  // dropped back on itself
            model.projectDrag = nil
            model.projectDropHint = nil
            return true
        }
        withAnimation(.snappy(duration: 0.2)) { model.dropProject(on: project, after: h.after) }
        return true
    }
}

extension View {
    /// Lets this project be dragged to a new place among the others.
    @ViewBuilder func draggableProject(_ id: UUID, model: AppModel, enabled: Bool = true) -> some View {
        if enabled {
            onDrag {
                model.beginProjectDrag(id)
                return NSItemProvider(item: id.uuidString as NSString, typeIdentifier: UTType.shannonProject.identifier)
            }
        } else {
            self
        }
    }

    /// Takes a dragged project, with the marker where it would land.
    /// Where it would land, the projects move apart to make room for it.
    func projectDropZone(_ id: UUID, model: AppModel, gap: CGFloat) -> some View {
        let hint = model.activeProjectDropHint?.project == id ? model.activeProjectDropHint : nil
        let room = DropGap.size(false) + gap * 2
        return opacity(model.projectDrag == id ? 0.45 : 1)
            .padding(.top, hint?.after == false ? room : 0)
            .padding(.bottom, hint?.after == true ? room : 0)
            .animation(.snappy(duration: 0.22), value: hint)
            .overlay { if model.projectDrag != nil { ProjectDropZone(project: id, model: model, opened: hint.map { ($0.after, room) }) } }
    }
}

/// Puts the popover it's in up and away at once, with no fade: the folded sidebar's lists follow the pointer
/// from one project to the next, and a fade there read as lag. Uses AppKit's popover behind SwiftUI's only
/// if it can be found.
struct PopoverWithoutFade: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, class_getInstanceVariable(type(of: window), "_popover") != nil,
                  let popover = window.value(forKey: "popover") as? NSPopover else { return }
            popover.animates = false
        }
    }
}

/// A project's routine runs (Scheduled), one line folded: each routine's latest run, and any still working,
/// waiting for you, or done and not seen yet. Folded, its dot says the most urgent of them (blue: one is
/// done to look at). A routine that runs in the background (a job for something else) isn't listed.
struct ScheduledRuns: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let project: UUID?
    let runs: [TerminalTab]
    let model: AppModel
    @State private var hovering = false
    @AppStorage(SidebarDensity.key) private var compact = false

    var body: some View {
        let open = model.isScheduledOpen(project)
        let status = runs.map { model.status(ofTab: $0) }.max() ?? .none
        VStack(spacing: 2) {
            Button { withAnimation(.snappy(duration: 0.2)) { model.toggleScheduledOpen(project) } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 11 * scale, weight: .medium))
                        .foregroundStyle(.look(Look.faint))
                        .frame(width: 14 * scale)
                    Text("Scheduled").font(.system(size: 12 * scale)).foregroundStyle(.look(Look.muted))
                    Text("\(runs.count)").font(.system(size: 12 * scale)).foregroundStyle(.look(Look.faint))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9 * scale, weight: .semibold))
                        .foregroundStyle(.look(Look.faint))
                        .rotationEffect(.degrees(open ? 0 : -90))
                        .opacity(hovering || !open ? 1 : 0)
                    Spacer(minLength: 4)
                    if !open, status > .idle { StatusDot(status: status, active: false, tint: Color(Theme.blue)) }
                }
                .padding(.horizontal, 10)
                .frame(height: (compact ? 24 : 28) * scale)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(open ? "Fold the runs of this project’s routines" : "The runs of this project’s routines")
            .contextMenu {
                Button("Manage Routines…") { model.go(to: .scheduled, in: windowID) }
            }
            .accessibilityLabel("Scheduled, \(runs.count) runs")
            .accessibilityValue(open ? "Open" : "Folded")
            if open {
                StripRows(windowID: windowID, items: runs.map { .tab($0) }, model: model)
            }
        }
        // In a box of its own, as a group is: the runs belong to Scheduled, not to the sessions above.
        .padding(.horizontal, compact ? 2 : 3)
        .padding(.bottom, open ? (compact ? 2 : 4) : 0)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.pill)))
        .padding(.top, 2)
    }
}

/// The session O on a tile of the folded sidebar, in its top-left corner, on a disc of the sidebar's color
/// so it reads over the tile.
struct RailRing: View {
    @Environment(\.interfaceScale) private var scale
    let mode: VoiceRing.Mode

    var body: some View {
        VoiceRing(mode: mode)
            .frame(width: StatusDot.side * scale, height: StatusDot.side * scale)
            .padding(2 * scale)
            .background(Circle().fill(.look(Look.sidebar)))
            .allowsHitTesting(false)
    }
}
