import SwiftUI
import ShannonCore
import AtlastKit

/// One window: the sidebar, and beside it the toolbar, the web tabs, and the chat, a page, or both.
struct WindowContentView: View {
    let windowID: UUID
    @Bindable var model: AppModel
    @AppStorage("tabSidebarWidth") private var sidebarWidth: Double = 264
    /// The whole sidebar, over the rest, in a window too narrow to keep it open.
    @State private var peeking = false
    @State private var size = CGSize(width: 1360, height: 860)
    /// The share of the width the chat has beside a page.
    @AppStorage("chatShare") private var chatShare = Self.usualShare

    static let gap: CGFloat = 8
    static let usualShare = 0.425
    static let toolbarRow: CGFloat = 40
    static let tabsRow: CGFloat = 36

    private var narrow: Bool { size.width < WindowStage.roomForTwo }
    private var room: ToolbarRoom { size.width < 700 ? .small : narrow ? .medium : .wide }
    private var folded: Bool { model.isRail(windowID) || narrow }
    private var chrome: Bool { model.browserVibe == .chrome }

    var body: some View {
        let atlast = model.atlast(windowID)
        ZStack(alignment: .topLeading) {
            if chrome { chromeLayout(atlast) } else { layout(atlast) }
            if peeking, narrow, model.tabsOnLeft { peek }
        }
        .overlay(alignment: .top) { ClaudeAccountCard(windowID: windowID).padding(.top, 100) }
        // Under the browser's own sheets: importing from Chrome opens one over it.
        .overlay { if model.welcoming == windowID { Welcome(windowID: windowID, model: model).transition(.opacity) } }
        .overlay { atlast.layers }
        .overlay { if model.searching == windowID { SearchPalette(windowID: windowID, model: model) } }
        .overlay { if model.editingProject?.windowID == windowID, let id = model.editingProject?.id { ProjectDialog(projectID: id, model: model) } }
        .overlay { if let e = RoutineBook.shared.editing, e.windowID == windowID { RoutineDialog(routine: e.routine, model: model).id(e.routine.id) } }
        .overlay { if let importing = model.importing, importing.windowID == windowID { importDialog(importing.candidates) } }
        .overlay { DialogLayer() }
        .overlay { if model.launching { LaunchSplash(windowID: windowID, model: model).transition(.opacity) } }
        .background(Color(Theme.chrome))
        .ignoresSafeArea()
        .frame(minWidth: 560, minHeight: 420)
        // Picking a web tab brings up the chat it's kept with.
        .onChange(of: atlast.shownTab?.id) { _, _ in model.followLink(ofPageIn: windowID) }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { new in
            size = new
            model.resized(windowID, width: new.width)
            if new.width >= WindowStage.roomForTwo { peeking = false }
        }
        .tint(Color(Theme.accent))
    }

    private func importDialog(_ candidates: [ImportCandidate]) -> some View {
        ZStack {
            Color.black.opacity(0.45).contentShape(.rect).onTapGesture {}.background(EscapeKey { model.importing = nil })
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

    // MARK: The sidebar beside everything

    private func layout(_ atlast: AtlastWindow) -> some View {
        let side = model.tabsOnLeft ? Self.gap * 2 + (folded ? ProjectRail.width : sidebarWidth) : Self.gap
        let page = model.stage(windowID).showsPage
        // In Safari's full style a page on its own fills the window and runs on under the sidebar.
        let full = model.browserVibe == .safariFull && model.view(of: windowID) == .web
        let place = model.place(of: windowID)
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 6) {
                toolbar(atlast)
                    .frame(height: Self.toolbarRow)
                    .padding(.leading, model.tabsOnLeft ? side : 84)
                    .padding(.trailing, Self.gap)
                if page {
                    atlast.tabStrip.frame(height: Self.tabsRow * model.interfaceScale)
                        .zoomable("tabs", model)
                        .padding(.leading, side).padding(.trailing, Self.gap)
                }
                panes(atlast, radius: full ? 0 : Look.medium, reach: full && model.tabsOnLeft ? side : 0)
                    .padding(.leading, full && !model.tabsOnLeft ? 0 : side)
                    .padding(.trailing, full ? 0 : Self.gap)
                    .padding(.bottom, full ? 0 : Self.gap)
            }
            .padding(.top, Self.gap)
            .background(alignment: .top) { TitleBarArea().frame(height: Self.gap + Self.toolbarRow) }
            .covered(by: place)
            if let place {
                placeCard(place)
                    .padding(.leading, model.tabsOnLeft ? side : Self.gap)
                    .padding([.top, .trailing, .bottom], Self.gap)
            }
            if model.tabsOnLeft {
                TabSidebar(windowID: windowID, model: model, folded: folded, canWiden: !narrow, holdsWindowButtons: true, gap: Self.gap,
                           open: open, fold: fold)
                    .zoomable("sidebar", model)
                    .padding(Self.gap)
            }
        }
    }

