import SwiftUI

// Dragging tabs: within a list, and between lists (pinned tabs, the sidebar, a group's panel, the top bar).
//
// Lists report where they are and how their items are laid out. While a tab is dragged, a floating copy
// follows the pointer, the tab's own row is hidden, and the rows of the list under the pointer slide apart
// to show where it would land. Nothing in the tab list changes until it's let go.

/// How a list lays out its items, from its top-left corner.
enum SlotLayout: Equatable {
    case column(pitch: CGFloat, size: CGSize)
    case row(pitch: CGFloat, size: CGSize)
    case grid(columns: Int, cell: CGSize, spacing: CGFloat)

    func origin(_ index: Int) -> CGPoint {
        switch self {
        case .column(let pitch, _): CGPoint(x: 0, y: CGFloat(index) * pitch)
        case .row(let pitch, _): CGPoint(x: CGFloat(index) * pitch, y: 0)
        case .grid(let columns, let cell, let spacing):
            CGPoint(x: CGFloat(index % columns) * (cell.width + spacing), y: CGFloat(index / columns) * (cell.height + spacing))
        }
    }

    var size: CGSize {
        switch self {
        case .column(_, let size), .row(_, let size): size
        case .grid(_, let cell, _): cell
        }
    }

    /// The slot a point (in the list's own coordinates) falls in, among `count` slots.
    func index(at point: CGPoint, count: Int) -> Int {
        let raw: Int
        switch self {
        case .column(let pitch, _): raw = Int((point.y / pitch).rounded(.down))
        case .row(let pitch, _): raw = Int((point.x / pitch).rounded(.down))
        case .grid(let columns, let cell, let spacing):
            let column = min(max(Int((point.x / (cell.width + spacing)).rounded(.down)), 0), columns - 1)
            let row = max(Int((point.y / (cell.height + spacing)).rounded(.down)), 0)
            raw = row * columns + column
        }
        return min(max(raw, 0), max(count - 1, 0))
    }

    /// The area a list takes with `count` items, plus one more slot so a tab can be dropped at the end.
    func extent(count: Int) -> CGSize {
        let last = origin(max(count, 0))
        return CGSize(width: max(last.x + size.width, size.width), height: max(last.y + size.height, size.height))
    }
}

struct DragList: Equatable {
    let id: String
    var frame: CGRect
    var layout: SlotLayout
    var count: Int
}

struct DragListsKey: PreferenceKey {
    static let defaultValue: [String: DragList] = [:]
    static func reduce(value: inout [String: DragList], nextValue: () -> [String: DragList]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks the view as a list tabs can be dragged in and dropped on. Its first item sits at its top-left.
    func dragList(_ id: String, layout: SlotLayout, count: Int) -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: DragListsKey.self,
                                   value: [id: DragList(id: id, frame: geo.frame(in: .global), layout: layout, count: count)])
        })
    }

    /// An item of a drag list: it can be picked up (unless `draggable` is false) and slides aside for others.
    func dragItem(_ item: String, list: String, index: Int, draggable: Bool = true) -> some View {
        modifier(DragItem(item: item, list: list, index: index, draggable: draggable))
    }
}

/// A tab (or a sidebar group) being dragged.
struct TabDrag: Equatable {
    /// "t-<tab id>" or "g-<group id>".
    let item: String
    let source: String
    let from: Int
    /// The list under the pointer; nil when it's outside every list.
    var target: String?
    /// Where it would land in the target list, counted without the dragged item.
    var to: Int
    /// Held over a group's row in the sidebar: dropping adds it to the group.
    var intoGroup: String?
    var location: CGPoint
    let grab: CGSize
    let size: CGSize
    /// Where the dragged item sat in its window when picked up.
    let origin: CGPoint
    /// Another window's tab over this window.
    var foreign = false
    /// Out of every Atlast window: let go, it opens in a window of its own.
    var outside = false
    /// Out of its window (over another one, or none): its own list closes up behind it.
    var away = false
    /// Let go and gliding into place.
    var settling = false

    var isGroup: Bool { item.hasPrefix("g-") }
    var center: CGPoint { CGPoint(x: location.x - grab.width + size.width / 2, y: location.y - grab.height + size.height / 2) }
}

extension Browser {
    func tab(forItem item: String) -> BrowserTab? {
        currentProfile.tabs.first { "t-\($0.id)" == item }
            ?? tabLists.lazy.flatMap(\.tabs).first { "t-\($0.id)" == item }
    }

