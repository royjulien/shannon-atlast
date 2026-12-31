import AtlastKit
import ShannonCore
import SwiftUI

/// A group's name, its color, and what to do with all of it.
struct GroupEditor: View {
    let group: TabGroup
    let model: AppModel
    @State private var name: String
    @FocusState private var writing: Bool

    init(group: TabGroup, model: AppModel) {
        (self.group, self.model) = (group, model)
        _name = State(initialValue: group.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                LookField("Name this group", text: $name, height: Look.button, focus: $writing) { leave {} }
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach([GroupColor.light, GroupColor.deep], id: \.self) { shades in
                        GridRow { ForEach(shades, id: \.self, content: swatch) }
                    }
                }
            }
            .padding(10)
            LookRule()
            LookMenuRow("New session in it", symbol: "plus") { leave { model.newSession(inGroup: group.id) } }
            LookMenuRow("Ungroup", symbol: "rectangle.dashed") { leave { model.ungroup(group.id) } }
            LookMenuRow("Move it to a new window", symbol: "macwindow.badge.plus") { leave { model.openInNewWindow(.group(group.id)) } }
            LookMenuRow("Close its sessions", symbol: "xmark") { leave { model.closeGroup(group.id) } }
        }
        .padding(6)
        .frame(width: 292)
        .background(.look(Look.card))
        .onAppear { writing = true }
        // Kept as you type: there's nothing to press.
        .onChange(of: name.trimmingCharacters(in: .whitespaces)) { _, name in model.updateGroup(group.id) { $0.name = name } }
    }

    private func swatch(_ color: GroupColor) -> some View {
        ColorSwatch(color: color, on: color == group.color) { model.updateGroup(group.id) { $0.color = color } }
    }

    private func leave(_ then: () -> Void) {
        model.editingGroupID = nil
        then()
    }
}

/// A color to pick, with a ring round the one it has.
struct ColorSwatch: View {
    let color: GroupColor
    let on: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            Circle().fill(color.color).padding(4)
                .overlay(Circle().strokeBorder(.look(Look.text), lineWidth: 2).opacity(on ? 1 : 0))
                .frame(width: Look.target, height: Look.target).contentShape(.circle)
        }
        .buttonStyle(.pointer)
        .help(color.displayName)
        .accessibilityLabel(color.displayName)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
