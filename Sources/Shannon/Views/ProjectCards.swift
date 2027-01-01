import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ShannonCore
import AtlastKit

/// A project in the left sidebar: its name with a + for a new session, then its groups (each a tinted
/// block) and sessions, the pinned ones first. Click the name to fold it; drop a session or a group
/// anywhere on it to move it here.
struct ProjectCard: View {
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
                VStack(spacing: 0) {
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
            .fill(.look(Look.on)).opacity(hinted ? 1 : 0).padding(.top, 8))
        .contentShape(Rectangle())
        .stripDrop(windowID, model) { _ in .intoProject(project.id) }
    }

    private func header(open: Bool) -> some View {
        // Folded, the project still says when one of its sessions works or is done.
        let status = open ? .none : AppModel.PaneStatus.together(model.shownTabs(inProject: project.id, in: windowID).map { model.status(ofTab: $0) })
        return HStack(spacing: 2) {
            HStack(spacing: 6) {
                Text(project.name)
                    .font(.system(size: 12 * scale, weight: .semibold))
                    .foregroundStyle(.look(Look.faint))
                    .lineLimit(1)
                if status > .idle { StatusDot(status: status) }
                if !alwaysOpen {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11 * scale, weight: .medium))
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
                LookMenu("ellipsis", "More for \(project.name)") { ProjectMenu(windowID: windowID, project: project, model: model) }
            }
            LookIcon("plus", "New session in \(project.name)", size: 12) {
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
        .padding(.leading, 8)
        .frame(height: 28 * scale)
        // In the rail's popover the popover's own margin is the space above.
        .padding(.top, alwaysOpen ? 0 : compact ? 8 : 14)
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
                if let last = out.indices.last, t.helps != nil && out[last].tabs.contains(where: { $0.id == t.helps }) || t.groupID != nil && out[last].group?.id == t.groupID {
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
        Button("Earlier Sessions…") { model.showEarlier(of: project, in: windowID) }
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
        VStack(spacing: 0) {
            // Named, as a project's are: under the last project they'd read as its own.
            if !items.isEmpty { SidebarHeading(title: "Other sessions", compact: compact) }
            StripRows(windowID: windowID, items: items, model: model)
            if model.currentDrag != nil, items.isEmpty {
                Text("Drop here to take it out of its project")
                    .font(.system(size: 12 * scale))
                    .foregroundStyle(.look(hinted ? Look.text : Look.faint))
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hinted ? 1 : 0))
        .contentShape(Rectangle())
        .stripDrop(windowID, model) { _ in .intoProject(nil) }
    }
}

/// The sidebar folded: new session and search, then a tile per project with the most urgent of its sessions
/// as a dot. Click one for its sessions, drop one on it to move it there.
struct ProjectRail: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let model: AppModel
    /// On a card of its own, over a page.
    var floats = false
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
            watchPointer() // first: the list is made knowing it's watched
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                if key == "loose" { shown = nil; showLoose = true } else { showLoose = false; shown = UUID(uuidString: key) }
            }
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
                let point = pointer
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
        return window.convertToScreen(local).contains(pointer)
    }

    /// Where it is on the screen.
    private var pointer: NSPoint {
        #if DEBUG
        DebugUI.shared.pointer ?? NSEvent.mouseLocation
        #else
        NSEvent.mouseLocation
        #endif
    }

    static let width: CGFloat = 56

    /// A click on a tile: back to the chat you were on there. On it already, or none there: its list.
    private func go(_ tabs: [TerminalTab], list: () -> Void) {
        guard let window = model.window(windowID), let last = window.lastUsed(of: tabs),
              last.id != window.activeTabID || model.place(of: windowID) != nil || !model.stage(windowID).chatOnScreen else {
            if pointerIn(railFrame) { watchPointer() }
            list()
            return
        }
        hoverSerial += 1 // a list about to open stays away
        shown = nil
        showLoose = false
        model.open(last.id)
    }

    /// "Winter Sale" is WS, "Shannon" is Sh, "OSC" is OS: two letters tell projects apart better than one.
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
        VStack(spacing: 6) {
            LookIcon("plus", "New session", keys: "⇧⌘N", box: 36) { model.newSession(in: windowID) }
            LookIcon("magnifyingglass", "Search", keys: "⌘K", box: 36) { model.searching = windowID }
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
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
            }
            OtherProfileTiles(windowID: windowID, model: model)
            VStack(spacing: 2) {
                Rectangle().fill(.look(Look.hairline)).frame(width: 28, height: 1).padding(.bottom, 4)
                ForEach(WindowStage.Place.allCases, id: \.self) { place in
                    LookIcon(place.symbol, "\(place.title). \(place.help)", box: 34, lit: model.place(of: windowID) == place) {
                        withAnimation(.snappy(duration: 0.18)) { model.go(to: place, in: windowID) }
                    }
                }
            }
            StarTile()
            UpdateTile()
            SettingsButton(windowID: windowID, model: model).padding(.bottom, 12)
        }
        .padding(.top, floats ? 8 : 4)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: active?.id) { _, _ in shown = nil; showLoose = false }
        // A project picked up to move: its list gets out of the way.
        .onChange(of: model.projectDrag) { _, dragging in if dragging != nil { shown = nil; showLoose = false } }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { railFrame = $0 }
    }

    /// The O the sessions' rows show, one for all of them.
    private func ring(_ tabs: [TerminalTab]) -> VoiceRing.Mode? {
        switch AppModel.PaneStatus.together(tabs.map { model.status(ofTab: $0) }) {
        case .needsYou: .needsYou
        case .working: .working
        case .finished, .activity: .done
        case .background: .background
        default: tabs.isEmpty ? nil : .quiet
        }
    }

    private func label(_ text: String, active: Bool, ring: VoiceRing.Mode?, hinted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.medium, style: .continuous)
        return Text(text)
            .font(.system(size: 13 * scale, weight: .semibold))
            .foregroundStyle(.look(Look.text))
            .frame(width: 38 * scale, height: 38 * scale)
            .background(shape.fill(.look(hinted ? Look.on : Look.raised)))
            .overlay(shape.strokeBorder(.look(Look.text), lineWidth: 1.5).opacity(active || hinted ? 1 : 0))
            .overlay(alignment: .topLeading) {
                if let ring { RailRing(mode: ring, floats: floats).offset(x: -4 * scale, y: -4 * scale) }
            }
            .contentShape(Rectangle())
    }

    private func tile(_ project: Project, active: Bool) -> some View {
        let hinted = model.activeDropHint == DropHint(windowID: windowID, target: .intoProject(project.id))
        let tabs = model.shownTabs(inProject: project.id, in: windowID)
        let words = "\(project.name), \(tabs.count) session\(tabs.count == 1 ? "" : "s")"
        // Not a Button: a button keeps the mouse to itself while it's down, so the tile could never be
        // dragged to a new place. A tap does what the button did.
        let click = { go(tabs) { shown = shown == project.id ? nil : project.id } }
        return label(Self.initials(project.name), active: active, ring: ring(tabs), hinted: hinted)
        .handCursor()
        .onTapGesture(perform: click)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { click() }
        .onHover { rest(on: project.id.uuidString, $0) }
        .help(hinted ? "Move to \(project.name)" : words)
        .accessibilityLabel(words)
        .popover(isPresented: Binding(get: { shown == project.id }, set: { if !$0, shown == project.id { shown = nil } }),
                 arrowEdge: .trailing) {
            ScrollView(.vertical, showsIndicators: false) {
                ProjectCard(windowID: windowID, project: project,
                            items: (model.window(windowID)?.stripItems(inProject: project.id) ?? []).without([], in: model.window(windowID)),
                            model: model, alwaysOpen: true)
                    .padding(8)
            }
            .frame(width: 290 * scale)
            .frame(maxHeight: 560)
            .background(PopoverWithoutFade(letsClicksThrough: watching))
            .fixedSize(horizontal: false, vertical: true)
            .background(.look(Look.card))
        }
        .stripDrop(windowID, model) { _ in .intoProject(project.id) }
        .contextMenu { ProjectMenu(windowID: windowID, project: project, model: model) }
    }

    private func looseTile(_ items: [StripItem], active: Bool) -> some View {
        let hinted = model.activeDropHint == DropHint(windowID: windowID, target: .intoProject(nil))
        let tabs = items.compactMap { if case .tab(let tab) = $0 { tab } else { nil } }
        let words = "\(tabs.count) session\(tabs.count == 1 ? "" : "s") in no project"
        return Button { go(tabs) { showLoose.toggle() } } label: {
            label("\(tabs.count)", active: active, ring: ring(tabs), hinted: hinted)
        }
        .buttonStyle(.pointer)
        .onHover { rest(on: "loose", $0) }
        .help(hinted ? "Take it out of its project" : words)
        .accessibilityLabel(words)
        .popover(isPresented: $showLoose, arrowEdge: .trailing) {
            ScrollView(.vertical, showsIndicators: false) {
                LooseTabs(windowID: windowID, items: items, model: model).padding(8)
            }
            .frame(width: 290 * scale)
            .frame(maxHeight: 520)
            .background(PopoverWithoutFade(letsClicksThrough: watching))
            .fixedSize(horizontal: false, vertical: true)
            .background(.look(Look.card))
        }
        .stripDrop(windowID, model) { _ in .intoProject(nil) }
    }
}

