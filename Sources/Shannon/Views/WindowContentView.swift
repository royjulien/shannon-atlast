import SwiftUI
import ShannonCore
import AtlastKit

/// One window: a row at its top (its buttons, the sidebar's, the views, and the web tabs or the address), then the
/// sidebar, and the chat, a page, or both, each on a card with a bar of its own. The right panel, about the chat's
/// project, comes last. What each style moves is in `BrowserVibe`.
struct WindowContentView: View {
    let windowID: UUID
    @Bindable var model: AppModel
    @AppStorage("tabSidebarWidth") private var sidebarWidth: Double = Self.usualSidebar
    @AppStorage("sidebarWidth") private var panelWidth: Double = SidebarPanel.usual
    /// The share of the width the chat has beside a page.
    @AppStorage("chatShare") private var chatShare = StagePanes.usualShare
    /// The whole sidebar, over the rest, in a window too narrow to keep it open.
    @State private var peeking = false
    @State private var size = CGSize(width: 1360, height: 860)

    static let gap: CGFloat = 8
    static let topRow: CGFloat = 48
    static let chromeRow: CGFloat = 46
    static let usualSidebar = 240.0

    private var narrow: Bool { size.width < WindowStage.roomForTwo }
    private var folded: Bool { model.isRail(windowID) || narrow }
    /// Stacked in cards, the tabs and the address share the top row; not in a window this small.
    private var tight: Bool { size.width < 740 }
    private var vibe: BrowserVibe { model.browserVibe }
    private var chrome: Bool { vibe == .chrome }
    /// Between two cards; Chrome-like, a line on a card's own edge does.
    private var gap: CGFloat { chrome ? 0 : Self.gap }

    var body: some View {
        let atlast = model.atlast(windowID)
        layout(atlast)
            .overlay(alignment: .topLeading) { if peeking, narrow, model.tabsOnLeft { peek } }
            .overlay { ElsewhereCard(windowID: windowID, model: model) }
            .overlay(alignment: .top) { ClaudeAccountCard(model: model).padding(.top, 100) }
            .overlay { TourCard(windowID: windowID, model: model) }
            // Under the browser's own sheets: importing from Chrome opens one over it. Away on a page it sent you to,
            // it makes room for it.
            .overlay {
                let shows = model.welcoming == windowID && !Onboarding.shared.away
                ZStack { if shows { Welcome(windowID: windowID, model: model).transition(.opacity) } }
                    .animation(.easeOut(duration: 0.22), value: shows)
            }
            .overlay { atlast.layers }
            .overlay { if let pane = model.sessionCard, model.layout.location(ofPane: pane)?.windowID == windowID { SessionCard(paneID: pane, model: model) } }
            .overlay { if model.searching == windowID { SearchPalette(windowID: windowID, model: model) } }
            .overlay { if model.editingProject?.windowID == windowID, let id = model.editingProject?.id { ProjectDialog(projectID: id, model: model) } }
            .overlay { if let e = RoutineBook.shared.editing, e.windowID == windowID { RoutineDialog(routine: e.routine, model: model).id(e.routine.id) } }
            .overlay { if let importing = model.importing, importing.windowID == windowID { importDialog(importing.candidates) } }
            .overlay { PopLayer() }
            .overlay { DialogLayer() }
            .overlay {
                // The motion is here and not where the change is made: that comes from a timer, and SwiftUI can miss
                // a change made inside `withAnimation` from there. The window would stay behind this for good.
                ZStack { if model.launching { LaunchSplash(windowID: windowID, model: model).transition(.opacity) } }
                    .animation(.easeOut(duration: 0.5), value: model.launching)
            }
            .background(Color(Theme.chrome))
            .ignoresSafeArea()
            .frame(minWidth: 560, minHeight: 420)
            .onAppear { Onboarding.shared.begin(in: windowID, model) }
            // The first steps sent you to a page: it has the window to itself until they're back.
            .onChange(of: Onboarding.shared.away) { _, away in if model.welcoming == windowID { model.pick(away ? .web : .chat, in: windowID) } }
            // Another session picked (⌘2, the next one): the card about the one before goes with it.
            .onChange(of: model.window(windowID)?.activeTabID) { _, _ in
                if let pane = model.sessionCard, model.layout.location(ofPane: pane)?.windowID == windowID, model.window(windowID)?.activeTab?.paneIDs.contains(pane) != true { model.sessionCard = nil }
            }
            // A panel over all of a small window makes way for what you turn to: a session, a page, another view.
            .onChange(of: Shown(tab: model.window(windowID)?.activeTabID, pane: model.window(windowID)?.activeTab?.focusedPaneID, view: model.view(of: windowID), side: model.stage(windowID).side, page: atlast.shownTab?.id)) { _, _ in
                model.panelGivesWay(in: windowID)
            }
            // Picking a web tab brings up the chat it's kept with.
            .onChange(of: atlast.shownTab?.id) { _, _ in model.followLink(ofPageIn: windowID) }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { new in
                size = new
                model.resized(windowID, width: new.width)
                if new.width >= WindowStage.roomForTwo { peeking = false }
            }
            .tint(Color(Theme.accent))
    }