    // MARK: Chrome's way: the web tabs along the top

    private func chromeLayout(_ atlast: AtlastWindow) -> some View {
        let place = model.place(of: windowID)
        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                TitleBarArea()
                // Always there, as in Chrome: the band is there anyway, and picking a tab brings its page up.
                // Chrome's band keeps its height (the window's buttons sit in it): its tabs grow only as far as it holds.
                atlast.chromeTabStrip.zoomable("tabs", model, upTo: 1.15).padding(.leading, 74).padding(.trailing, 8).covered(by: place)
            }
            .frame(height: WindowChrome.bandHeight)
            .background(AtlastWindow.chromeFrame)
            .zIndex(1)
            toolbar(atlast)
                .padding(.horizontal, Self.gap)
                .frame(height: 46)
                .covered(by: place)
                .background(AtlastWindow.chromeToolbarColor)
                .overlay(alignment: .bottom) { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
            HStack(spacing: 0) {
                if model.tabsOnLeft {
                    TabSidebar(windowID: windowID, model: model, folded: folded, canWiden: !narrow, open: open, fold: fold)
                        .zoomable("sidebar", model)
                        .zIndex(1) // its edge is dragged over the page's
                        .overlay(alignment: .trailing) { Rectangle().fill(.look(Look.hairline)).frame(width: 1) }
                }
                ZStack {
                    panes(atlast, radius: 0, reach: 0).covered(by: place)
                    if let place { PlaceView(windowID: windowID, place: place, model: model).transition(.opacity) }
                }
            }
        }
    }

    /// Library, Scheduled and the like, as a card where the chat and the page were.
    private func placeCard(_ place: WindowStage.Place) -> some View {
        PlaceView(windowID: windowID, place: place, model: model)
            .clipShape(.rect(cornerRadius: Look.medium, style: .continuous))
            // Its top edge still moves the window, as the toolbar it covers did.
            .overlay(alignment: .top) { TitleBarArea().frame(height: 22) }
            .transition(.opacity)
    }

    private func open() { if narrow { withAnimation(.snappy(duration: 0.2)) { peeking = true } } else { withAnimation(.snappy(duration: 0.2)) { model.setRail(windowID, false) } } }
    private func fold() { withAnimation(.snappy(duration: 0.2)) { model.setRail(windowID, true) } }

    private var peek: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.25).contentShape(.rect).onTapGesture { withAnimation(.snappy(duration: 0.2)) { peeking = false } }
                .accessibilityHidden(true)
                .background(EscapeKey { withAnimation(.snappy(duration: 0.2)) { peeking = false } })
            TabSidebar(windowID: windowID, model: model, folded: false, canWiden: false, holdsWindowButtons: !chrome, gap: 0,
                       open: {}, fold: { withAnimation(.snappy(duration: 0.2)) { peeking = false } })
                .zoomable("sidebar", model)
                .shadow(color: .black.opacity(0.35), radius: 24, x: 6)
                .padding(chrome ? 0 : Self.gap)
                .padding(.top, chrome ? WindowChrome.bandHeight : 0)
                .transition(.move(edge: .leading))
        }
        .onChange(of: model.window(windowID)?.activeTabID) { withAnimation(.snappy(duration: 0.2)) { peeking = false } }
    }

    // MARK: The toolbar

    /// It follows the view: what acts on a page is only there with a page.
    private func toolbar(_ atlast: AtlastWindow) -> some View {
        let stage = model.stage(windowID)
        return HStack(spacing: 10) {
            ViewSwitch(stage: stage, iconsOnly: room == .small) { view in
                withAnimation(.snappy(duration: 0.2)) { model.pick(view, in: windowID) }
            }
            if room != .small || !stage.showsPage { atlast.profilePill(short: room == .small) }
            if stage.showsPage { atlast.pageTools(room) } else { Spacer(minLength: 0) }
            HStack(spacing: 0) {
                if stage.view == .web, model.pageChat == .hidden {
                    LookIcon("bubble.left", "Show chat", keys: "⌘J") { withAnimation(.snappy(duration: 0.2)) { model.toggleChat(in: windowID) } }
                }
                LookIcon("sidebar.right", model.isSidebarOpen(windowID) ? "Hide right panel" : "Right panel: clipboard and commands", keys: "⌃⌘S",
                         tint: model.isSidebarOpen(windowID) ? Look.done : nil) {
                    withAnimation(.snappy(duration: 0.25)) { model.toggleSidebar(windowID) }
                }
                // It's at the foot of the sidebar when there is one.
                if !model.tabsOnLeft { LookIcon("gearshape", "Settings", keys: "⌘,") { SettingsPanel.shared.toggle(windowID: windowID, model: model) } }
            }
        }
    }

    // MARK: The chat and the page

    /// Too little room beside the rest: the panel goes over it.
    private var panelFloats: Bool { size.width < 1240 }

    private func panes(_ atlast: AtlastWindow, radius: CGFloat, reach: CGFloat) -> some View {
        let panel = model.isSidebarOpen(windowID)
        return HStack(spacing: Self.gap) {
            StagePanes(windowID: windowID, model: model, share: $chatShare, gap: chrome ? 1 : Self.gap, radius: radius) {
                chatColumn(radius: chrome ? 0 : Look.medium)
            } page: {
                atlast.page(radius: radius, reach: reach)
            }
            if panel, !panelFloats {
                SidebarPanel(windowID: windowID, model: model, radius: chrome ? 0 : Look.medium)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlay(alignment: .trailing) {
            if panel, panelFloats {
                SidebarPanel(windowID: windowID, model: model, radius: Look.medium)
                    .shadow(color: .black.opacity(0.35), radius: 24, x: -6)
                    .padding(reach > 0 || chrome ? Self.gap : 0)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        // Closed, the window's edge pulls it out.
        .overlay(alignment: .trailing) {
            if !panel {
                EdgeResizer(drag: { if $0 < -24 { model.setSidebar(windowID, open: true) } },
                            toggle: { model.setSidebar(windowID, open: true) }, help: "Drag or double-click to open the right panel")
                    .offset(x: EdgeResizer.grab)
            }
        }
        .animation(.snappy(duration: 0.25), value: panel)
    }

    private func chatColumn(radius: CGFloat) -> some View {
        let window = model.window(windowID)
        return VStack(spacing: 6) {
            if !model.tabsOnLeft { TabStripView(windowID: windowID, model: model).padding(.horizontal, 4) }
            if let tab = window?.activeTab, case let pane = tab.focusedPaneID, let recovery = model.recovery(pane) {
                ResumeBar(recovery: recovery, command: recovery.command(cwd: tab.pane(pane)?.cwd),
                          resume: { model.resumeAgent(pane) }, dismiss: { model.dismissResume(pane) })
            }
            // Always present (never inside an if/else) so SwiftUI keeps the container alive and only swaps
            // the terminal view inside it.
            TerminalContainer(tab: window?.activeTab, model: model)
                .background(terminalBackground)
                .clipShape(.rect(cornerRadius: radius, style: .continuous))
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(Theme.terminal)))
                .overlay { if window?.tabs.isEmpty == true { NoSessions(windowID: windowID, model: model) } }
                .overlay(alignment: .bottom) {
                    // In a terminal there's no message field to sit above; a chat has its own line.
                    if let pane = model.speaker(in: windowID), !model.isReading(pane) {
                        AttentionLine(windowID: windowID, model: model, place: .terminal, pane: pane).frame(maxWidth: 620).padding(16)
                    }
                }
        }
    }

    /// The terminal paints its own (possibly translucent) background; underneath
    /// it we only add Terminal.app's background blur for "Clear" profiles.
    @ViewBuilder private var terminalBackground: some View {
        let profile = model.sessions.profile
        if profile.isTranslucent && profile.blur {
            VisualEffectBackground()
        }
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
private struct NoSessions: View {
    let windowID: UUID
    let model: AppModel

    var body: some View {
        VStack(spacing: 10) {
            Text("No sessions in this window").font(Look.bodyStrong).foregroundStyle(.look(Look.text))
            Text("Start one to talk to Claude here. Your web tabs are still open.").font(Look.body).foregroundStyle(.look(Look.muted))
            Button("New session") { model.newSession(in: windowID) }
                .buttonStyle(.look(.main))
                .help("New session (⇧⌘N)")
                .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(Theme.terminal))
    }
}

/// Chat, side by side, or web, in words, at the start of the toolbar.
struct ViewSwitch: View {
    let stage: WindowStage
    let iconsOnly: Bool
    let pick: (WindowStage.View) -> Void

    var body: some View {
        LookSwitch(stage.offered.map(Self.item), on: stage.view, iconsOnly: iconsOnly, pick: pick)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("View")
    }

    private static func item(_ view: WindowStage.View) -> LookSwitch<WindowStage.View>.Item {
        switch view {
        case .chat: .init(.chat, "Chat", symbol: "bubble.left", help: "Only the chat (⌃⌘1). ⌘\\ goes back to the view before")
        case .both: .init(.both, "Side by side", symbol: "rectangle.split.2x1", help: "The chat beside the page (⌃⌘2). ⌘\\ goes back to the view before")
        case .web: .init(.web, "Web", symbol: "globe", help: "Only the page (⌃⌘3). ⌘\\ goes back to the view before")
        }
    }
}

/// The chat, the page, or both with an edge between them to drag. The chat's view is always there, behind
/// the page when only the page shows, so switching keeps the terminal's keyboard and the page's state.
struct StagePanes<Chat: View, Page: View>: View {
    let windowID: UUID
    let model: AppModel
    @Binding var share: Double
    let gap: CGFloat
    let radius: CGFloat
    @ViewBuilder let chat: Chat
    @ViewBuilder let page: Page
    @State private var dragStart: CGFloat?
    /// The chat's width when it was last on screen: behind a page it keeps it, so nothing rewraps.
    @State private var lastChat: CGFloat?

    static var leastChat: CGFloat { 340 }
    static var leastPage: CGFloat { 400 }

    var body: some View {
        // Read here, not inside the GeometryReader: a change read only in there could leave the halves as
        // they were while the switch above already showed the new view.
        let view = model.view(of: windowID)
        GeometryReader { geo in
            let total = geo.size.width
            let both = min(max(Self.leastChat, (total - gap) * share), max(Self.leastChat, total - gap - Self.leastPage))
            let chatWidth = view == .chat ? total : view == .both ? both : min(lastChat ?? total, total)
            let pageX = view == .both ? both + gap : 0
            ZStack(alignment: .topLeading) {
                chat
                    .frame(width: max(chatWidth, 1))
                    .opacity(view == .web ? 0 : 1)
                    .allowsHitTesting(view != .web)
                    .accessibilityHidden(view == .web)
                    .onChange(of: chatWidth, initial: true) { _, width in if view != .web { lastChat = width } }
                if view != .chat {
                    PageWithChat(windowID: windowID, model: model, alone: view == .web) { page }
                        .clipShape(StageClip(radius: view == .both ? radius : nil))
                        .frame(width: max(total - pageX, 1))
                        .offset(x: pageX)
                        .zIndex(1)
                }
                if view == .both {
                    EdgeResizer(drag: { drag($0, from: both, total: total) }, ended: { dragStart = nil },
                                toggle: { withAnimation(.snappy(duration: 0.2)) { share = WindowContentView.usualShare } },
                                help: "Drag to give one side more room, all the way to show only the other. Double-click for the usual split")
                        .offset(x: both + (gap - EdgeResizer.grab) / 2)
                        .zIndex(2)
                    LinkKnob(windowID: windowID, model: model)
                        .position(x: both + gap / 2, y: geo.size.height / 2)
                        .zIndex(3)
                }
            }
        }
    }

    /// On the line between the chat and the page: keeps this page with this chat, or lets it go. Kept, picking
/// one brings up the other, and the page reloads when Claude finishes.
private struct LinkKnob: View {
    let windowID: UUID
    let model: AppModel
    @State private var hovering = false

    var body: some View {
        let atlast = model.atlast(windowID)
        if let chat = model.window(windowID)?.activeTab, let address = atlast.shownTab?.address {
            let linked = AtlastWindow.samePage(chat.linkedPage.flatMap(URL.init(string:)), address)
            Button {
                withAnimation(.snappy(duration: 0.15)) { model.link(chat.id, to: linked ? nil : address) }
            } label: {
                // Just the link, standing up between the two sides: blue while they're kept together.
                Image(systemName: "link")
                    .font(.system(size: 14, weight: .bold))
                    .rotationEffect(.degrees(-45))
                    .foregroundStyle(linked ? Color(Theme.blue) : .look(hovering ? Look.text : Look.muted))
                    .frame(width: 26, height: 26)
                    // A card's color with a thin edge, so it reads on the window's background in light and dark.
                    .background(Circle().fill(.look(Look.card)))
                    .overlay(Circle().strokeBorder(.look(Look.fieldEdge), lineWidth: 1))
                    .contentShape(Circle())
            }
            // The pointing hand, over the edge's own resize cursor beneath it.
            .buttonStyle(.pointer)
            .onHover { hovering = $0 }
            .help(linked ? "Kept with “\(chat.displayTitle)”. Click to let them go"
                  : "Keep this page with “\(chat.displayTitle)”: picking one brings up the other, and the page reloads when Claude finishes")
            .accessibilityLabel(linked ? "Unlink this page from \(chat.displayTitle)" : "Keep this page with \(chat.displayTitle)")
        }
    }
}

/// Past the smallest either side can be, that side goes.
    private func drag(_ dx: CGFloat, from current: CGFloat, total: CGFloat) {
        let start = dragStart ?? current
        dragStart = start
        let wanted = start + dx
        if wanted < Self.leastChat * 0.6 { dragStart = nil; withAnimation(.snappy(duration: 0.2)) { model.pick(.web, in: windowID) }; return }
        if total - wanted < Self.leastPage * 0.6 { dragStart = nil; withAnimation(.snappy(duration: 0.2)) { model.pick(.chat, in: windowID) }; return }
        share = min(max(Self.leastChat, wanted), total - gap - Self.leastPage) / (total - gap)
    }
}

/// The page's corners beside the chat; on its own nothing is cut, so it can run on under the sidebar.
private struct StageClip: Shape {
    let radius: CGFloat?
    func path(in rect: CGRect) -> Path {
        radius.map { Path(roundedRect: rect, cornerRadius: $0, style: .continuous) } ?? Path(rect.insetBy(dx: -4000, dy: -4000))
    }
}

/// A page, and the chat where you want it when the page has the window to itself: floating on it, below it,
/// or away (⌘J, Settings, or the message field's own menu). Below, the edge between them pulls the whole
/// conversation up, or pushes it back down to the message field. Away, what Claude needs still shows.
struct PageWithChat<Page: View>: View {
    let windowID: UUID
    let model: AppModel
    /// The page has the window to itself; beside the chat there's nothing to add to it.
    let alone: Bool
    @ViewBuilder let page: Page
    @State private var dragStart: Double?
    @State private var room: CGFloat = 800

    private static var smallest: Double { 190 }

    var body: some View {
        let pane = model.seamlessPane(windowID)
        let open = model.pageChatHeight > 0 && pane != nil
        VStack(spacing: 0) {
            // Always the same view, whatever the chat does, so the page never reloads.
            page.overlay(alignment: .bottom) {
                if alone, model.pageChat == .floating { PageChat(windowID: windowID, model: model) }
                if alone, model.pageChat == .hidden {
                    AttentionLine(windowID: windowID, model: model, place: .alone).frame(maxWidth: 620).padding(.horizontal, 16).padding(.bottom, 18)
                }
            }
            if alone, model.pageChat == .below {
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
                .background(Color(Theme.terminal))
                .overlay(alignment: .top) { Rectangle().fill(Color(Theme.hairline)).frame(height: 1) }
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

/// Where the chat goes on web pages, from the message field itself.
struct PageChatMenu: View {
    @Bindable var model: AppModel

    var body: some View {
        Menu {
            Picker("Chat on web pages", selection: $model.pageChat.animation(.snappy(duration: 0.2))) {
                ForEach(AppModel.PageChat.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            LookIconLabel(symbol: model.pageChat.symbol, size: 13, box: Composer.row)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Where the chat goes on web pages (⌘J hides it)")
        .accessibilityLabel("Where the chat goes")
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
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
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.line)))
    }

    private func quoted(_ s: String?) -> String { s.map { "“\($0)”" } ?? "" }

    private var claude: String { "Claude session \(quoted(recovery.agent?.title))" }

    private var message: String {
        switch recovery {
        case .resume(let agent) where agent.empty:
            "Claude was running here, before you’d said anything to it."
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
        case .resume(let agent): agent.empty ? "Start Claude" : "Resume"
        case .reattach: "Reattach"
        case .recreate(_, let agent): agent == nil ? "Recreate" : "Resume in tmux"
        }
    }
}

extension View {
    /// Drawn at the sidebar's and tabs' size (`AppModel.interfaceScale`), and telling the model when the pointer is
    /// over it, so ⌘+ and ⌘− there size it, as they zoom a page or Chat with the pointer over those.
    func zoomable(_ region: String, _ model: AppModel, upTo most: CGFloat = .infinity) -> some View {
        environment(\.interfaceScale, min(model.interfaceScale, most))
            .onHover { inside in
                if inside { model.pointerOver.insert(region) } else { model.pointerOver.remove(region) }
            }
    }
}
