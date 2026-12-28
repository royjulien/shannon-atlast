import SwiftUI
import AtlastKit
import ShannonCore

/// A chat in another window (another profile's, most often) that's done or asks for you. It's told as a
/// notification would: a card opens from that profile's circle at the foot of the sidebar, folds back into it after
/// a few seconds, and the circle pulses until the pointer rests on it, which opens the card again. A click
/// opens the list of the latest news (`NewsListLayer`); "Open chat" on the card goes there. It goes once you've looked at the chat, like the dot in its own sidebar. `NewsCard` has the rules.
struct ElsewhereNews: Identifiable, Equatable {
    let windowID: UUID
    let tabID: UUID
    let title: String
    let asking: Bool
    var id: UUID { tabID }
    var ring: VoiceRing.Mode { asking ? .needsYou : .done }
}

extension AppModel {
    /// What's new in the other open windows: what asks for you first, then the newest.
    func newsElsewhere(than windowID: UUID) -> [ElsewhereNews] { news.elsewhere(than: windowID).compactMap(elsewhere) }

    func elsewhere(_ item: NewsCard.Item) -> ElsewhereNews? {
        guard let tab = layout.location(ofPane: item.chat)?.tab ?? window(item.window)?.tab(item.chat) else { return nil }
        return ElsewhereNews(windowID: item.window, tabID: tab.id, title: tab.displayTitle, asking: item.asking)
    }

    func go(toChat chat: UUID) {
        news.went(to: chat)
        reveal(tabID: chat)
    }
}

/// In the sidebar, over your account: the newest news from elsewhere, and how many more.
struct ElsewhereLine: View {
    let windowID: UUID
    let model: AppModel
    @State private var hovering = false