    private struct Shown: Equatable { var tab, pane: UUID?; var view: WindowStage.View; var side: WindowStage.Side; var page: UUID? }

    private func importDialog(_ candidates: [ImportCandidate]) -> some View {
        ZStack {
            Color.look(Look.dim).contentShape(.rect).onTapGesture {}.background(EscapeKey { model.importing = nil })
            ImportSheet(candidates: candidates, onImport: { chosen in
                model.importing = nil
                TerminalAppImport.perform(chosen, into: windowID, model: model) { report in
                    guard !report.failed.isEmpty else { return }
                    Task { await Dialogs.shared.tell("\(report.tabs) brought over, with some problems", report.failed.joined(separator: "\n"), in: model.nsWindow(windowID)) }
                }
            }, onCancel: { model.importing = nil })
        }
        .ignoresSafeArea()
    }

    // MARK: How the window is divided

    /// Where the right panel goes: beside the rest, over it where there's no room beside, or, in a small window, in
    /// its place with a way back.
    enum PanelPlace { case none, beside, over, whole }

    /// Worked out once, for the top row as for what's under it.
    private struct Room {
        /// Where the chat and the page begin, and their width together.
        var start: CGFloat
        var width: CGFloat
        var panel: PanelPlace
        var panelWidth: CGFloat
        /// A page on its own, edge to edge, with the sidebar and the panel over it (Safari-like).
        var under: Bool
    }

    /// A private page on show: nothing of your projects beside it. In a chat alone, the window is as ever.
    private var secret: Bool { model.stage(windowID).showsPage && model.atlast(windowID).isPrivate }

    private var room: Room {
        let stage = model.stage(windowID), under = vibe == .safariFull && stage.view == .web && stage.place == nil
        let start = model.tabsOnLeft ? (folded ? ProjectRail.width : sidebarWidth) + gap : gap
        let whole = size.width - start - gap
        let wanted = SidebarPanel.width(panelWidth)
        let least: CGFloat = switch stage.view { case .chat: 420; case .both: StagePanes.leastChat + StagePanes.seam(vibe) + StagePanes.leastPage; case .stack, .web: 480 }
        let open = model.isSidebarOpen(windowID) && stage.place == nil && !secret
        let panel: PanelPlace = !open ? .none : narrow ? .whole : whole - wanted - gap >= least ? .beside : .over
        return Room(start: start, width: whole - (panel == .beside ? wanted + gap : 0), panel: panel, panelWidth: wanted, under: under)
    }

