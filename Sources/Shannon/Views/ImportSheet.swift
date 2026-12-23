import SwiftUI
import AtlastKit
import ShannonCore

/// Lists what was found in Terminal.app, grouped by folder, with checkboxes.
struct ImportSheet: View {
    let candidates: [ImportCandidate]
    let onImport: ([ImportCandidate]) -> Void
    let onCancel: () -> Void
    @State private var selected: Set<String>

    init(candidates: [ImportCandidate], onImport: @escaping ([ImportCandidate]) -> Void, onCancel: @escaping () -> Void) {
        self.candidates = candidates
        self.onImport = onImport
        self.onCancel = onCancel
        _selected = State(initialValue: Set(candidates.filter(\.selectedByDefault).map(\.id)))
    }

    var body: some View {
        DialogFrame("Bring your Terminal tabs over", width: 560, close: onCancel) {
            Text("Each one opens here in the same folder. A Claude session stops in Terminal and goes on here.")
                .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(TerminalImportPlan.groups(candidates), id: \.name) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.name).font(Look.bodyStrong).foregroundStyle(.look(Look.muted))
                            SettingsRows(group.members.map(\.id)) { id in if let c = group.members.first(where: { $0.id == id }) { row(c) } }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 360)
            .fixedSize(horizontal: false, vertical: true)
        } leading: {
            Button(selected.count == candidates.count ? "Pick none" : "Pick all") {
                selected = selected.count == candidates.count ? [] : Set(candidates.map(\.id))
            }
            .buttonStyle(.look(.quiet))
        } buttons: {
            Button("Cancel", action: onCancel).buttonStyle(.look)
            Button("Bring \(selected.count) over") { onImport(candidates.filter { selected.contains($0.id) }) }
                .buttonStyle(.look(.main))
                .disabled(selected.isEmpty)
        }
    }

    private func row(_ c: ImportCandidate) -> some View {
        Toggle(isOn: Binding(get: { selected.contains(c.id) },
                             set: { if $0 { selected.insert(c.id) } else { selected.remove(c.id) } })) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label(c)).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                Text(detail(c)).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(LookCheckStyle())
    }

    private func label(_ c: ImportCandidate) -> String {
        switch c.kind {
        case .claude(let ref, _, _): ref.title ?? "Claude Code"
        case .tmux(let session): session
        case .shell: c.tabTitle ?? c.folderName
        }
    }

    private func detail(_ c: ImportCandidate) -> String {
        let place = c.cwd.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? c.tty
        switch c.kind {
        case .claude(_, _, let busy):
            return (busy ? "Claude is working now. Bringing it over stops that. " : "A Claude session, in ") + (busy ? "In " : "") + place
        case .tmux: return "tmux, in " + place
        case .shell(let cmd):
            if let cmd, !cmd.isEmpty { return "A new terminal here, in \(place). “\(cmd)” stays in Terminal" }
            return "A new terminal, in " + place
        }
    }
}
