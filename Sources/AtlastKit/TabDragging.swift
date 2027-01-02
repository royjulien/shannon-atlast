import SwiftUI

// Dragging web tabs, and whole groups of them by their label, as in Chrome: along their row, out of it into a window
// of their own, and into the row of another window of the same profile. This file is the row's side: where each tab is drawn meanwhile. What a
// drag does, and where the tab goes, is TabPull.

/// How wide each tab of a row is: all the same, each between its own least and most, so together they fill the
/// room there is. Past everyone's least, the row is wider than its room, and scrolls.
enum TabWidths {
    struct Want: Equatable {
        var least: CGFloat
        var most: CGFloat
    }

    static func fit(_ wants: [Want], gap: CGFloat, in room: CGFloat) -> [CGFloat] {
        let free = room - gap * CGFloat(max(wants.count - 1, 0))
        func widths(_ common: CGFloat) -> [CGFloat] { wants.map { max($0.least, min($0.most, common)) } }
        // Every tab at the same width, but those that stop at their least or most.
        var low: CGFloat = 0, high = max(free, 0)
        guard widths(high).reduce(0, +) > free else { return widths(high) }
        for _ in 0..<32 {
            let middle = (low + high) / 2
            if widths(middle).reduce(0, +) > free { high = middle } else { low = middle }
        }
        return widths((low * 2 + 0.001).rounded(.down) / 2)
    }
}

/// A row of tabs as it's laid out now, in its window (from the top left).
struct TabRowPlace: Equatable {
    /// Pinned tabs have a row of their own, before the others. A tab stays in its kind of row.
    enum Kind: String { case pins, tabs }
    var frame: CGRect
    /// What's in it, in order (TopItem.id), and how wide each is.
    var ids: [String]
    var widths: [CGFloat]
    var gap: CGFloat
    /// How wide a tab from another window is here.
    var visitor: CGFloat

    func size(of id: String) -> CGSize {
        CGSize(width: ids.firstIndex(of: id).map { widths[$0] } ?? visitor, height: frame.height)
    }

    func without(_ gone: Set<String>) -> TabRowPlace {
        var row = self
        let left = zip(ids, widths).filter { !gone.contains($0.0) }
        (row.ids, row.widths) = (left.map(\.0), left.map(\.1))
        return row
    }

    /// Where a tab's left edge is at a place among the others, counted without it.
    func origin(_ place: Int, of id: String) -> CGPoint {
        let others = zip(ids, widths).filter { $0.0 != id }.prefix(max(place, 0))
        return CGPoint(x: frame.minX + others.reduce(0) { $0 + $1.1 + gap }, y: frame.minY)
    }

    /// What's at a point, and its frame.
    func item(at point: CGPoint) -> (id: String, frame: CGRect)? {
        var left = frame.minX
        for (id, width) in zip(ids, widths) {
            let place = CGRect(x: left, y: frame.minY, width: width, height: frame.height)
            if place.contains(point) { return (id, place) }
            left += width + gap
        }
        return nil
    }

    /// The place among the others that's nearest for a tab held with its middle at `x`. `closed`: places it can't take.
    func index(at x: CGFloat, of id: String, closed: Set<Int> = []) -> Int {
        let half = size(of: id).width / 2
        var best = 0, nearest = CGFloat.infinity, left = frame.minX
        let others = zip(ids, widths).filter { $0.0 != id }.map(\.1)
        for place in 0...others.count {
            let away = abs(left + half - x)
            if away < nearest, !closed.contains(place) { nearest = away; best = place }
            if place < others.count { left += others[place] + gap }
        }
        return best
    }
}

/// How a row makes room while a tab is dragged. Nothing in the tab list changes until it's let go.
struct TabShift: Equatable {
    /// The dragged tab's own place in this row; nil when it's not from here.
    var from: Int?
    /// Where it would land here, counted without it; nil when it wouldn't.
    var to: Int?