    private func layout(_ atlast: AtlastWindow) -> some View {
        let room = room, place = model.place(of: windowID)
        let band = chrome ? WindowChrome.bandHeight + Self.chromeRow : Self.topRow
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                if chrome {
                    // The window's own band is the tabs'.
                    atlast.tabs(.chrome).zoomable("tabs", model, upTo: 1.15)
                        .padding(.leading, WindowChrome.buttonsEnd + 16).padding(.trailing, 10)
                        .frame(height: WindowChrome.bandHeight)
                        .background(TitleBarArea())
                    chromeRow(atlast, room)
                } else {
                    topRow(atlast, room)
                }
                ZStack(alignment: .topLeading) {
                    panes(atlast, room).covered(by: place)
                    if let place { placeCard(place, start: room.start) }
                }
            }
            if model.tabsOnLeft {
                TabSidebar(windowID: windowID, model: model, folded: folded, canWiden: !narrow, over: room.under ? .page : nil, gap: gap, open: open, fold: fold)
                    .zoomable("sidebar", model)
                    .padding(.top, band + (chrome ? 4 : 0))
                    .padding(room.under ? .leading : [], Self.gap)
                    .padding(room.under ? [.top] : [], 4)
                    .padding(room.under ? .bottom : [], Self.gap)
            }
        }
    }

    // MARK: The top row

    /// The window's buttons, the sidebar's, the views; then, by what shows and in which style, the web tabs, the
    /// address, or in a chat what the browser is up to; and the right panel's button, past a line.
    private func topRow(_ atlast: AtlastWindow, _ room: Room) -> some View {
        let stage = model.stage(windowID), page = stage.showsPage && stage.place == nil
        let tabsOverPage = page && vibe == .safari && stage.view == .both
        return HStack(spacing: Self.gap) {
            // The window's buttons are the Mac's own, over this.
            Color.clear.frame(width: (model.tabsOnLeft ? topStart : WindowChrome.buttonsEnd + 14) - Self.gap)
                .overlay(alignment: .trailing) { if model.tabsOnLeft { foldButton.padding(.trailing, folded ? 0 : Self.gap) } }
            views(stage, box: Look.raised)
            if page, atlast.isPrivate { atlast.privateLabel }
            if page, vibe == .safari, stage.view != .both {
                atlast.tabs(.cards).zoomable("tabs", model, upTo: 1.15).frame(maxWidth: .infinity)
            }
            if page, vibe == .safariFull || (stage.view == .stack && !tight) {
                atlast.addressBar(vibe == .safariFull ? .safari : .cards).frame(minWidth: 260, maxWidth: .infinity)
            }
            if !page || tabsOverPage { Spacer(minLength: 0) }
            if !page { atlast.folded(tabs: true) { openWeb() } }
            panelButton(room, inset: 4)
        }
        .padding(.trailing, 10)
        .frame(height: Self.topRow)
        // Beside a chat, the tabs are over their page: from its left edge to its right one.
        .overlay(alignment: .topLeading) {
            if tabsOverPage {
                let seam = StagePanes.seam(vibe), start = room.start + StagePanes.chatWidth(in: room.width, share: chatShare, seam: seam) + seam
                atlast.tabs(.cards).zoomable("tabs", model, upTo: 1.15)
                    .padding(.leading, start)
                    .padding(.trailing, max(size.width - room.start - room.width, 58))
                    .frame(height: Self.topRow)
            }
        }
        .background(TitleBarArea())
        .overlay(alignment: .bottom) { if page, atlast.isPrivate { PrivateLine() } }
        .animation(.snappy(duration: 0.25), value: room.panel)
    }

    /// Where the views begin: over the chat and the page, past the sidebar.
    private var topStart: CGFloat { folded ? WindowChrome.buttonsEnd + 14 + Look.target + Self.gap : max(sidebarWidth + Self.gap, 120) }

    /// Chrome-like: the one bar under the tabs, with the address whatever shows.
    private func chromeRow(_ atlast: AtlastWindow, _ room: Room) -> some View {
        let stage = model.stage(windowID)
        return HStack(spacing: Self.gap) {
            if model.tabsOnLeft { foldButton }
            views(stage, box: Look.well)
            if stage.place == nil, atlast.isPrivate { atlast.privateLabel }
            if stage.place == nil { atlast.addressBar(.chrome) } else { Spacer(minLength: 0); atlast.folded(tabs: false) {} }
            panelButton(room, inset: 9)
        }
        .padding(.horizontal, 9)
        .frame(height: Self.chromeRow)
        .background(.look(Look.bar))
        .overlay(alignment: .bottom) { if stage.place == nil, atlast.isPrivate { PrivateLine() } }
    }

    private var foldButton: some View {
        LookIcon("sidebar.left", narrow ? (peeking ? "Close the sidebar" : "Open the sidebar") : folded ? "Open the sidebar" : "Fold the sidebar", size: 15) {
            if narrow { withAnimation(.snappy(duration: 0.2)) { peeking.toggle() } } else if folded { open() } else { fold() }
        }
    }

    private func views(_ stage: WindowStage, box: NSColor) -> some View {
        HStack(spacing: 4) {
            // Stacked in cards, the tabs and the address share the row with it.
            ViewSwitch(stage: stage, box: box, iconsOnly: size.width < (vibe == .safari && stage.view == .stack ? 900 : 700)) { view in
                withAnimation(.snappy(duration: 0.2)) { model.pick(view, in: windowID) }
            }
            // The chat you put away on pages: back with a click.
            if stage.view == .web, stage.place == nil, model.pageChat == .hidden {
                LookIcon("bubble.left", "Show the chat on this page", keys: "⌘J") { withAnimation(.snappy(duration: 0.2)) { model.toggleChat(in: windowID) } }
            }
        }
    }

    /// The right panel's own button. It isn't the browser's, so a line sets it apart; open, it sits over its panel.
    @ViewBuilder private func panelButton(_ room: Room, inset: CGFloat) -> some View {
        let stage = model.stage(windowID), open = room.panel != .none
        HStack(spacing: 8) {
            if stage.place == nil, !secret {
                if !open || room.panel == .whole { Rectangle().fill(.look(Look.fieldEdge)).frame(width: 1, height: 16).padding(.leading, 2) }
                let project = model.panelProject(in: windowID)
                LookIcon("sidebar.right", open ? "Close the project’s files" : "Files and changes" + (project.map { " in \($0)" } ?? ""), keys: "⌃⌘S", size: 15, lit: open) {
                    withAnimation(.snappy(duration: 0.25)) { model.toggleSidebar(windowID) }
                }
            }
            // At the foot of the sidebar when there is one.
            if !model.tabsOnLeft {
                ElsewhereTile(windowID: windowID, model: model, box: Look.target)
                StarTile(box: Look.target)
                UpdateTile(box: Look.target)
                LookIcon("sliders", "Settings", keys: "⌘,", size: 15) { SettingsPanel.shared.toggle(windowID: windowID, model: model) }
            }
        }
        .frame(width: room.panel == .beside || room.panel == .over ? room.panelWidth - inset : nil, alignment: .trailing)
    }

    private func openWeb() { withAnimation(.snappy(duration: 0.2)) { model.showPage(in: windowID) } }

    // MARK: Under it

    private func panes(_ atlast: AtlastWindow, _ room: Room) -> some View {
        let panel = room.panel, beside = panel == .beside
        // Edge to edge, the page runs on under the sidebar and the panel, which float on it.
        let edge: CGFloat = room.under ? 0 : gap, taken = room.panelWidth + (room.under ? Self.gap : gap)
        return StagePanes(windowID: windowID, model: model, share: $chatShare, vibe: vibe, tight: tight, alone: model.view(of: windowID) == .web,
                          reach: room.under ? EdgeInsets(top: 0, leading: model.tabsOnLeft ? room.start : 0, bottom: 0, trailing: beside ? taken : 0) : .init(),
                          underPanel: panel == .over ? room.panelWidth : 0, covered: panel == .whole)
            .padding(.trailing, beside ? taken : 0)
            .overlay(alignment: .trailing) {
                if panel != .none {
                    SidebarPanel(windowID: windowID, model: model, radius: chrome ? 0 : Look.medium, whole: panel == .whole, floats: panel == .over || room.under)
                        .padding(.top, room.under ? 4 : 0)
                        .padding(room.under ? [.trailing, .bottom] : [], Self.gap)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    // Closed, the window's edge pulls it out.
                    EdgeResizer(drag: { if $0 < -24 { model.setSidebar(windowID, open: true) } },
                                toggle: { model.setSidebar(windowID, open: true) }, help: "Drag or double-click to open the right panel")
                        .offset(x: EdgeResizer.grab)
                }
            }
            .padding(.leading, room.under && !model.tabsOnLeft ? 0 : room.start)
            .padding([.trailing, .bottom], edge)
            .animation(.snappy(duration: 0.25), value: panel)
    }

    /// Library, Scheduled and the like, as a card where the chat and the page were.
    private func placeCard(_ place: WindowStage.Place, start: CGFloat) -> some View {
        PlaceView(windowID: windowID, place: place, model: model)
            .clipShape(.rect(cornerRadius: chrome ? 0 : Look.medium, style: .continuous))
            .overlay(alignment: .leading) { if chrome { Rectangle().fill(.look(Look.hairline)).frame(width: 1) } }
            .padding(.leading, start)
            .padding([.trailing, .bottom], gap)
            .transition(.opacity)
    }

    // MARK: The sidebar

    private func open() { withAnimation(.snappy(duration: 0.2)) { if narrow { peeking = true } else { model.setRail(windowID, false) } } }
    private func fold() { withAnimation(.snappy(duration: 0.2)) { model.setRail(windowID, true) } }
    private func closePeek() { withAnimation(.snappy(duration: 0.2)) { peeking = false } }

    /// In a window too narrow to keep it open: over the rest, until you pick something.
    private var peek: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.35).contentShape(.rect).onTapGesture(perform: closePeek)
                .accessibilityHidden(true)
                .background(EscapeKey(closePeek))
            TabSidebar(windowID: windowID, model: model, folded: false, canWiden: false, over: .window, gap: 0, open: {}, fold: closePeek)
                .zoomable("sidebar", model)
                .padding(.leading, Self.gap).padding(.bottom, Self.gap)
                .padding(.top, (chrome ? WindowChrome.bandHeight + Self.chromeRow : Self.topRow) + 4)
                .transition(.move(edge: .leading).combined(with: .opacity))
        }
        .onChange(of: model.window(windowID)?.activeTabID) { closePeek() }
        .onChange(of: model.place(of: windowID)) { closePeek() }
        .onChange(of: model.searching) { closePeek() }
    }
}

