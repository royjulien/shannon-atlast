import SwiftUI
import ShannonCore
import AtlastKit

/// The chat, the page, or both: side by side with a seam between them, or stacked, the one you use over the other.
/// The chat is always there, behind the page when only the page shows, so switching keeps the terminal's keyboard and
/// the page's state.
struct StagePanes: View {
    let windowID: UUID
    let model: AppModel
    @Binding var share: Double
    let vibe: BrowserVibe
    /// Too narrow for the tabs and the address in one row.
    let tight: Bool
    /// The page has the window to itself.
    let alone: Bool
    /// How far a page on its own runs on, under the sidebar and the panel.
    let reach: EdgeInsets
    /// How much of the right a floating panel covers.
    let underPanel: CGFloat
    /// The panel has all of it.
    let covered: Bool
    @State private var dragStart: CGFloat?
    /// The chat's width when it was last on screen: behind a page it keeps it, so nothing rewraps.
    @State private var lastChat: CGFloat?

    /// The share of the width a chat has until you drag the seam: a bit over a third, within limits.
    static let usualShare = 0.0
    static let leastChat: CGFloat = 340
    static let leastPage: CGFloat = 400
    /// Between the chat and the page: a gap, or in the Chrome-like style, all in one piece, only a line.
    static func seam(_ vibe: BrowserVibe) -> CGFloat { vibe == .chrome ? 0 : 8 }
    private var seam: CGFloat { Self.seam(vibe) }
    /// Stacked: what shows of the card underneath.
    static let edge: CGFloat = 40

    static func chatWidth(in total: CGFloat, share: Double, seam: CGFloat) -> CGFloat {
        let wanted = share == usualShare ? min(max(leastChat, total * 0.37), 520) : (total - seam) * share
        return min(max(leastChat, wanted), max(leastChat, total - seam - leastPage)).rounded()
    }

    private var radius: CGFloat { vibe == .chrome ? 0 : Look.medium }

