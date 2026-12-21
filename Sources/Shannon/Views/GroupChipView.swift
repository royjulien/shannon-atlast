import AppKit
import SwiftUI
import AtlastKit
import UniformTypeIdentifiers
import ShannonCore

/// The colored label in front of a group's tabs. Click collapses/expands,
/// double-click (or the context menu) edits name and color, drag moves the whole group.
struct GroupChipView: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let group: TabGroup
    let tabCount: Int
    let model: AppModel
    /// The sidebar's compact mode: a smaller chip.
    var compact = false

    @State private var hovering = false

    private var hint: DropTarget? {
        model.activeDropHint?.windowID == windowID ? model.activeDropHint?.target : nil
    }

    private var memberNeedsAttention: Bool {
        model.window(windowID)?.tabs(in: group.id).contains { model.attention.contains($0.id) } ?? false
    }

    private var memberHasActivity: Bool {
        model.window(windowID)?.tabs(in: group.id).contains { model.activity.contains($0.id) } ?? false
    }

    var body: some View {
        HStack(spacing: 4) {
            if group.name.isEmpty {
                Circle().fill(group.color.onColor).frame(width: 6 * scale, height: 6 * scale)
            } else {
                Text(group.name)
                    .font(.system(size: (compact ? 10 : 11) * scale, weight: .semibold))
                    .lineLimit(1)
            }
            if group.isCollapsed {
                Text("\(tabCount)")
                    .font(.system(size: 12 * scale, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 4)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(group.color.onColor.opacity(0.25)))
                if memberNeedsAttention || memberHasActivity {
                    Circle().fill(memberNeedsAttention ? Color(Theme.amber) : group.color.onColor)
                        .frame(width: 5 * scale, height: 5 * scale)
                }
            }
        }
        .foregroundStyle(group.color.onColor)
        .padding(.horizontal, group.name.isEmpty ? 7 : compact ? 6 : 9)
        .frame(height: (compact ? 15 : 20) * scale)
        .frame(maxWidth: 160)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: Theme.radius).fill(group.color.color.opacity(hovering ? 0.85 : 1)))
        .overlay {
            if hint == .intoGroup(group.id) {
                RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Color.primary.opacity(0.7), lineWidth: 2).padding(-3)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: compact ? 19 : StripMetrics.height - 8)
        .overlay(alignment: .leading) { if hint == .beforeGroup(group.id) { DropBar(color: Color(Theme.blue)) } }
        .overlay(alignment: .trailing) { if hint == .afterGroup(group.id) { DropBar(color: Color(Theme.blue)) } }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        // A drag moves views out from under the pointer without a hover-exit.
        .onChange(of: model.currentDrag) { _, _ in hovering = false }
        .onTapGesture(count: 2) { model.editingGroupID = group.id }
        .handCursor()
        .simultaneousGesture(TapGesture().onEnded {
            withAnimation(.snappy(duration: 0.2)) { model.toggleCollapsed(group.id) }
        })
        .popover(isPresented: Binding(
            get: { model.editingGroupID == group.id },
            set: { if !$0, model.editingGroupID == group.id { model.editingGroupID = nil } }
        ), arrowEdge: .bottom) {
            GroupEditor(group: group, windowID: windowID, model: model)
        }
        .onDrag {
            model.beginDrag(.group(group.id))
            return NSItemProvider(item: group.id.uuidString as NSString,
                                  typeIdentifier: UTType.shannonGroup.identifier)
        }
        .onDrop(of: [.shannonTab, .shannonGroup],
                delegate: StripDropDelegate(windowID: windowID, model: model) { point in
                    resolveDrop(at: point)
                })
        .contextMenu { GroupContextMenu(group: group, windowID: windowID, model: model) }
        .help(group.name.isEmpty ? "Group: click to collapse, double-click to edit" : "\(group.name): click to collapse, double-click to edit")
    }

    /// Tab: left edge = ungrouped before the group, rest = into the group.
    /// Group: left half = before, right half = after.
    private func resolveDrop(at point: CGPoint) -> DropTarget? {
        switch model.currentDrag {
        case .tab:
            return point.x < 10 ? .beforeGroup(group.id) : .intoGroup(group.id)
        case .group(let dragged):
            if dragged == group.id { return nil }
            return point.x < 30 ? .beforeGroup(group.id) : .afterGroup(group.id)
        case nil:
            return nil
        }
    }
}

struct GroupEditor: View {
    @Environment(\.interfaceScale) private var scale
    let group: TabGroup
    let windowID: UUID
    let model: AppModel
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Name this group", text: $name)
                .textFieldStyle(FieldStyle())
                .focused($focused)
                .onSubmit { commit(); model.editingGroupID = nil }
                .onChange(of: name) { _, _ in commit() }
            VStack(alignment: .leading, spacing: 7) { ForEach([GroupColor.light, GroupColor.deep], id: \.self) { row in HStack(spacing: 7) {
                ForEach(row, id: \.self) { c in
                    Button { model.updateGroup(group.id) { $0.color = c } } label: {
                        Circle().fill(c.color)
                            .frame(width: 18 * scale, height: 18 * scale)
                            .overlay {
                                if c == group.color {
                                    Image(systemName: "checkmark").font(.system(size: 9 * scale, weight: .bold))
                                        .foregroundStyle(c.onColor)
                                }
                            }
                    }
                    .buttonStyle(.pointer)
                    .help(c.displayName)
                }
            } } }
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                EditorAction("New Tab in Group", "plus") {
                    model.editingGroupID = nil; model.newTab(inGroup: group.id)
                }
                EditorAction("Ungroup", "rectangle.dashed") { model.editingGroupID = nil; model.ungroup(group.id) }
                EditorAction("Move Group to New Window", "macwindow.badge.plus") {
                    model.editingGroupID = nil; model.moveGroupToNewWindow(group.id)
                }
                EditorAction("Close Group", "xmark", role: .destructive) {
                    model.editingGroupID = nil; model.closeGroup(group.id)
                }
            }
        }
        .padding(12)
        .frame(width: 260 * scale)
        .onAppear { name = group.name; focused = true }
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed != group.name { model.updateGroup(group.id) { $0.name = trimmed } }
    }
}

private struct EditorAction: View {
    @Environment(\.interfaceScale) private var scale
    let title: String
    let icon: String
    var role: ButtonRole?
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, _ icon: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.role = role; self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4).padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.pointer)
        .foregroundStyle(role == .destructive ? Color.look(Look.danger) : Color.primary)
        .onHover { hovering = $0 }
    }
}

struct GroupContextMenu: View {
    @Environment(\.interfaceScale) private var scale
    let group: TabGroup
    let windowID: UUID
    let model: AppModel

    var body: some View {
        Button("Edit Group…") { model.editingGroupID = group.id }
        Button(group.isCollapsed ? "Expand Group" : "Collapse Group") { model.toggleCollapsed(group.id) }
        Menu("Color") {
            ForEach(GroupColor.light, id: \.self) { c in
                Button(c.displayName) { model.updateGroup(group.id) { $0.color = c } }
            }
            Divider()
            ForEach(GroupColor.deep, id: \.self) { c in
                Button(c.displayName) { model.updateGroup(group.id) { $0.color = c } }
            }
        }
        Divider()
        Button("Ungroup") { model.ungroup(group.id) }
        Button("Move Group to New Window") { model.moveGroupToNewWindow(group.id) }
        Divider()
        Button("Close Group") { model.closeGroup(group.id) }
    }
}