    /// How far an item is drawn from where the row puts it.
    func offset(_ index: Int, _ widths: [CGFloat], gap: CGFloat, held: CGFloat) -> CGFloat {
        guard index != from else { return 0 }
        let gone = from.map { $0 < index ? widths[$0] + gap : 0 } ?? 0
        let rank = from.map { index > $0 ? index - 1 : index } ?? index
        return (to.map { rank >= $0 } == true ? held + gap : 0) - gone
    }

    /// How much wider the row is drawn than what's in it.
    func extraWidth(_ widths: [CGFloat], gap: CGFloat, held: CGFloat) -> CGFloat {
        (to == nil ? 0 : held + gap) - (from.map { widths[$0] + gap } ?? 0)
    }
}

/// A row of tabs worked out: what's in it, how wide each is, and where each is drawn while one is dragged.
struct TabRowLayout: Equatable {
    var ids: [String] = []
    var widths: [CGFloat] = []
    var gap: CGFloat = 0
    /// How wide the tab in hand is here.
    var held: CGFloat = 0
    var shift = TabShift()

    /// `wants`: what each item asks for. The tab in hand counts only while it would land here.
    init(ids: [String], wants: [TabWidths.Want], visitor: TabWidths.Want, gap: CGFloat, shift: TabShift, in room: CGFloat) {
        var shown = wants
        if let from = shift.from, shift.to == nil { shown.remove(at: from) }
        if shift.from == nil, shift.to != nil { shown.append(visitor) }
        var fitted = TabWidths.fit(shown, gap: gap, in: room)
        held = shift.from == nil && shift.to != nil ? fitted.removeLast() : TabWidths.fit([visitor], gap: gap, in: room)[0]
        if let from = shift.from {
            if shift.to == nil { fitted.insert(min(wants[from].most, max(wants[from].least, held)), at: from) }
            held = fitted[from]
        }
        self.ids = ids
        widths = fitted
        self.gap = gap
        self.shift = shift
    }

    /// How wide it's drawn.
    var width: CGFloat { widths.reduce(0, +) + gap * CGFloat(max(widths.count - 1, 0)) + extra }
    var extra: CGFloat { shift.extraWidth(widths, gap: gap, held: held) }
    func offset(_ index: Int) -> CGFloat { shift.offset(index, widths, gap: gap, held: held) }
}

/// A tab or a group held over a window's row, or just let go: what that window draws. A held group is folded into its
/// label, so it takes one place, as a tab does.
struct TabDrag: Equatable {
    enum Phase { case held, dropped, cancelled }
    /// TopItem.id
    let item: String
    let row: TabRowPlace.Kind
    /// Where it would land, counted without it; nil while it's out of this window's row.
    var to: Int?
    /// Let go or given up, the tab is already where it goes: only its picture still glides there.
    var phase = Phase.held

    func holds(_ id: String) -> Bool { phase == .held && item == id }
}

/// What a drag can pick up.
enum HeldItem {
    case tab(BrowserTab)
    case group(String)

    /// TopItem.id
    var id: String {
        switch self {
        case .tab(let tab): "t-\(tab.id)"
        case .group(let id): "g-\(id)"
        }
    }
}

struct TabRowsKey: PreferenceKey {
    static let defaultValue: [TabRowPlace.Kind: TabRowPlace] = [:]
    static func reduce(value: inout [TabRowPlace.Kind: TabRowPlace], nextValue: () -> [TabRowPlace.Kind: TabRowPlace]) {
        value.merge(nextValue()) { $1 }
    }
}

extension Browser {
    /// How a row makes room now. `ids`: what it shows, in order (TopItem.id).
    func shift(in row: TabRowPlace.Kind, _ ids: [String]) -> TabShift {
        guard let drag = tabDrag, drag.phase == .held, drag.row == row else { return TabShift() }
        return TabShift(from: ids.firstIndex(of: drag.item), to: drag.to)
    }