    var body: some View {
        // Read here, not inside the GeometryReader: a change read only in there could leave the halves as
        // they were while the switch above already showed the new view.
        let atlast = model.atlast(windowID)
        let view = model.view(of: windowID)
        let stacked = view == .stack
        let pageOnTop = model.stage(windowID).side == .page
        let review = model.review(in: windowID)
        let kept = view == .both && review == nil && model.keepable(in: windowID)?.kept == true
        let square = kept ? 0 : radius
        GeometryReader { geo in
            let total = geo.size.width
            // The changes go where the page is, or beside a chat on its own; where there's no room for two, over all,
            // next to the panel they're picked in.
            let reviewRoom = underPanel > 0 ? max(total - underPanel, min(total, AppModel.leastReview)) : total
            let reviewBeside = review != nil && view == .chat && underPanel == 0 && total >= Self.leastChat + seam + Self.leastPage
            let both = Self.chatWidth(in: total, share: share, seam: seam)
            // Stacked, neither card moves: the one you use comes on top, the other stays put under it, so what you point
            // at stays under the pointer, and nothing rewraps or reloads.
            let chatWidth = view == .both || reviewBeside ? both : view == .chat ? total : stacked ? total - Self.edge : min(lastChat ?? total, total)
            let pageX = view == .both ? both + seam : stacked ? Self.edge : 0
            ZStack(alignment: .topLeading) {
                ChatCard(windowID: windowID, model: model, corners: .init(topLeading: radius, bottomLeading: radius, bottomTrailing: square, topTrailing: square),
                         linkRoom: view != .both ? 0 : vibe == .chrome ? 34 : 14)
                    .overlay(alignment: .leading) { chromeLine(view != .web) }
                    .frame(width: max(chatWidth, 1))
                    .modifier(StackCard(on: stacked, top: !pageOnTop, radius: radius, strip: .leading))
                    .opacity(view == .web ? 0 : 1)
                    .allowsHitTesting(view != .web)
                    .accessibilityHidden(view == .web || (stacked && pageOnTop))
                    .zIndex(stacked && !pageOnTop ? 3 : 0)
                    .onChange(of: chatWidth, initial: true) { _, width in if view != .web { lastChat = width } }
                if view != .chat {
                    PageCard(windowID: windowID, model: model, bar: bar(view), alone: alone,
                             corners: alone && vibe == .safariFull ? .init() : .init(topLeading: square, bottomLeading: square, bottomTrailing: radius, topTrailing: radius),
                             reach: reach, beside: view == .both, chrome: vibe == .chrome)
                        .overlay(alignment: .leading) { chromeLine(true) }
                        .frame(width: max(total - pageX, 1))
                        .modifier(StackCard(on: stacked, top: pageOnTop, radius: radius, strip: .trailing))
                        .accessibilityHidden(stacked && !pageOnTop)
                        .offset(x: pageX)
                        .zIndex(1)
                }
                if let review {
                    let beside = reviewBeside || (view == .both && underPanel == 0)
                    let x = stacked ? Self.edge : beside ? both + seam : 0
                    ReviewPage(windowID: windowID, model: model, review: review, radius: radius)
                        .id(ObjectIdentifier(review))
                        .frame(width: max(reviewRoom - x, 1))
                        .modifier(StackCard(on: stacked, top: pageOnTop, radius: radius, strip: .trailing))
                        .offset(x: x)
                        .zIndex(stacked ? 1.5 : beside ? 1.5 : 6)
                        .transition(.opacity)
                }
                if stacked {
                    let side: WindowStage.Side = pageOnTop ? .chat : .page
                    StackEdge(windowID: windowID, model: model, side: side, inset: vibe == .chrome ? 0 : 10, radius: radius) { model.raiseCard(side, in: windowID) }
                        .frame(width: Self.edge, height: geo.size.height)
                        .offset(x: pageOnTop ? 0 : total - Self.edge)
                        .zIndex(pageOnTop ? 0.5 : 2) // over the card it's the edge of, under the one on top
                }
                if view == .both || reviewBeside {
                    Seam(windowID: windowID, model: model, kept: kept, offered: review == nil, atEdge: vibe == .chrome)
                        .frame(width: seam, height: geo.size.height)
                        .offset(x: both)
                        .zIndex(4)
                    EdgeResizer(drag: { drag($0, from: both, total: total) }, ended: { dragStart = nil },
                                toggle: { withAnimation(.snappy(duration: 0.2)) { share = Self.usualShare } },
                                help: "Drag to give one side more room, all the way to show only the other. Double-click for the usual split")
                        .padding(.top, 44) // the link's, over it
                        .offset(x: both + (seam - EdgeResizer.grab) / 2)
                        .zIndex(3)
                }
            }
            .frame(width: total, height: geo.size.height, alignment: .topLeading)
            // Kept together, one line goes around both.
            .overlay {
                RoundedRectangle(cornerRadius: radius + (vibe == .chrome ? 0 : 1.5), style: .continuous).strokeBorder(.look(Look.fieldEdge), lineWidth: 1.5)
                    .padding(vibe == .chrome ? 0 : -1.5)
                    .opacity(kept ? 1 : 0)
                    .allowsHitTesting(false)
            }
            // Stacked, where the edge of the card underneath is in the window: the window's own pointer tracking
            // reads it (AppModel.pointer), as SwiftUI's hovering lost the pointer over the terminal and the page.
            // Not where the right panel is over it.
            .onChange(of: stacked && !covered && (pageOnTop || underPanel == 0) ? Self.edge(of: geo.frame(in: .global), pageOnTop: pageOnTop) : .null, initial: true) { _, rect in
                model.setStackEdge(rect.isNull ? nil : (rect, pageOnTop ? .chat : .page), in: windowID)
            }
        }
        .animation(.easeOut(duration: 0.25), value: kept)
        // Whatever brought the other card up (the pointer, a page a chat opened, a chat picked), the keyboard
        // goes with it.
        .onChange(of: stacked ? pageOnTop : nil) { _, _ in model.keysToTopCard(in: windowID) }
    }

