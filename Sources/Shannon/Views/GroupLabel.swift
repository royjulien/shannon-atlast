import AtlastKit
import ShannonCore
import SwiftUI

/// A group's name on its color, before its sessions. A click folds the group, two edit it, and it's what you drag to
/// move them all.
struct GroupLabel: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let group: TabGroup
    let count: Int
    let model: AppModel
    /// In the compact sidebar.
    var small = false
    @State private var over = false

    private var landing: DropSpot? { model.dragging.spot(in: windowID) }
    private var ink: Color { group.color.onColor }

    /// Folded, it says for its sessions that one has news: yellow when one asks for you.
    private var news: Color? {
        let inside = model.window(windowID)?.tabs(in: group.id).map(\.id) ?? []
        if inside.contains(where: model.attention.contains) { return Color(Theme.amber) }
        return inside.contains(where: model.activity.contains) ? ink : nil
    }

    var body: some View {
        words
            .foregroundStyle(ink)
            .padding(.horizontal, group.name.isEmpty ? 7 : small ? 6 : 9)
            .frame(maxWidth: 160, minHeight: (small ? 18 : 22) * scale, maxHeight: (small ? 18 : 22) * scale)
            .fixedSize()
            .background(group.color.color.opacity(over ? 0.85 : 1), in: .rect(cornerRadius: Look.small, style: .continuous))
            .overlay { if landing == .inGroup(group.id) { ring } }
            .padding(.horizontal, 4)
            .frame(height: small ? 22 : SessionStrip.itemHeight)
            .marksDrop(side, Color(Theme.blue))
            .contentShape(.rect)
            .onHover { over = $0 }
            // Dragging takes it from under the pointer, which nobody says.
            .onChange(of: model.dragging.thing) { over = false }
            .modifier(Presses(once: { withAnimation(.snappy(duration: 0.2)) { model.toggleCollapsed(group.id) } }, twice: { model.editingGroupID = group.id }))
            .popover(isPresented: editing, arrowEdge: .bottom) { GroupEditor(group: group, model: model) }
            .onDrag {
                model.pickUp(.group(group.id))
                return Movable.group(group.id).carried
            }
            .takesDrops(in: windowID, model, spot: spot)
            .contextMenu { GroupMenu(group: group, model: model) }
            .help((group.name.isEmpty ? "Group" : group.name) + ": click to collapse, double-click to edit")
    }

    private var words: some View {
        HStack(spacing: 4) {
            if group.name.isEmpty { dot(ink, 6) } else { Text(group.name).font(.system(size: 12 * scale, weight: .semibold)).lineLimit(1) }
            if group.isCollapsed {
                Text(count, format: .number).font(.system(size: 12 * scale, weight: .bold)).monospacedDigit()
                    .padding(.horizontal, 4)
                    .background(ink.opacity(0.25), in: .rect(cornerRadius: 5, style: .continuous))
                if let news { dot(news, 5) }
            }
        }
    }

    private func dot(_ color: Color, _ side: CGFloat) -> some View { Circle().fill(color).frame(width: side * scale, height: side * scale) }

    private var ring: some View {
        RoundedRectangle(cornerRadius: Look.small + 3, style: .continuous).strokeBorder(.look(Look.text), lineWidth: 2).padding(-3)
    }

    private var editing: Binding<Bool> {
        Binding { model.editingGroupID == group.id } set: { shown in
            if !shown, model.editingGroupID == group.id { model.editingGroupID = nil }
        }
    }

    /// The side of it where what's dragged would go.
    private var side: DropSpot.Side? {
        if case .besideGroup(group.id, let side) = landing { side } else { nil }
    }

    /// A chat goes in, but for the very start, which is before the group. A group goes to either side of it.
    private func spot(at point: CGPoint) -> DropSpot? {
        switch model.dragging.thing {
        case .tab: point.x < 10 ? .besideGroup(group.id, .before) : .inGroup(group.id)
        case .group(let other) where other != group.id: .besideGroup(group.id, point.x < 30 ? .before : .after)
        default: nil
        }
    }
}

/// One click and two on something you can also drag. The first of two counts as one, at once: waiting to know would
/// make every click late.
struct Presses: ViewModifier {
    let once: () -> Void
    let twice: () -> Void

    func body(content: Content) -> some View {
        content.onTapGesture(count: 2, perform: twice).handCursor().simultaneousGesture(TapGesture().onEnded(once))
    }
}

/// The same from the right-click menu.
struct GroupMenu: View {
    let group: TabGroup
    let model: AppModel

    var body: some View {
        Section {
            Button("Edit Group…") { model.editingGroupID = group.id }
            Button(group.isCollapsed ? "Expand Group" : "Collapse Group") { model.toggleCollapsed(group.id) }
            Menu("Color") {
                ForEach([GroupColor.light, GroupColor.deep], id: \.self) { shades in
                    Section { ForEach(shades, id: \.self, content: choice) }
                }
            }
        }
        Section {
            Button("Ungroup") { model.ungroup(group.id) }
            Button("Move Group to New Window") { model.openInNewWindow(.group(group.id)) }
        }
        Section { Button("Close Group") { model.closeGroup(group.id) } }
    }

    private func choice(_ color: GroupColor) -> some View {
        Button(color.displayName) { model.updateGroup(group.id) { $0.color = color } }
    }
}