/// Under the top row of a private window, dashed like the private circle.
private struct PrivateLine: View {
    var body: some View {
        GeometryReader { g in
            Path { $0.move(to: CGPoint(x: 0, y: 0.5)); $0.addLine(to: CGPoint(x: g.size.width, y: 0.5)) }
                .stroke(.look(Look.fieldEdge), style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
        }
        .frame(height: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Out of sight, out of reach and out of VoiceOver while a place covers it, but kept: nothing reloads.
    func covered(by place: WindowStage.Place?) -> some View {
        opacity(place == nil ? 1 : 0)
            .allowsHitTesting(place == nil)
            .accessibilityHidden(place != nil)
    }
}

/// A window whose last session was closed: it stays, with its pages, ready for the next one.
struct NoSessions: View {
    let windowID: UUID
    let model: AppModel

    var body: some View {
        LookEmpty("No sessions in this window", "Start one to talk to Claude here. Your web tabs are still open.") {
            VoiceRing(mode: .quiet).frame(width: 64, height: 64)
        } action: {
            Button("New session") { model.newSession(in: windowID) }.buttonStyle(.look(.main)).help("New session (⇧⌘N)")
        }
        .background(Color(Theme.terminal))
    }
}

/// Chat, side by side, stacked, or web: what the window shows. In a place (Library…), none of them, and each the way out.
struct ViewSwitch: View {
    let stage: WindowStage
    let box: NSColor
    let iconsOnly: Bool
    let pick: (WindowStage.View) -> Void

    var body: some View {
        LookSwitch(stage.offered.map(Self.item), on: stage.place == nil ? stage.view : nil, box: box, iconsOnly: iconsOnly, pick: pick)
            .landmark(.views)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("View")
    }

    private static func item(_ view: WindowStage.View) -> LookSwitch<WindowStage.View>.Item {
        switch view {
        case .chat: .init(.chat, "Chat", symbol: "bubble.left", help: "Only the chat (⌃⌘1). ⌘\\ goes back to the view before")
        case .both: .init(.both, "Side by side", symbol: "rectangle.split.2x1", help: "The chat beside the page (⌃⌘2). ⌘\\ goes back to the view before")
        case .stack: .init(.stack, "Stacked", symbol: "rectangle.on.rectangle", help: "The chat and the page as two cards, the one you're using on top: rest the pointer on the other's edge to bring it up (⌃⌘3). ⌘\\ goes back to the view before")
        case .web: .init(.web, "Web", symbol: "globe", help: "Only the page (⌃⌘4). ⌘\\ goes back to the view before")
        }
    }
}

/// What floats over the page, or is over it, kept clear of the Web Inspector docked beside it. The room is read
/// here alone, so a change to it redraws only this: read by the page's own view, each change moved the page again,
/// which changed the room again, without end.
struct ClearOfInspector<Content: View>: View {
    let atlast: AtlastWindow
    /// Over the page rather than on it: only what's beside it counts.
    var above = false
    @ViewBuilder let content: Content

    var body: some View {
        let room = atlast.inspectorRoom
        if above {
            // A page squeezed narrower than its bar cuts the bar, rather than being pushed wide by it.
            content.frame(minWidth: 0, maxWidth: .infinity)
                .clipShape(Rectangle().inset(by: room.leading + room.trailing > 0 ? 0 : -4000))
                .padding(.leading, room.leading).padding(.trailing, room.trailing)
        } else {
            content.padding(.leading, room.leading).padding(.trailing, room.trailing).padding(.bottom, room.bottom)
        }
    }
}

/// The Web Inspector docked beside the page, as one more card: the window's ground between the two, round corners,
/// and, where the page has a bar, one with its name and the way out. WebKit lays the two out itself; this draws over them.
struct InspectorCard: View {
    let atlast: AtlastWindow
    /// The height of the bar over the page, or none.
    let bar: CGFloat
    let radius: CGFloat

    var body: some View {
        let room = atlast.inspectorRoom
        if room != .init() {
            InspectorGap(room: room, radius: radius).fill(.look(Look.chrome), style: .init(eoFill: true)).allowsHitTesting(false)
            if bar > 0, room.leading + room.trailing > 0 {
                HStack(spacing: 8) {
                    Text("Inspector").font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Spacer(minLength: 0)
                    LookIcon("xmark", "Close the inspector", keys: "⌥⌘I", size: 13) { atlast.inspect(.toggle) }
                }
                .padding(.leading, 14).padding(.trailing, 6)
                .frame(width: max(room.leading + room.trailing - WebInspector.gap, 1), height: bar)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: room.trailing > 0 ? .topTrailing : .topLeading)
            }
        }
    }
}

/// The gap between the page and its inspector, with the corners the two turn to each other cut round: the outer ones
/// are the card's own.
private struct InspectorGap: Shape {
    let room: EdgeInsets
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let gap = WebInspector.gap, r = radius, wide = gap + 2 * r
        var path = Path()
        func cut(_ card: CGRect, _ corners: RectangleCornerRadii) { path.addPath(Path(roundedRect: card, cornerRadii: corners, style: .continuous)) }
        if room.bottom > 0 {
            let top = rect.maxY - room.bottom - r
            path.addRect(CGRect(x: rect.minX, y: top, width: rect.width, height: wide))
            cut(CGRect(x: rect.minX, y: top, width: rect.width, height: r), .init(bottomLeading: r, bottomTrailing: r))
            cut(CGRect(x: rect.minX, y: top + wide - r, width: rect.width, height: r), .init(topLeading: r, topTrailing: r))
        } else {
            let left = room.trailing > 0 ? rect.maxX - room.trailing - r : rect.minX + room.leading - gap - r
            path.addRect(CGRect(x: left, y: rect.minY, width: wide, height: rect.height))
            cut(CGRect(x: left, y: rect.minY, width: r, height: rect.height), .init(bottomTrailing: r, topTrailing: r))
            cut(CGRect(x: left + wide - r, y: rect.minY, width: r, height: rect.height), .init(topLeading: r, bottomLeading: r))
        }
        return path
    }
}

/// A page, and the chat where you want it when the page has the window to itself: floating on it, below it,
/// or away (⌘J, Settings, or a right-click on the message field). Below, the edge between them pulls the whole
/// conversation up.
struct PageWithChat<Page: View>: View {
    let windowID: UUID
    @Bindable var model: AppModel
    /// The page has the window to itself; beside the chat there's nothing to add to it.
    let alone: Bool
    let corners: RectangleCornerRadii
    /// How far the page's card runs on past its frame, under the sidebar and the panel (Safari-like).
    let reach: EdgeInsets
    @ViewBuilder let page: (RectangleCornerRadii) -> Page
    @State private var dragStart: Double?
    @State private var room: CGFloat = 800