    /// Stacked: where resting the pointer brings up the card underneath, in the window.
    static func edge(of stage: CGRect, pageOnTop: Bool) -> CGRect {
        CGRect(x: pageOnTop ? stage.minX : stage.maxX - edge, y: stage.minY, width: edge, height: stage.height)
    }

    /// What the page's card has over it: the address (Cards; stacked it's in the window's top row, with room), or the
    /// tabs (Safari-like).
    private func bar(_ view: WindowStage.View) -> PageCard.Bar? {
        switch vibe { case .chrome: nil; case .safariFull: .tabs; case .safari: view == .stack && !tight ? nil : .address }
    }

    /// Chrome-like: no gaps, a line at a card's left instead.
    @ViewBuilder private func chromeLine(_ shown: Bool) -> some View {
        if vibe == .chrome { Rectangle().fill(.look(Look.hairline)).frame(width: 1).opacity(shown ? 1 : 0).allowsHitTesting(false) }
    }

    /// Past the smallest either side can be, that side goes.
    private func drag(_ dx: CGFloat, from current: CGFloat, total: CGFloat) {
        let start = dragStart ?? current
        dragStart = start
        let wanted = start + dx, room = total - seam
        func set() { share = Double(min(max(Self.leastChat, wanted), max(Self.leastChat, room - Self.leastPage)) / max(room, 1)) }
        if model.review(in: windowID) != nil {
            // Dragged away, the changes close; the chat beside them stays.
            if total - wanted < Self.leastPage * 0.6 { dragStart = nil; withAnimation(.snappy(duration: 0.2)) { model.closeReview(in: windowID) }; return }
            return set()
        }
        if wanted < Self.leastChat * 0.6 { dragStart = nil; withAnimation(.snappy(duration: 0.2)) { model.pick(.web, in: windowID) }; return }
        if total - wanted < Self.leastPage * 0.6 { dragStart = nil; withAnimation(.snappy(duration: 0.2)) { model.pick(.chat, in: windowID) }; return }
        set()
    }
}

// MARK: - The two cards

/// The chat: its sessions when they're along the top, what to pick up again, and the terminal with its bar.
private struct ChatCard: View {
    let windowID: UUID
    let model: AppModel
    let corners: RectangleCornerRadii
    /// What the link between the chat and the page covers of its top right.
    let linkRoom: CGFloat

