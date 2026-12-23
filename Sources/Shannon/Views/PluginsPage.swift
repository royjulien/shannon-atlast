import SwiftUI
import AtlastKit
import ShannonCore

// MARK: - Plugins

/// What Claude has, on or off; what it can get, the most used first.
struct PluginsPage: View {
    let windowID: UUID
    let model: AppModel
    @State private var query = ""
    /// Past "No plugins yet".
    @State private var looking = false
    private var shelf: PluginShelf { .shared }

    var body: some View {
        if shelf.loading && !shelf.loadedOnce {
            VStack(spacing: 0) { PlaceBar(title: "Plugins", ai: .claude) { EmptyView() }; PlaceLooking(words: "Loading plugins…") }
        } else if !looking, shelf.installed.isEmpty, shelf.problem == nil, !shelf.changedSince {
            VStack(spacing: 0) {
                PlaceBar(title: "Plugins", ai: .claude) { EmptyView() }
                LookEmpty("No plugins yet", "A plugin teaches Claude a new skill or lets it use another app.", symbol: "powerplug") {
                    Button("See what you can add") { looking = true }.buttonStyle(.look(.main))
                }
            }
        } else {
            let words = query.trimmingCharacters(in: .whitespaces)
            let installed = shelf.installed.filter { matches($0.name, $0.description, words) }
            let offered = Array(shelf.offered.filter { matches($0.name, $0.description, words) }.prefix(words.isEmpty ? 30 : 60))
            PlacePage(title: "Plugins", intro: "A plugin teaches Claude a new skill or lets it use another app.", ai: .claude, width: 760) {
                PlaceSearch(prompt: "Search", text: $query)
            } content: {
                if let problem = shelf.problem {
                    PlaceNote(symbol: "exclamationmark.triangle", tint: Look.danger, words: problem) { Button("Try again") { shelf.load() } }
                }
                if shelf.changedSince {
                    PlaceNote(symbol: "info.circle", tint: Look.muted, words: "Start a new session to use what you changed.") {
                        Button("New session") { model.newSession(in: windowID) }
                    }
                }
                if !shelf.installed.isEmpty {
                    PlaceHeading(title: "Yours")
                    if installed.isEmpty { none("None of yours match “\(words)”.") }
                    else { PlaceList(items: installed) { InstalledRow(plugin: $0, windowID: windowID, model: model) } }
                }
                if shelf.loadedOnce, shelf.problem == nil || !shelf.offered.isEmpty {
                    PlaceHeading(title: "You can add").padding(.top, shelf.installed.isEmpty ? 0 : 8)
                    if offered.isEmpty { none(words.isEmpty ? "Nothing more to add." : "Nothing matches “\(words)”.") }
                    else { PlaceList(items: offered) { OfferedRow(plugin: $0, windowID: windowID, model: model) } }
                }
            }
        }
    }

    private func none(_ words: String) -> some View { Text(words).font(Look.body).foregroundStyle(.look(Look.muted)).padding(.top, 10) }

    private func matches(_ name: String, _ description: String?, _ words: String) -> Bool {
        words.isEmpty || name.localizedCaseInsensitiveContains(words) || (description?.localizedCaseInsensitiveContains(words) ?? false)
    }
}

private struct PluginIcon: View {
    var on = true
    var body: some View { Image(systemName: "puzzlepiece.extension").font(.system(size: 15)).foregroundStyle(.look(on ? Look.text : Look.faint)) }
}

private struct InstalledRow: View {
    let plugin: PluginShelf.Installed
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let busy = PluginShelf.shared.busy.contains(plugin.id)
        // One a project turned on is that project's to change.
        let yours = plugin.scope == "user"
        PlaceRow(title: PluginShelf.displayName(plugin.name), detail: plugin.description ?? plugin.marketplace, dimmed: !plugin.enabled) {
            PluginIcon(on: plugin.enabled)
        } trailing: {
            if busy { ProgressView().controlSize(.small) }
            if yours { LookMenu("ellipsis", "More for \(PluginShelf.displayName(plugin.name))", size: 14) { Button("Remove…") { confirmRemove() } } }
            Toggle(PluginShelf.displayName(plugin.name), isOn: Binding(get: { plugin.enabled }, set: { PluginShelf.shared.setEnabled(plugin, $0) }))
                .toggleStyle(LookSwitchStyle()).disabled(busy || !yours).padding(.trailing, 6)
        }
        .help(yours ? plugin.id : "\(plugin.id)\nSet by a project: change it in that project with /plugin")
        .contextMenu {
            if yours {
                Button(plugin.enabled ? "Turn Off" : "Turn On") { PluginShelf.shared.setEnabled(plugin, !plugin.enabled) }
                Divider()
                Button("Remove…") { confirmRemove() }
            }
        }
    }

    private func confirmRemove() {
        Task {
            if await Dialogs.shared.confirm("Remove \(PluginShelf.displayName(plugin.name))?", "Claude stops using it in new sessions. You can add it again from Plugins.",
                                            action: "Remove", danger: true, in: model.nsWindow(windowID)) {
                PluginShelf.shared.remove(plugin)
            }
        }
    }
}

private struct OfferedRow: View {
    let plugin: PluginShelf.Offered
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let busy = PluginShelf.shared.busy.contains(plugin.id)
        PlaceRow(title: PluginShelf.displayName(plugin.name), detail: plugin.description.isEmpty ? plugin.marketplace : plugin.description) {
            PluginIcon()
        } trailing: {
            if busy { ProgressView().controlSize(.small) }
            Button(busy ? "Adding…" : "Add") { add() }.buttonStyle(.look(.plain, height: 28)).disabled(busy).padding(.trailing, 6)
                .accessibilityLabel("Add \(PluginShelf.displayName(plugin.name))")
        }
        .help(plugin.installs > 0 ? "\(plugin.id)\nAdded \(plugin.installs.formatted()) times" : plugin.id)
    }

    private func add() {
        PluginShelf.shared.install(plugin) { command in
            // The marketplace wants you to approve something first: finish in a session, where it asks.
            model.runInNewSession(command, in: windowID)
        }
    }
}