    private static var smallest: Double { 190 }

    var body: some View {
        let atlast = model.atlast(windowID)
        let pane = model.seamlessPane(windowID)
        let open = model.pageChatHeight > 0 && pane != nil
        let below = alone && model.pageChat == .below
        VStack(spacing: 0) {
            // Always the same view, whatever the chat does, so the page never reloads.
            page(below ? .init(topLeading: corners.topLeading, topTrailing: corners.topTrailing) : corners).overlay(alignment: .bottom) {
                ClearOfInspector(atlast: atlast) {
                    VStack(spacing: 8) {
                        // Watching Claude at work: what it does, and the way back to your page.
                        if atlast.showsPagePill, !model.cardSpeaksForPage(in: windowID, place: !alone ? .shared : model.pageChat == .hidden ? .alone : .page) { atlast.pagePill.padding(.bottom, alone && model.pageChat == .floating ? 0 : 16) }
                        if alone, model.pageChat == .floating { PageChat(windowID: windowID, model: model) }
                        if !alone || model.pageChat == .hidden {
                            AttentionLine(windowID: windowID, model: model, place: alone ? .alone : .shared).frame(maxWidth: 620).padding(.horizontal, 16).padding(.bottom, 16)
                        }
                    }
                }
            }
            if below {
                // One view whichever it holds, so the edge keeps the drag that swaps them.
                ZStack {
                    if open, let pane {
                        ReaderView(paneID: pane, model: model, onPage: true)
                            .id(pane)
                            .frame(height: min(model.pageChatHeight, room - 160))
                            .clipped()
                    } else {
                        PageChat(windowID: windowID, model: model, below: true)
                    }
                }
                .frame(maxWidth: .infinity)
                .background {
                    UnevenRoundedRectangle(bottomLeadingRadius: corners.bottomLeading, bottomTrailingRadius: corners.bottomTrailing, style: .continuous)
                        .fill(Color(Theme.terminal))
                        .overlay(alignment: .top) { Rectangle().fill(Color(Theme.hairline)).frame(height: 1) }
                        .padding(.leading, -reach.leading).padding(.trailing, -reach.trailing)
                }
                .overlay(alignment: .top) {
                    EdgeResizer(axis: .vertical, drag: resize, ended: { dragStart = nil }, toggle: toggle,
                                help: "Drag up for the conversation, down for just the message field")
                        .offset(y: -EdgeResizer.grab / 2)
                }
                .zIndex(1)
                .transition(.move(edge: .bottom))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
    }

    private func resize(_ dy: CGFloat) {
        let start = dragStart ?? (model.pageChatHeight > 0 ? model.pageChatHeight : 60)
        dragStart = start
        let wanted = start - dy
        model.pageChatHeight = wanted < Self.smallest * 0.7 ? 0 : min(max(Self.smallest, wanted), room - 160)
    }

    private func toggle() {
        withAnimation(.snappy(duration: 0.2)) { model.pageChatHeight = model.pageChatHeight > 0 ? 0 : min(380, room / 2) }
    }
}

/// Offered after a restart when Claude Code, or a tmux session, was running in this session.
struct ResumeBar: View {
    let recovery: TabRecovery
    /// What the button types, shown as its tooltip.
    let command: String
    let resume: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: recovery.agent == nil ? "square.stack.3d.up" : "arrow.counterclockwise")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.look(Look.muted))
            Text(message)
                .font(Look.body)
                .foregroundStyle(.look(Look.text))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Button("Not now", action: dismiss).buttonStyle(.look(.plain, height: 28))
            Button(buttonTitle, action: resume)
                .buttonStyle(.look(.main, height: 28))
                .help(command)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
    }