    var body: some View {
        let news = model.newsElsewhere(than: windowID)
        Group {
            if let first = news.first {
                let more = news.count - 1
                Button { model.news.openList(in: windowID, from: .circle) } label: {
                    HStack(spacing: 10) {
                        // The ring tells done from asking, as in the rows above.
                        VoiceRing(mode: first.ring).frame(width: StatusDot.side, height: StatusDot.side)
                            .background { if model.news.pulsing.contains(windowID) { Halo(mode: first.ring, reach: 2.1) } }
                        Text(first.title).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.tail)
                        if more > 0 { Text("+\(more)").font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize() }
                        Spacer(minLength: 0)
                        model.atlast(first.windowID).homeProfileBadge(18)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .lookRow(selected: false, hovering: hovering, onWindow: true)
                    .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .onHover { hovering = $0 }
                .modifier(OpensNews(news: first, windowID: windowID, model: model))
                .padding(.bottom, 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: news)
    }
}

/// The folded sidebar's version: that profile's picture with its dot. In a window whose chats
/// are in a row at the top, it's up there too, beside Settings.
struct ElsewhereTile: View {
    let windowID: UUID
    let model: AppModel
    var box: CGFloat = 36

    var body: some View {
        let news = model.newsElsewhere(than: windowID)
        Group {
            if let first = news.first {
                let side: CGFloat = box < 32 ? 20 : 24
                Button { model.news.openList(in: windowID, from: .circle) } label: {
                    model.atlast(first.windowID).homeProfileBadge(side)
                        .background { if model.news.pulsing.contains(windowID) { Halo(mode: first.ring) } }
                        .overlay(alignment: .topLeading) {
                            RailRing(mode: first.ring).offset(x: -8, y: -8)
                        }
                        .frame(width: box, height: box)
                        .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .modifier(OpensNews(news: first, windowID: windowID, model: model))
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.22), value: news)
    }
}

/// The circle the card opens from: tells where it is, and when the pointer rests on it.
private struct OpensNews: ViewModifier {
    let news: ElsewhereNews
    let windowID: UUID
    let model: AppModel

    func body(content: Content) -> some View {
        content
            .onHover { model.news.pointer(on: .circle, $0, in: windowID) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.news.places[windowID] = $0 }
            // Its place stays known: as the sidebar folds, the next circle is there before this one goes.
            .onDisappear { model.news.pointer(on: .circle, false, in: windowID) }
            .accessibilityLabel("\(news.title), \(news.asking ? "needs you" : "done") in \(model.atlast(news.windowID).homeProfileName)")
            .accessibilityHint("Opens your notifications")
    }
}

// MARK: - The card

/// Over the chat and the page, from the circle: whose profile, what happened, in which chat, and what it asks. It's
/// always there, folded: growing out of the circle and back into it is then one change of size.
struct ElsewhereCard: View {
    let windowID: UUID
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still
    /// What it told last, still on it as it folds.
    @State private var told: ElsewhereNews?

    static let width: CGFloat = 320

    var body: some View {
        // Once the circle is there: the first news brings both.
        let place = model.news.places[windowID]
        let open = place == nil ? nil : model.news.card.flatMap { $0.window == windowID ? model.elsewhere($0.item) : nil }
        // Not of a window that has closed since: asking for its profile would make it a browser again.
        let shown = open ?? told.flatMap { model.window($0.windowID) == nil ? nil : $0 }
        GeometryReader { room in
            let place = place ?? CGRect(x: 10, y: room.size.height - 80, width: 36, height: 36)
            // At the circle: up from the foot of the window, down from its top.
            let up = place.midY > room.size.height / 2, right = place.midX > room.size.width / 2
            NewsBox(windowID: windowID, news: shown, more: model.news.elsewhere(than: windowID).count - 1, model: model,
                    fold: NewsFold(from: place.size, up: up, right: right, open: open != nil, still: still))
                .frame(width: min(max(Self.width, place.width + 8), room.size.width - 16))
                .onHover { model.news.pointer(on: .card, $0 && open != nil, in: windowID) }
                .padding(.horizontal, max(right ? room.size.width - place.maxX - NewsFold.edge : place.minX - NewsFold.edge, 4))
                .padding(.vertical, max(up ? room.size.height - place.maxY - NewsFold.edge : place.minY - NewsFold.edge, 4))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: right ? .trailing : .leading, vertical: up ? .bottom : .top))
        }
        // Here and not where the change is made, which is a timer's: SwiftUI can miss `withAnimation` from there.
        .animation(still ? .easeInOut(duration: 0.28) : .spring(duration: 0.42, bounce: 0.1), value: open != nil)
        .allowsHitTesting(open != nil)
        .accessibilityHidden(open == nil)
        .ignoresSafeArea()
        .onChange(of: open, initial: true) { if let open { told = open } }
    }
}

/// How the card folds into the circle.
struct NewsFold: Equatable {
    /// The circle, and which way the card goes from it.
    let from: CGSize
    let up: Bool, right: Bool
    let open: Bool
    /// With less motion asked for, the card is uncovered from the circle's corner, and nothing on it moves.
    let still: Bool
    /// The card goes this far past the circle.
    static let edge: CGFloat = 4

    /// How far the picture is from the circle it comes from, in a card this tall.
    func travel(_ height: CGFloat) -> CGFloat {
        guard !open, !still else { return 0 }
        let circle = Self.edge + from.height / 2, picture = NewsBox.top + NewsBox.picture / 2
        return up ? max(0, height - circle - picture) : circle - picture
    }
}

/// As much of the card as there is of it so far, from the circle's corner.
private struct Opening: Shape {
    var share: CGFloat
    let fold: NewsFold
    nonisolated var animatableData: CGFloat { get { share } set { share = newValue } }

    nonisolated func path(in card: CGRect) -> Path {
        func grown(_ from: CGFloat, _ to: CGFloat) -> CGFloat { max(0, min(from, to) + (to - min(from, to)) * share) }
        let size = CGSize(width: grown(fold.from.width, card.width), height: grown(fold.from.height, card.height))
        let at = CGPoint(x: fold.right ? card.maxX - size.width : card.minX, y: fold.up ? card.maxY - size.height : card.minY)
        return Path(roundedRect: CGRect(origin: at, size: size), cornerRadius: 14, style: .continuous)
    }
}

private struct NewsBox: View {
    let windowID: UUID
    let news: ElsewhereNews?
    let more: Int
    let model: AppModel
    let fold: NewsFold
    /// What it asks, or what you had asked: read off its screen, where a question comes a moment after it says it has one.
    @State private var detail: String?
    @State private var hovering = false
    @State private var height: CGFloat = 80

    static let top: CGFloat = 14
    static let picture: CGFloat = 24

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.menu, style: .continuous)
        // As the box a question is in, in its own chat.
        let asking = news?.asking == true, fill = asking ? Look.needsBox : Look.raised
        Button { model.news.openList(in: windowID, from: .card) } label: {
            HStack(alignment: .top, spacing: 12) {
                if let news {
                    model.atlast(news.windowID).homeProfileBadge(Self.picture)
                        .overlay(alignment: .topLeading) { RailRing(mode: news.ring, under: fill).offset(x: -8, y: -8) }
                        .offset(y: fold.travel(height))
                    words(news)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The picture over the folded sidebar's own, which it opens from.
            .padding(EdgeInsets(top: Self.top, leading: 10, bottom: 46, trailing: 14))
            .background(shape.fill(.look(fill)).brightness(hovering ? 0.03 : 0))
            .overlay(shape.strokeBorder(asking ? .look(Look.needsYou).opacity(0.45) : .look(Look.fieldEdge)))
            .contentShape(shape)
        }
        .buttonStyle(.pointer)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your notifications")
        // Beside the words, not in the button they are.
        .overlay(alignment: .bottomTrailing) {
            Button("Open chat") { if let news { model.go(toChat: news.tabID) } }.buttonStyle(.look(.plain, height: 28)).padding(10)
        }
        .disabled(!fold.open)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .clipShape(Opening(share: fold.open ? 1 : 0, fold: fold))
        .compositingGroup()
        .shadow(color: .black.opacity(fold.open ? 0.35 : 0), radius: 22, y: 10)
        // Folding, it's gone only once it's the size of the circle.
        .animation(fold.open ? .easeOut(duration: 0.12) : fold.still ? .easeIn(duration: 0.28) : .easeIn(duration: 0.12).delay(0.24)) { $0.opacity(fold.open ? 1 : 0) }
        .onHover { hovering = $0 }
        .task(id: news) { if let news { await tell(news) } }
    }

    private func words(_ news: ElsewhereNews) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(news.asking ? "Needs you" : "Done").font(Look.labelStrong).foregroundStyle(news.ring.ink())
                let project = model.window(news.windowID)?.tab(news.tabID).flatMap { model.project(ofTab: $0) }
                Text("in").font(Look.label).foregroundStyle(.look(Look.muted))
                if let project { ProjectTile(project: project, model: model, side: 16) }
                Text([project?.name, model.atlast(news.windowID).homeProfileName].compactMap { $0 }.joined(separator: ", "))
                    .font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(news.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.tail)
            if let detail, detail != news.title {
                Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottomLeading) {
            if more > 0 { Text("\(more) more").font(Look.label).foregroundStyle(.look(Look.muted)).offset(y: 30) }
        }
    }

    private func tell(_ news: ElsewhereNews) async {
        detail = nil
        for _ in 0..<12 {
            detail = model.detail(of: news)
            if detail != nil || !news.asking { break }
            try? await Task.sleep(for: .milliseconds(150))
        }
        guard !Task.isCancelled else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "\(news.title) \(news.asking ? "needs you" : "is done") in \(model.atlast(news.windowID).homeProfileName)",
            .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }
}

extension AppModel {
    fileprivate func detail(of news: ElsewhereNews) -> String? {
        window(news.windowID)?.tab(news.tabID).flatMap { newsDetail(of: $0, asking: news.asking) }
    }

