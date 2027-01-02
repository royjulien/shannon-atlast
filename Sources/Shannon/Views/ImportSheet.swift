import SwiftUI
import AtlastKit
import ShannonCore

/// The tabs open in Terminal, folder by folder, to pick those that come over.
struct ImportSheet: View {
    let tabs: [TerminalAppTab]
    /// With the ones you picked; nil: none, after all.
    let done: ([TerminalAppTab]?) -> Void
    @State private var picked: Set<TerminalAppTab.ID>

    init(_ tabs: [TerminalAppTab], done: @escaping ([TerminalAppTab]?) -> Void) {
        (self.tabs, self.done) = (tabs, done)
        picked = Set(tabs.lazy.filter(\.comesByDefault).map(\.id))
    }

    private var allPicked: Bool { picked.count == tabs.count }

    var body: some View {
        DialogFrame("Bring your Terminal tabs over", width: 560, close: { done(nil) }) {
            Text("Each one opens here in the same folder. A Claude session stops in Terminal and goes on here.")
                .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            ScrollView { folders }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 360)
                .fixedSize(horizontal: false, vertical: true)
        } leading: {
            Button(allPicked ? "Pick none" : "Pick all") { picked = allPicked ? [] : Set(tabs.map(\.id)) }.buttonStyle(.look(.quiet))
        } buttons: {
            Button("Cancel") { done(nil) }.buttonStyle(.look)
            Button("Bring \(picked.count) over") { done(tabs.filter { picked.contains($0.id) }) }.buttonStyle(.look(.main)).disabled(picked.isEmpty)
        }
    }

    private var folders: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(TerminalAppTab.byFolder(tabs), id: \.name) { folder in
                VStack(alignment: .leading, spacing: 8) {
                    Text(folder.name).font(Look.bodyStrong).foregroundStyle(.look(Look.muted))
                    SettingsRows(folder.tabs.map(\.id)) { id in
                        folder.tabs.first { $0.id == id }.map { ImportRow(tab: $0, picked: $picked[contains: id]) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ImportRow: View {
    let tab: TerminalAppTab
    @Binding var picked: Bool

    var body: some View {
        Toggle(isOn: $picked) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                Text(whatHappens).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(LookCheckStyle())
    }

    private var name: String {
        if case .claude(let chat, _, _) = tab.content { return chat.title ?? "Claude Code" }
        return tab.name ?? tab.folderName
    }

    private var whatHappens: String {
        let place = tab.folder.map(Folder.short) ?? tab.tty
        return switch tab.content {
        case .claude(_, _, working: true): "Claude is working now. Bringing it over stops that. In \(place)"
        case .claude: "A Claude session, in \(place)"
        case .tmux: "tmux, in \(place)"
        case .shell(let running?) where !running.isEmpty: "A new terminal here, in \(place). “\(running)” stays in Terminal"
        case .shell: "A new terminal, in \(place)"
        }
    }
}

private extension Set {
    /// Whether something is in it, as a switch can be bound to.
    subscript(contains one: Element) -> Bool {
        get { contains(one) }
        set { if newValue { insert(one) } else { remove(one) } }
    }
}