    func dragChanged(item: String, list: String, index: Int, frame: CGRect, start: CGPoint, location: CGPoint) {
        if tabDrag?.item != item { clearStaleDrag() }
        if tabDrag == nil {
            tabDrag = TabDrag(item: item, source: list, from: index, target: list, to: index, location: location,
                              grab: CGSize(width: start.x - frame.minX, height: start.y - frame.minY),
                              size: frame.size, origin: frame.origin)
        }
        guard var drag = tabDrag, drag.item == item, !drag.settling else { return }
        drag.location = location
        if dragAcrossWindows(&drag) {
            if drag.target != tabDrag?.target { withAnimation(.snappy(duration: 0.2)) { tabDrag = drag } } else { tabDrag = drag }
            return
        }
        let (target, to, into) = dropTarget(for: drag)
        let moved = target != drag.target || to != drag.to || into != drag.intoGroup
        drag.target = target
        drag.to = to
        drag.intoGroup = into
        if moved {
            withAnimation(.snappy(duration: 0.2)) { tabDrag = drag }
        } else {
            tabDrag = drag
        }
    }

    func dragEnded() {
        guard var drag = tabDrag, !drag.settling, !drag.foreign else { return }
        if dragPeer != nil || drag.outside {
            let moved = finishDragAcrossWindows(drag)
            if moved {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { tabDrag = nil }
                return
            }
        }
        TearOffGhost.shared.hide()
        // Going nowhere (say, onto another profile's window): back to its place.
        drag.away = false
        drag.outside = false
        drag.settling = true
        // Glide to the slot it will take (back to where it came from if dropped outside every list).
        let list = drag.target.flatMap { dragLists[$0] } ?? dragLists[drag.source]
        var landing = drag.location
        if let list {
            let index = drag.target == nil ? drag.from : drag.to
            let origin = list.layout.origin(index)
            landing = CGPoint(x: list.frame.minX + origin.x + drag.grab.width, y: list.frame.minY + origin.y + drag.grab.height)
        }
        drag.location = landing
        withAnimation(.snappy(duration: 0.18)) { tabDrag = drag }
        // Finished on a timer rather than on the animation's completion, which doesn't always come (when
        // nothing on screen moves, or the list it came from has gone); a drag left hanging would block
        // hovering and every later drag.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(190))
            guard let self, self.tabDrag?.item == drag.item, self.tabDrag?.settling == true else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.drop(drag)
                self.tabDrag = nil
            }
        }
    }

    /// A drag that is still recorded although the mouse button is up (its gesture never ended): dropped
    /// without moving anything. Returns whether there's no drag left.
    @discardableResult
    func clearStaleDrag() -> Bool {
        guard let drag = tabDrag else { return true }
        guard !drag.settling, NSEvent.pressedMouseButtons & 1 == 0 else { return false }
        tabDrag = nil
        return true
    }

    /// Mouse released somewhere the gesture didn't see (its view went away): finish anyway.
    func dragMouseUp() {
        guard let drag = tabDrag, !drag.settling, !drag.foreign else { return }
        DispatchQueue.main.async { [weak self] in
            if self?.tabDrag?.settling == false { self?.dragEnded() }
        }
    }

    /// How far an item moves aside while something is dragged.
    func slotOffset(list: String, index: Int) -> CGSize {
        guard let drag = tabDrag, let layout = dragLists[list]?.layout else { return .zero }
        let isSource = drag.source == list
        if isSource && index == drag.from { return .zero }
        let rank = isSource && index > drag.from ? index - 1 : index
        let gap: Int?
        if drag.target == list && drag.intoGroup == nil {
            gap = drag.to
        } else if isSource && drag.away {
            gap = nil
        } else if isSource && (drag.target == nil || drag.intoGroup != nil) {
            gap = drag.from
        } else {
            gap = nil
        }
        let slot = gap.map { rank >= $0 ? rank + 1 : rank } ?? rank
        let to = layout.origin(slot), from = layout.origin(index)
        return CGSize(width: to.x - from.x, height: to.y - from.y)
    }

    // MARK: Working out the drop

    private func accepts(_ list: String, _ drag: TabDrag) -> Bool {
        if drag.isGroup { return list == "side" }
        if list.hasPrefix("group-") { return true }
        return true
    }

    func dropTarget(for drag: TabDrag) -> (String?, Int, String?) {
        let point = drag.center
        func area(_ list: DragList, margin: CGFloat) -> CGRect {
            let extent = list.layout.extent(count: list.id == drag.source ? list.count - 1 : list.count)
            return CGRect(origin: list.frame.origin, size: extent).insetBy(dx: -margin, dy: -margin)
        }
        // A group's panel sits over the page, beside the sidebar: it comes first. Then a list the point is
        // squarely in wins over one it's only near (the pinned tiles sit right above the sidebar's rows).
        var best: DragList?
        var bestRank = Int.max
        for list in dragLists.values where accepts(list.id, drag) && area(list, margin: 12).contains(point) {
            let rank = (list.id.hasPrefix("group-") ? 0 : 2) + (area(list, margin: 0).contains(point) ? 0 : 1)
            if rank < bestRank { best = list; bestRank = rank }
        }
        if let list = best {
            let isSource = list.id == drag.source
            let slots = isSource ? list.count : list.count + 1
            let local = CGPoint(x: point.x - list.frame.minX, y: point.y - list.frame.minY)
            if list.id == "side" {
                let (to, into) = sideSlot(local, list: list, drag: drag)
                return ("side", to, into)
            }
            return (list.id, list.layout.index(at: local, count: slots), nil)
        }
        return (nil, drag.to, nil)
    }

    /// In the sidebar a tab held over the middle of a group's row goes into the group; nearer the row's
    /// edges it goes above or below it.
    private func sideSlot(_ point: CGPoint, list: DragList, drag: TabDrag) -> (Int, String?) {
        guard case .column(let pitch, let size) = list.layout else { return (0, nil) }
        let items = sideItems(currentProfile).filter { $0.id != drag.item }
        let gap = drag.target == "side" && drag.intoGroup == nil ? drag.to : (drag.source == "side" ? drag.from : items.count)
        var count = 0
        for (rank, item) in items.enumerated() {
            let top = CGFloat(rank >= gap ? rank + 1 : rank) * pitch
            if case .group(let group, _) = item, !drag.isGroup {
                let into = (top + size.height * 0.3)...(top + size.height * 0.7)
                if into.contains(point.y) { return (drag.to, group.id) }
                if point.y > top + size.height * 0.7 { count += 1 }
            } else if point.y > top + size.height / 2 {
                count += 1
            }
        }
        return (min(count, items.count), nil)
    }

    // MARK: Dropping

    func drop(_ drag: TabDrag) {
        if let group = drag.intoGroup {
            if let tab = tab(forItem: drag.item) {
                tab.pinned = false
                add(tab, to: group, animated: false)
            }
            return
        }
        guard let target = drag.target, !(target == drag.source && drag.to == drag.from) else { return }
        if drag.isGroup {
            placeSideItem(drag.item, at: drag.to)
            return
        }
        guard let tab = tab(forItem: drag.item) else { return }
        switch target {
        case "pins", "pins-top": placePinned(tab, at: drag.to)
        case "side": placeSideItem(drag.item, at: drag.to)
        case "top": placeTop(tab, at: drag.to)
        default:
            if target.hasPrefix("group-") { placeInGroup(tab, String(target.dropFirst(6)), at: drag.to) }
        }
    }
}