    func newsDetail(of tab: TerminalTab, asking: Bool) -> String? {
        let said = asking ? question(in: tab) : agent(inTab: tab)?.lastPrompt
        guard let line = said?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " "), !line.isEmpty else { return nil }
        return asking ? String(line.prefix(200)) : "“\(line.prefix(200))”"
    }
}

// MARK: - The pulse

/// A disc in the circle's color that spreads from behind it and fades, until you notice.
struct Halo: NSViewRepresentable {
    let mode: VoiceRing.Mode
    /// How far it spreads, for the size of what it's behind.
    var reach = 1.75

    func makeNSView(context: Context) -> LayerView {
        let view = LayerView()
        show(view)
        view.animate = { [reach] layer in
            let grow = CABasicAnimation(keyPath: "transform.scale"), fade = CAKeyframeAnimation(keyPath: "opacity")
            // With less motion asked for, it glows in its place.
            let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, full = still ? reach * 0.85 : reach
            grow.fromValue = still ? full : 0.9
            grow.toValue = full
            grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fade.values = [0, 0.75, 0]
            fade.keyTimes = [0, still ? 0.4 : 0.15, 1]
            let both = CAAnimationGroup()
            both.animations = [grow, fade]
            both.duration = 1.6
            both.repeatCount = .infinity
            both.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
            layer.add(both, forKey: "halo")
        }
        return view
    }

    func updateNSView(_ view: LayerView, context: Context) {
        show(view)
        view.redraw()
    }

    private func show(_ view: LayerView) {
        let color = mode.inkColor
        view.draw = { layer in
            layer.opacity = 0
            layer.cornerRadius = layer.bounds.width / 2
            layer.backgroundColor = color.cgColor
        }
    }
}