/// Laid over a project's card or rail tile while a project is dragged: drops it before
/// this one (top half) or after it (bottom half). Only there during a project drag, so it
/// takes the drop wherever the pointer is on the card, over its tabs too.
struct ProjectDropZone: View {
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
    /// A list that opened by itself under the pointer: closing it isn't what a click is for. AppKit's popover
    /// would close and keep the click, and the project under the pointer never heard of it.
    let letsClicksThrough: Bool

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {
        view.letsClicksThrough = letsClicksThrough
        view.setUp()
    }

    final class Finder: NSView {
        var letsClicksThrough = false
        private var kept: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            setUp()
        }

        func setUp() {
            guard let window, class_getInstanceVariable(type(of: window), "_popover") != nil,
                  let popover = window.value(forKey: "popover") as? NSPopover else { return }
            popover.animates = false
            guard letsClicksThrough else { kept = nil; return }
            // SwiftUI makes it transient again as it shows it.
            kept = popover.observe(\.behavior, options: .initial) { popover, _ in
                MainActor.assumeIsolated { if popover.behavior != .applicationDefined { popover.behavior = .applicationDefined } }
            }
        }
    }
}

/// A project's routine runs (Scheduled), one line folded; open, one row per routine, for its latest run, with the
/// earlier ones that are still there under it (still working, or done and not seen yet). Folded, its dot is one for all of them (blue: one is
/// done to look at, and none still works). A routine you hid isn't listed.
struct ScheduledRuns: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let project: UUID?
    let runs: [RoutineRuns]
    let model: AppModel
    @State private var hovering = false
    @AppStorage(SidebarDensity.key) private var compact = false

    var body: some View {
        let open = model.isScheduledOpen(project)
        let status = AppModel.PaneStatus.together(runs.flatMap(\.all).map { model.status(ofTab: $0) })
        VStack(spacing: 0) {
            Button { withAnimation(.snappy(duration: 0.2)) { model.toggleScheduledOpen(project) } } label: {
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.system(size: 12 * scale, weight: .medium))
                        .foregroundStyle(.look(Look.faint))
                        .frame(width: 14 * scale)
                    Text("Scheduled").font(.system(size: 13 * scale)).foregroundStyle(.look(Look.muted))
                    Text("\(runs.count)").font(.system(size: 12 * scale)).foregroundStyle(.look(Look.faint))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11 * scale, weight: .medium))
                        .foregroundStyle(.look(Look.faint))
                        .rotationEffect(.degrees(open ? 0 : -90))
                        .opacity(hovering || !open ? 1 : 0)
                    Spacer(minLength: 4)
                    if !open, status > .idle { StatusDot(status: status) }
                }
                .padding(.horizontal, 8)
                .frame(height: (compact ? 26 : 32) * scale)
                .lookRow(selected: false, hovering: hovering, onWindow: true)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(open ? "Fold the runs of this project’s routines" : "The runs of this project’s routines")
            .contextMenu {
                Button(runs.count == 1 ? "Hide from the Sidebar" : "Hide All \(runs.count) from the Sidebar") { RoutineBook.shared.setHidden(runs.map(\.id), true) }
                Divider()
                Button("Manage Routines…") { model.go(to: .scheduled, in: windowID) }
            }
            .accessibilityLabel("Scheduled, \(runs.count) \(runs.count == 1 ? "routine" : "routines")")
            .accessibilityValue(open ? "Open" : "Folded")
            if open {
                let active = model.place(of: windowID) == nil ? model.window(windowID)?.activeTabID : nil
                ForEach(runs) { routine in
                    let rows = model.rows(of: routine), folded = rows.count < routine.all.count
                    ForEach(rows) { run in
                        let latest = run.id == routine.latest.id
                        SidebarTabRow(windowID: windowID, tab: run, isActive: active == run.id || folded && routine.earlier.contains { $0.id == active },
                                      model: model, runs: latest ? routine : nil, ran: latest || run.displayTitle != routine.latest.displayTitle ? nil : run.ranAt.map(SidebarTabRow.when) ?? run.autoTitle)
                            .padding(.leading, latest ? 0 : 20 * scale)
                            .id(run.id)
                    }
                }
            }
        }
        // Open, a line down its side: the runs belong to Scheduled, not to the sessions above.
        .overlay(alignment: .leading) {
            if open { Rectangle().fill(.look(Look.hairline)).frame(width: 1).padding(.top, (compact ? 26 : 32) * scale).padding(.leading, 1) }
        }
        .padding(.top, 2)
    }
}

/// The session O on a tile of the folded sidebar, in its top-left corner, on a disc of the sidebar's color
/// so it reads over the tile.
struct RailRing: View {
    @Environment(\.interfaceScale) private var scale
    let mode: VoiceRing.Mode
    var floats = false
    /// What it's on, when that's neither the sidebar nor a card.
    var under: NSColor?

    var body: some View {
        VoiceRing(mode: mode)
            .frame(width: StatusDot.side * scale, height: StatusDot.side * scale)
            .padding(2 * scale)
            .background(Circle().fill(.look(under ?? (floats ? Look.card : Look.chrome))))
            .allowsHitTesting(false)
    }
}