    /// The group in hand over this window's row, or out of it.
    var heldGroup: TabGroup? { tabDrag.flatMap { drag in tabLists.lazy.flatMap(\.groups).first { "g-\($0.id)" == drag.item } } }

    /// A row slides as the tab moves over it, and back when it's given up. Dropped, the tab takes the place
    /// made for it: nothing moves.
    var rowSlide: Animation? { tabDrag.map { $0.phase != .dropped } == true ? .snappy(duration: 0.2) : nil }
}

extension View {
    /// A row of tabs, its first one at its left edge. Everything in it slides together.
    ///
    /// The animation is the row's own, not `withAnimation` where the drag changes: that one comes from outside
    /// SwiftUI's events, which can lose the change (see AppModel.stage).
    func tabRow(_ kind: TabRowPlace.Kind, _ row: TabRowLayout, slide: Animation?) -> some View {
        padding(.trailing, row.extra)
            .background(GeometryReader { geo in
                Color.clear.preference(key: TabRowsKey.self, value: [kind: TabRowPlace(frame: geo.frame(in: .global), ids: row.ids, widths: row.widths,
                                                                                       gap: row.gap, visitor: row.held)])
            })
            .animation(slide, value: row.shift)
    }

    /// What tells the browser where its rows are, on the whole strip: a tab held over it belongs to this window.
    func tabStripPlace() -> some View { modifier(TabStripPlace()) }

    /// A tab, or a group by its label, that can be picked up.
    func draggable(_ item: HeldItem) -> some View { modifier(Draggable(item: item)) }
}

private struct TabStripPlace: ViewModifier {
    @Environment(Browser.self) private var browser
    /// Changing styles swaps one strip for another, and the old one can go after the new one is up.
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(TabRowsKey.self) { [browser, id] rows in
                MainActor.assumeIsolated {
                    browser.tabStripID = id
                    guard browser.tabRows != rows else { return }
                    browser.tabRows = rows
                    TabPull.rowsChanged(in: browser)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { browser.tabStripID = id; browser.tabStrip = $0 }
            .onDisappear {
                guard browser.tabStripID == id else { return }
                browser.tabRows = [:]
                browser.tabStrip = nil
            }
    }
}

private struct Draggable: ViewModifier {
    let item: HeldItem
    @Environment(Browser.self) private var browser
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        content
            .opacity(browser.tabDrag?.item == item.id ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            // Only the start: from there on the drag follows the mouse itself (TabPull), so it goes on whatever
            // happens to this view.
            .simultaneousGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged {
                TabPull.pickUp(item, at: $0.startLocation, frame: frame, in: browser)
            })
    }
}

/// The floating copy of what's held over this window's row, above everything in the window.
struct DragGhostLayer: View {
    @Environment(Browser.self) private var browser

    var body: some View {
        GeometryReader { geo in
            if let drag = browser.tabDrag, drag.to != nil || drag.phase != .held {
                let origin = geo.frame(in: .global).origin, picture = browser.tabPicture
                Group {
                    if let group = browser.heldGroup { label(group) }
                    else if let tab = browser.tab(drag.item) { self.tab(tab, named: picture.width > TabLook.iconOnly) }
                }
                .frame(width: picture.width, height: picture.height)
                .offset(x: picture.minX - origin.x, y: picture.minY - origin.y)
                .animation(drag.phase == .held ? nil : .snappy(duration: TabPull.glide), value: picture)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func tab(_ tab: BrowserTab, named: Bool) -> some View {
        HStack(spacing: 9) {
            Favicon(url: tab.address, title: tab.displayTitle)
            if named {
                Text(tab.displayTitle).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, named ? 10 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).shadow(color: .black.opacity(0.35), radius: 12, y: 5))
    }

    private func label(_ group: TabGroup) -> some View {
        GroupChip(group: group, count: browser.held(group).count, folded: true).padding(.horizontal, 2).shadow(color: .black.opacity(0.35), radius: 12, y: 5)
    }
}
