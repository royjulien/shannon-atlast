import SwiftUI

// Dragging web tabs, as in Chrome: along their row, out of it into a window of their own, and into the row of
// another window of the same profile. This file is the row's side: where each tab is drawn meanwhile. What a
// drag does, and where the tab goes, is TabPull.

/// A row of tabs as it's laid out now, in its window (from the top left).
struct TabRowPlace: Equatable {
    /// Pinned tabs have a row of their own, before the others. A tab stays in its kind of row.
    enum Kind: String { case pins, tabs }
    var frame: CGRect
    /// From one tab's left edge to the next one's.
    var pitch: CGFloat
    var size: CGSize

    func origin(_ index: Int) -> CGPoint { CGPoint(x: frame.minX + CGFloat(index) * pitch, y: frame.minY) }

    /// The place a tab held with its middle at `x` would take among `others`.
    func index(at x: CGFloat, others: Int) -> Int {
        guard pitch > 0 else { return 0 }
        return min(max(Int(((x - frame.minX) / pitch).rounded(.down)), 0), others)
    }
}

/// How a row makes room while a tab is dragged. Nothing in the tab list changes until it's let go.
struct TabShift: Equatable {
    /// The dragged tab's own place in this row; nil when it's not from here.
    var from: Int?
    /// Where it would land here, counted without it; nil when it wouldn't.
    var to: Int?

    /// The place an item is drawn in meanwhile.
    func slot(_ index: Int) -> Int {
        if index == from { return index } // not drawn
        let rank = from.map { index > $0 ? index - 1 : index } ?? index
        return to.map { rank >= $0 ? rank + 1 : rank } ?? rank
    }

    /// How many more tabs the row shows than it has.
    var extra: Int { (to == nil ? 0 : 1) - (from == nil ? 0 : 1) }
}

/// A tab held over a window's row, or just let go: what that window draws.
struct TabDrag: Equatable {
    enum Phase { case held, dropped, cancelled }
    let tab: BrowserTab.ID
    let row: TabRowPlace.Kind
    /// Where it would land, counted without it; nil while it's out of this window's row.
    var to: Int?
    /// Let go or given up, the tab is already where it goes: only its picture still glides there.
    var phase = Phase.held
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
        return TabShift(from: ids.firstIndex(of: "t-\(drag.tab)"), to: drag.to)
    }

    /// A row slides as the tab moves over it, and back when it's given up. Dropped, the tab takes the place
    /// made for it: nothing moves.
    var rowSlide: Animation? { tabDrag.map { $0.phase != .dropped } == true ? .snappy(duration: 0.2) : nil }
}

extension View {
    /// A row of tabs, its first one at its left edge. Everything in it slides together.
    ///
    /// The animation is the row's own, not `withAnimation` where the drag changes: that one comes from outside
    /// SwiftUI's events, which can lose the change (see AppModel.stage).
    func tabRow(_ kind: TabRowPlace.Kind, pitch: CGFloat, size: CGSize, shift: TabShift, slide: Animation?) -> some View {
        padding(.trailing, CGFloat(shift.extra) * pitch)
            .background(GeometryReader { geo in
                Color.clear.preference(key: TabRowsKey.self, value: [kind: TabRowPlace(frame: geo.frame(in: .global), pitch: pitch, size: size)])
            })
            .animation(slide, value: shift)
    }

    /// What tells the browser where its rows are, on the whole strip: a tab held over it belongs to this window.
    func tabStripPlace() -> some View { modifier(TabStripPlace()) }

    /// A place in a row that moves aside.
    func tabSlot(_ index: Int, _ shift: TabShift, pitch: CGFloat) -> some View {
        offset(x: CGFloat(shift.slot(index) - index) * pitch)
    }

    /// A tab that can be picked up.
    func draggable(_ tab: BrowserTab) -> some View { modifier(DraggableTab(tab: tab)) }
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

private struct DraggableTab: ViewModifier {
    let tab: BrowserTab
    @Environment(Browser.self) private var browser
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        content
            .opacity(browser.tabDrag?.tab == tab.id ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            // Only the start: from there on the drag follows the mouse itself (TabPull), so it goes on whatever
            // happens to this view.
            .simultaneousGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged {
                TabPull.pickUp(tab, at: $0.startLocation, frame: frame, in: browser)
            })
    }
}

/// The floating copy of the tab held over this window's row, above everything in the window.
struct DragGhostLayer: View {
    @Environment(Browser.self) private var browser
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            if let drag = browser.tabDrag, drag.to != nil || drag.phase != .held, let tab = browser.tab(drag.tab) {
                let origin = geo.frame(in: .global).origin, picture = browser.tabPicture
                HStack(spacing: 10) {
                    Favicon(url: tab.address, title: tab.displayTitle)
                    if picture.width >= 72 {
                        Text(tab.displayTitle).font(.system(size: 13)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, picture.width >= 72 ? 10 : 0)
                .frame(width: picture.width, height: picture.height)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(scheme == .dark ? Color(white: 0.24) : Color.white)
                        .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
                )
                .offset(x: picture.minX - origin.x, y: picture.minY - origin.y)
                .animation(drag.phase == .held ? nil : .snappy(duration: TabPull.glide), value: picture)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