    var body: some View {
        let window = model.window(windowID)
        let shape = UnevenRoundedRectangle(cornerRadii: corners, style: .continuous)
        VStack(spacing: 0) {
            if !model.tabsOnLeft { TabStripView(windowID: windowID, model: model).padding(.horizontal, 8).padding(.trailing, linkRoom).padding(.top, 6) }
            if let tab = window?.activeTab, case let pane = tab.focusedPaneID, let recovery = model.recovery(pane) {
                ResumeBar(recovery: recovery, command: recovery.command(cwd: tab.pane(pane)?.cwd),
                          resume: { model.resumeAgent(pane) }, dismiss: { model.dismissResume(pane) })
                    .padding(8)
            }
            // Always present (never inside an if/else) so SwiftUI keeps the container alive and only swaps
            // the terminal view inside it.
            TerminalContainer(tab: window?.activeTab, model: model)
                .background(terminalBackground)
                .overlay { if window?.tabs.isEmpty == true { NoSessions(windowID: windowID, model: model) } }
                .overlay(alignment: .bottom) {
                    // In a terminal there's no message field to sit above; a chat has its own line.
                    if let pane = model.speaker(in: windowID), !model.isReading(pane) {
                        AttentionLine(windowID: windowID, model: model, place: .terminal, pane: pane).frame(maxWidth: 620).padding(16)
                    }
                }
        }
        .background(Color(Theme.terminal))
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chat")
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

/// The page: a bar over it with its address or its tabs, and the page, with the chat on it when it's on its own.
private struct PageCard: View {
    enum Bar { case address, tabs }
    let windowID: UUID
    let model: AppModel
    let bar: Bar?
    let alone: Bool
    let corners: RectangleCornerRadii
    let reach: EdgeInsets
    /// Beside a chat: the link sits over the bar's start.
    let beside: Bool
    let chrome: Bool

    static let barHeight: CGFloat = 44

    var body: some View {
        let atlast = model.atlast(windowID)
        // Edge to edge, the bar is on the window itself.
        let onWindow = alone && bar == .tabs
        let page = bar == nil ? corners : RectangleCornerRadii(bottomLeading: corners.bottomLeading, bottomTrailing: corners.bottomTrailing)
        VStack(spacing: 0) {
            if let bar {
                ClearOfInspector(atlast: atlast, above: true) {
                    switch bar {
                    case .address: atlast.addressBar(.cards).padding(.leading, beside ? 20 : 8).padding(.trailing, 8)
                    case .tabs: atlast.tabs(.safari).zoomable("tabs", model, upTo: 1.15).padding(.leading, beside ? 26 : 6).padding(.trailing, 6)
                    }
                }
                .frame(height: Self.barHeight)
            }
            PageWithChat(windowID: windowID, model: model, alone: alone, corners: page, reach: reach) { corners in
                atlast.page(corners: corners, reach: reach, foot: alone && model.pageChat == .floating ? 118 : atlast.showsPagePill ? 60 : 0)
            }
        }
        .background { if !onWindow { UnevenRoundedRectangle(cornerRadii: corners, style: .continuous).fill(.look(Look.card)) } }
        .overlay { InspectorCard(atlast: atlast, bar: bar == nil ? 0 : Self.barHeight, radius: chrome ? 0 : Look.medium) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Web page")
    }
}

// MARK: - Side by side

extension AppModel {
    /// The chat and the page beside it, when they can be kept together: a session, and a page of yours with an address.
    func keepable(in windowID: UUID) -> (chat: TerminalTab, page: URL, kept: Bool)? {
        let atlast = atlast(windowID)
        guard !atlast.isPrivate, !atlast.showingClaudeTab, let chat = window(windowID)?.activeTab, let page = atlast.shownTab?.address else { return nil }
        return (chat, page, AtlastWindow.samePage(chat.linkedPage.flatMap(URL.init(string:)), page))
    }
}

/// Between the chat and the page: the link that keeps the two together. Kept, the gap closes from the link down and
/// they're one card: picking one brings up the other, and the page reloads when Claude finishes.
private struct Seam: View {
    let windowID: UUID
    let model: AppModel
    let kept: Bool
    let offered: Bool
    /// Chrome-like, the page has no bar here: the link stays at its edge, over the chat's.
    let atEdge: Bool
    @State private var note: String?
    @State private var noted: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            Rectangle().fill(.look(Look.card))
                .scaleEffect(y: kept ? 1 : 0, anchor: UnitPoint(x: 0.5, y: 22 / max(geo.size.height, 23)))
                .animation(.timingCurve(0.3, 0.8, 0.3, 1, duration: 0.34), value: kept)
                .allowsHitTesting(false)
        }
        .overlay(alignment: atEdge ? .topTrailing : .top) {
            if offered, let pair = model.keepable(in: windowID) {
                Clasp(kept: kept, atEdge: atEdge, title: pair.chat.displayTitle) {
                    model.link(pair.chat.id, to: kept ? nil : pair.page)
                    say(kept ? "Apart again" : "Kept together. Open one, the other comes too.")
                }
                .padding(.top, 10)
                .fixedSize()
            }
        }
        .overlay(alignment: .top) {
            if let note {
                Text(note).font(Look.bodyOn).foregroundStyle(.look(Look.mainInk))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.look(Look.main)).shadow(color: .black.opacity(0.35), radius: 20, y: 10))
                    .fixedSize()
                    .padding(.top, 44)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: note)
    }

    private func say(_ words: String) {
        note = words
        AccessibilityNotification.Announcement(words).post()
        noted?.cancel()
        noted = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2600))
            if !Task.isCancelled { note = nil }
        }
    }
}