private struct DragItem: ViewModifier {
    let item: String
    let list: String
    let index: Int
    let draggable: Bool
    @Environment(Browser.self) private var browser
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        let dragged = browser.tabDrag?.item == item
        content
            .opacity(dragged ? 0 : 1)
            .offset(browser.slotOffset(list: list, index: index))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged {
                        browser.dragChanged(item: item, list: list, index: index, frame: frame, start: $0.startLocation, location: $0.location)
                    }
                    .onEnded { _ in browser.dragEnded() },
                isEnabled: draggable
            )
    }
}

/// The floating copy of the dragged tab, above everything in the window.
struct DragGhostLayer: View {
    @Environment(Browser.self) private var browser
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            if let drag = browser.tabDrag {
                let window = geo.frame(in: .global)
                ghost(drag)
                    .frame(width: drag.size.width, height: drag.size.height)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(scheme == .dark ? Color(white: 0.24) : Color.white)
                            .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
                    )
                    // Over a group's row it shrinks and fades so the row (and its highlight) shows through.
                    .scaleEffect(drag.intoGroup == nil ? 1 : drag.settling ? 0.6 : 0.85)
                    .opacity(drag.intoGroup == nil ? 1 : drag.settling ? 0 : 0.6)
                    .offset(x: drag.location.x - drag.grab.width - window.minX,
                            y: drag.location.y - drag.grab.height - window.minY)
            }
        }
        .allowsHitTesting(false)
    }

    /// The dragged group, here or in the window it's coming from.
    private func groupAnywhere(_ id: String) -> (TabGroup, Profile)? {
        for profile in [browser.currentProfile] + browser.tabLists {
            if let group = browser.group(id, in: profile) { return (group, profile) }
        }
        return nil
    }

    @ViewBuilder private func ghost(_ drag: TabDrag) -> some View {
        if drag.isGroup, let (group, profile) = groupAnywhere(String(drag.item.dropFirst(2))) {
            let count = browser.members(of: group.id, in: profile).count
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4.5).fill(group.tint).frame(width: 16, height: 16)
                if drag.size.width >= 72 {
                    Text(group.title(count: count)).font(.system(size: 13)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, drag.size.width >= 72 ? 10 : 0)
        } else if let tab = browser.tab(forItem: drag.item) {
            HStack(spacing: 10) {
                Favicon(url: tab.address, title: tab.displayTitle)
                if drag.size.width >= 72 {
                    Text(tab.displayTitle).font(.system(size: 13)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, drag.size.width >= 72 ? 10 : 0)
        }
    }
}