    private func quoted(_ s: String?) -> String { s.map { "“\($0)”" } ?? "" }

    private var name: String { (recovery.agent?.ai ?? .claude).name }
    private var claude: String { "\(name) session \(quoted(recovery.agent?.title))" }

    private var message: String {
        switch recovery {
        case .resume(let agent) where agent.startsAfresh:
            agent.ended == true ? "\(name) stopped, before you’d said anything to it." : "\(name) was running here, before you’d said anything to it."
        case .resume(let agent) where agent.ended == true:
            agent.title.map { "\(name) stopped. “\($0)” is saved." } ?? "\(name) stopped. Your conversation is saved."
        case .resume:
            "\(claude) was running here."
        case .reattach(let t, let agent):
            agent == nil ? "tmux session \(quoted(t.session)) is still running."
                : "tmux session \(quoted(t.session)) is still running, with the \(claude) inside."
        case .recreate(let t, let agent):
            agent == nil ? "tmux session \(quoted(t.session)) was attached here and has ended."
                : "\(claude) was running here in tmux \(quoted(t.session)), which has ended."
        }
    }

    private var buttonTitle: String {
        switch recovery {
        case .resume(let agent): agent.startsAfresh ? "Start \(name)" : agent.ended == true ? "Continue" : "Resume"
        case .reattach: "Reattach"
        case .recreate(_, let agent): agent == nil ? "Recreate" : "Resume in tmux"
        }
    }
}

extension View {
    /// Drawn at its region's size (`AppModel.interfaceScales`: the sidebar and the tabs each have their own),
    /// and telling the model when the pointer is over it, so ⌘+ and ⌘− there size it alone, as they zoom a page
    /// or Chat with the pointer over those.
    func zoomable(_ region: String, _ model: AppModel, upTo most: CGFloat = .infinity) -> some View {
        environment(\.interfaceScale, min(model.interfaceScale(region), most))
            .onHover { inside in
                if inside { model.pointerOver.insert(region); model.pointerRegion = region } else { model.pointerOver.remove(region) }
            }
    }
}