/// The link itself: two halves of a chain, apart until you keep the two together.
private struct Clasp: View {
    let kept: Bool
    let atEdge: Bool
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = UnevenRoundedRectangle(cornerRadii: .init(topLeading: 12, bottomLeading: 12, bottomTrailing: atEdge ? 0 : 12, topTrailing: atEdge ? 0 : 12), style: .continuous)
        Button(action: action) {
            ChainShape(gap: kept ? -1 : hovering ? 0 : 1.5, bar: kept)
                .frame(width: 24, height: 16)
                .animation(.spring(duration: 0.28, bounce: 0.35), value: kept)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .frame(width: 38, height: 24)
                .foregroundStyle(.look(kept || hovering ? Look.text : Look.muted))
                .background(shape.fill(.look(kept ? Look.fieldEdge : Look.card)))
                .overlay(shape.strokeBorder(.look(Look.fieldEdge)))
                .contentShape(shape)
        }
        .buttonStyle(.pointer)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .help(kept ? "Kept together. Click to let them go." : "Keep this chat and this page together: open one, the other comes too, and the page reloads when Claude finishes")
        .accessibilityLabel(kept ? "Let the page go from \(title)" : "Keep this page with \(title)")
        .accessibilityAddTraits(kept ? .isSelected : [])
    }
}

/// Two links of a chain, `gap` apart, and the bar that joins them.
private struct ChainShape: View {
    let gap: CGFloat
    let bar: Bool

    var body: some View {
        ZStack {
            half.stroke(style: Self.pen).offset(x: -gap)
            half.stroke(style: Self.pen).scaleEffect(x: -1).offset(x: gap)
            Path { $0.move(to: CGPoint(x: 9, y: 8)); $0.addLine(to: CGPoint(x: 15, y: 8)) }.stroke(style: Self.pen).opacity(bar ? 1 : 0)
        }
    }

    private static let pen = StrokeStyle(lineWidth: 1.5, lineCap: .round)
    private var half: Path {
        Path { path in
            path.move(to: CGPoint(x: 10, y: 4.2))
            path.addLine(to: CGPoint(x: 7.8, y: 4.2))
            path.addArc(center: CGPoint(x: 7.8, y: 8), radius: 3.8, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
            path.addLine(to: CGPoint(x: 10, y: 11.8))
        }
    }
}

// MARK: - Stacked

/// Stacked, a card: brought up, it opens from its own edge over the other one; underneath, what shows of it is its
/// edge (StackEdge). Not stacked, it adds nothing.
private struct StackCard: ViewModifier {
    let on: Bool
    let top: Bool
    let radius: CGFloat
    /// The side its edge is on: the chat's at the left, the page's at the right.
    let strip: HorizontalEdge
    @Environment(\.colorScheme) private var scheme

    private static func shade(light: Bool) -> Color { light ? Color(red: 60 / 255, green: 45 / 255, blue: 30 / 255).opacity(0.28) : .black.opacity(0.5) }

    // One shape whether stacked or not, never an if/else: two branches are two views, and while the switch
    // animates both are there, each with the same terminal, pulling it to its own size on every layout pass
    // until AppKit gives up.
    func body(content: Content) -> some View {
        let shape = StackShape(open: on && !top ? 0 : 1, on: on, radius: radius, strip: strip)
        content
            .clipShape(shape)
            .overlay { shape.stroke(.look(Look.hairline), lineWidth: 1).opacity(on && top ? 1 : 0).allowsHitTesting(false) }
            // The shadow from a shape behind the card, not from the card: its terminal or page stays as drawn.
            // Without corners (Chrome's look) it lies under the row above, which keeps the shadow off.
            .background {
                shape.fill(.look(Look.card).opacity(on && top ? 1 : 0))
                    .shadow(color: Self.shade(light: scheme == .light).opacity(on && top ? 1 : 0), radius: 7)
                    .mask { Rectangle().padding(.horizontal, -24).padding(.bottom, -24).padding(.top, radius > 0 ? -24 : 0) }
            }
            // Coming up, it opens; going under, it's covered at once.
            .animation(top ? .timingCurve(0.3, 0.8, 0.3, 1, duration: 0.26) : nil, value: top)
    }
}

/// A stacked card's outline: whole when it's the one on top, only as wide as its edge as it begins to open; and
/// underneath, everything but that edge, which has a cover of its own.
private struct StackShape: Shape {
    var open: CGFloat
    let on: Bool
    let radius: CGFloat
    let strip: HorizontalEdge
    var animatableData: CGFloat { get { open } set { open = newValue } }

