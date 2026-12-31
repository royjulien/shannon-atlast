import AtlastKit
import ShannonCore
import SwiftUI

/// The sessions in a row over the chat, for who wants them there and not on the left (Settings): each group's name, then
/// its sessions, then the rest.
struct SessionStrip: View {
    let windowID: UUID
    let model: AppModel
    @State private var room: CGFloat = 0

    nonisolated static let height: CGFloat = 36
    /// What's in the row stands on the page's edge, a little below the top.
    nonisolated static let itemHeight = height - 4

    var body: some View {
        let window = model.window(windowID), pieces = Piece.all(of: window), front = window?.activeTabID
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                StripRow(room: room) {
                    ForEach(pieces) { piece in
                        view(piece, front: front).layoutValue(key: StripRow.Share.self, value: piece.share)
                    }
                }
                .background { end }
                .animation(.snappy(duration: 0.18), value: pieces)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
            .onChange(of: front) { _, front in withAnimation { scroller.scrollTo(front) } }
            // Less room (a page came beside it, a smaller window): the one you're on stays in view.
            // Once the change of view has settled, as the tabs have to be laid out in it first.
            .task(id: room) {
                guard (try? await Task.sleep(for: .milliseconds(280))) != nil else { return }
                scroller.scrollTo(model.window(windowID)?.activeTabID)
            }
        }
        .frame(height: Self.height)
    }

    @ViewBuilder private func view(_ piece: Piece, front: UUID?) -> some View {
        switch piece {
        case .label(let group, let count):
            GroupLabel(windowID: windowID, group: group, count: count, model: model).id(group.id)
        case .session(let tab, let group, _):
            SessionTab(windowID: windowID, tab: tab, group: group, inFront: tab.id == front, model: model).id(tab.id)
        case .plus(nil):
            StripPlus(color: nil, help: "New terminal (⌥⌘T)") { model.newTab(in: windowID, besideActive: false) }
        case .plus(let group?):
            StripPlus(color: group.color.color, help: "New session in \(group.name.isEmpty ? "this group" : group.name)") { model.newSession(inGroup: group.id) }
        }
    }

    /// Behind it all, and after the last one: two clicks start a terminal, and a chat dropped there goes last.
    private var end: some View {
        Color.clear.contentShape(.rect)
            .marksDrop(model.dragging.spot(in: windowID) == .atEnd ? .before : nil, Color(Theme.blue))
            .onTapGesture(count: 2) { model.newTab(in: windowID, besideActive: false) }
            .takesDrops(in: windowID, model) { _ in .atEnd }
    }
}

/// What the row is made of, from left to right.
private enum Piece: Identifiable, Equatable {
    case label(TabGroup, count: Int)
    /// `apart`: the first after a group it isn't in.
    case session(TerminalTab, in: TabGroup?, apart: Bool)
    /// A new one in that group, or in none.
    case plus(TabGroup?)

    var id: String {
        switch self {
        case .label(let group, _): "label \(group.id)"
        case .session(let tab, _, _): tab.id.uuidString
        case .plus(let group): "plus " + (group?.id.uuidString ?? "")
        }
    }

    var share: StripRow.Part? {
        guard case .session(let tab, _, let apart) = self else { return nil }
        // Split, it grows to show each of its panes.
        return .init(of: 1 + 0.75 * CGFloat(tab.paneIDs.count - 1), before: apart ? 10 : 0)
    }

    static func all(of window: WindowLayout?) -> [Piece] {
        var pieces: [Piece] = [], group: TabGroup?, afterGroup = false
        func finish() {
            guard let done = group else { return }
            if !done.isCollapsed { pieces.append(.plus(done)) }
            (group, afterGroup) = (nil, true)
        }
        for item in window?.items ?? [] {
            switch item {
            case .header(let next, let count):
                finish()
                group = next
                pieces.append(.label(next, count: count))
            case .tab(let tab):
                if tab.groupID != group?.id { finish() }
                pieces.append(.session(tab, in: group, apart: group == nil && afterGroup))
                if group == nil { afterGroup = false }
            }
        }
        finish()
        return pieces + [.plus(nil)]
    }
}

/// Names and buttons at their own size, and the sessions with what's left between them, down to the width a name can
/// still be told by. More than fit scroll.
private struct StripRow: Layout {
    struct Part { var of: CGFloat, before: CGFloat }
    struct Share: LayoutValueKey { static let defaultValue: Part? = nil }

    let room: CGFloat
    private static let edge: CGFloat = 6, gap: CGFloat = 2, one: ClosedRange<CGFloat> = 116...220

    private func widths(_ views: Subviews) -> [CGFloat] {
        let parts = views.map { $0[Share.self] }
        let own = zip(views, parts).map { view, part in part?.before ?? view.sizeThatFits(.unspecified).width }
        let left = room - 2 * Self.edge - Self.gap * CGFloat(views.count - 1) - own.reduce(0, +)
        let shares = parts.reduce(0) { $0 + ($1?.of ?? 0) }
        let width = min(max(left / max(shares, 1), Self.one.lowerBound), Self.one.upperBound)
        return zip(own, parts).map { own, part in part.map { $0.of * width } ?? own }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let before = subviews.reduce(0) { $0 + ($1[Share.self]?.before ?? 0) }
        let all = widths(subviews).reduce(0, +) + before + Self.gap * CGFloat(max(subviews.count - 1, 0)) + Self.edge
        return CGSize(width: max(all, room), height: proposal.height ?? SessionStrip.height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var x = bounds.minX + Self.edge
        for (view, width) in zip(subviews, widths(subviews)) {
            x += view[Share.self]?.before ?? 0
            view.place(at: CGPoint(x: x, y: bounds.maxY), anchor: .bottomLeading, proposal: .init(width: width, height: SessionStrip.itemHeight))
            x += width + Self.gap
        }
    }
}

/// Starts one more: in a group, small and in its color.
private struct StripPlus: View {
    @Environment(\.interfaceScale) private var scale
    let color: Color?
    let help: String
    let action: () -> Void
    @State private var over = false

    var body: some View {
        let side: CGFloat = color == nil ? 24 : 18
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: (color == nil ? 12 : 11) * scale, weight: color == nil ? .medium : .semibold))
                .foregroundStyle(color ?? Color(Theme.textMuted))
                .frame(width: side * scale, height: side * scale)
                .background {
                    if over { RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(color.map { AnyShapeStyle($0.opacity(0.2)) } ?? AnyShapeStyle(.look(Look.on))) }
                }
                .frame(width: color == nil ? 32 : 22, height: SessionStrip.itemHeight)
        }
        .buttonStyle(.pointer)
        .onHover { over = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