    func path(in rect: CGRect) -> Path {
        guard on else { return Path(rect.insetBy(dx: -4000, dy: -4000)) } // nothing cut
        let edge = StagePanes.edge
        var shown = rect
        if open <= 0 {
            shown.size.width = max(rect.width - edge, 0)
            if strip == .leading { shown.origin.x += edge }
        } else {
            shown.size.width = edge + (rect.width - edge) * min(open, 1)
            if strip == .trailing { shown.origin.x = rect.maxX - shown.width }
        }
        return Path(roundedRect: shown, cornerRadius: radius, style: .continuous)
    }
}

/// Stacked, what shows of the card underneath: what it is and its name, running down. Resting the pointer on it
/// brings the card up (AppModel.pointer), and so does a click: a button, not a tap gesture, so it counts even when
/// it's also the click that brings Shannon to the front.
private struct StackEdge: View {
    let windowID: UUID
    let model: AppModel
    let side: WindowStage.Side
    /// A little shorter than the card on top, so it reads as behind it.
    let inset: CGFloat
    let radius: CGFloat
    let raise: () -> Void
    @State private var hovering = false

    var body: some View {
        let atlast = model.atlast(windowID), chat = model.window(windowID)?.activeTab
        let asks = side == .chat && chat.map { model.status(ofTab: $0) == .needsYou } == true
        let name = side == .chat ? chat?.displayTitle ?? "Chat"
            : model.review(in: windowID) != nil ? "Changes" : atlast.wall.map { "Claude’s \($0.count) tab\($0.count == 1 ? "" : "s")" } ?? atlast.title ?? "New tab"
        let shape = UnevenRoundedRectangle(cornerRadii: side == .chat ? .init(topLeading: radius, bottomLeading: radius) : .init(bottomTrailing: radius, topTrailing: radius), style: .continuous)
        Button(action: raise) {
            VStack(spacing: 2) {
                mark(atlast, chat).frame(width: StagePanes.edge, height: 44)
                DownwardText(name).foregroundStyle(.look(hovering || asks ? Look.text : Look.muted))
            }
            .padding(.bottom, 20)
            .background {
                // On under the card on top, whose corners are round.
                shape.fill(.look(asks ? Look.needsBox : hovering ? Look.edgeHover : Look.edge))
                    .padding(side == .chat ? .trailing : .leading, -radius)
                    .padding(.vertical, inset)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .help(name)
        .accessibilityLabel(side == .chat ? "Bring up the chat, \(name)" : "Bring up the page, \(name)")
    }

    @ViewBuilder private func mark(_ atlast: AtlastWindow, _ chat: TerminalTab?) -> some View {
        if side == .chat {
            if let chat { StatusDot(status: model.status(ofTab: chat), active: false, tint: Color(Theme.accent), background: model.hasBackgroundWork(chat)) }
        } else if model.review(in: windowID) != nil {
            Image(systemName: "plus.forwardslash.minus").font(.system(size: 13, weight: .medium)).foregroundStyle(.look(Look.muted))
        } else if let ring = atlast.wall?.ring ?? atlast.watchedRing {
            VoiceRing(mode: ring).frame(width: 14, height: 14)
        } else {
            atlast.siteIcon()
        }
    }
}

/// One line of words that runs down, as on a book's back.
private struct DownwardText: View {
    let words: String
    init(_ words: String) { self.words = words }

    var body: some View {
        GeometryReader { geo in
            Text(words).font(Look.bodyOn).lineLimit(1).truncationMode(.tail)
                .frame(width: geo.size.height, height: geo.size.width, alignment: .leading)
                .rotationEffect(.degrees(90), anchor: .topLeading)
                .offset(x: geo.size.width)
        }
    }
}
