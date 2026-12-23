import SwiftUI
import AtlastKit

/// Settings › Commands: what you keep to run with one click, from the + beside your message or from ⌘K. Made and
/// changed right here.
struct CommandsPanel: View {
    let windowID: UUID
    let model: AppModel
    let commands: QuickCommands

    @State private var editing: UUID?
    @State private var adding = false

    var body: some View {
        if commands.items.isEmpty, !adding {
            LookEmpty("No commands yet", "Keep a command you often type here and run it with one click.", symbol: "bolt") {
                Button("Add a command") { adding = true }.buttonStyle(.look(.main))
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Run one from the + beside your message, or from Search.").font(Look.body).foregroundStyle(.look(Look.muted)).padding(.top, -8)
                    if !commands.items.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(commands.items) { command in
                                if command.id != commands.items.first?.id { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
                                if editing == command.id {
                                    CommandForm(command: command, save: { commands.update($0); editing = nil }, cancel: { editing = nil })
                                } else {
                                    CommandRow(command: command, isFirst: command.id == commands.items.first?.id, isLast: command.id == commands.items.last?.id,
                                               run: { use(command) }, type: { use(command, pressReturn: false) },
                                               edit: { adding = false; editing = command.id }, move: { commands.move(command, by: $0) },
                                               remove: { commands.remove(command) })
                                }
                            }
                        }
                        .settingsBox()
                    }
                    if adding {
                        CommandForm(command: QuickCommand(text: ""), save: { made in
                            commands.add(made.text, name: made.name)
                            if let last = commands.items.last, last.pressReturn != made.pressReturn { var c = last; c.pressReturn = made.pressReturn; commands.update(c) }
                            adding = false
                        }, cancel: { adding = false })
                        .settingsBox()
                    } else {
                        Button { editing = nil; adding = true } label: { Label("Add a command", systemImage: "plus") }.buttonStyle(.look)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 32)
            }
        }
    }

    /// In the session behind Settings, which goes: you want to see it run.
    private func use(_ command: QuickCommand, pressReturn: Bool = true) {
        SettingsPanel.shared.close()
        if pressReturn { model.run(command, inWindow: windowID) } else { model.run(command, inWindow: windowID, pressReturn: false) }
    }
}

private struct CommandRow: View {
    let command: QuickCommand
    let isFirst: Bool
    let isLast: Bool
    let run: () -> Void
    let type: () -> Void
    let edit: () -> Void
    let move: (Int) -> Void
    let remove: () -> Void

    var body: some View {
        let named = command.name?.isEmpty == false
        HStack(spacing: 8) {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(command.title).font(named ? Look.body : Look.code).foregroundStyle(.look(Look.text)).lineLimit(1)
                    if named { Text(command.text).font(Look.code).foregroundStyle(.look(Look.muted)).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .help("Change it")
            if !command.pressReturn { SettingsValue("Only typed") }
            Menu { items } label: { LookIconLabel(symbol: "ellipsis", size: 13) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Run, move or remove").accessibilityLabel("More for \(command.title)")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .contextMenu { items }
    }

    @ViewBuilder private var items: some View {
        Button("Run", action: run)
        Button("Type Without Running", action: type)
        Divider()
        Button("Edit…", action: edit)
        Button("Move Up") { move(-1) }.disabled(isFirst)
        Button("Move Down") { move(1) }.disabled(isLast)
        Divider()
        Button("Remove", role: .destructive, action: remove)
    }
}

/// A command's name, what it types, and whether it runs at once.
private struct CommandForm: View {
    let command: QuickCommand
    let save: (QuickCommand) -> Void
    let cancel: () -> Void
    @State private var name = ""
    @State private var text = ""
    @State private var runs = true
    @FocusState private var focused: Bool

    private var ready: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LookField("Command, like npm run dev", text: $text, focus: $focused, submit: commit)
            LookField("Name, if you like", text: $name, submit: commit)
            HStack(spacing: 8) {
                Toggle("Run right away", isOn: $runs).settingsSwitch()
                VStack(alignment: .leading, spacing: 0) {
                    Text("Run right away").font(Look.body).foregroundStyle(.look(Look.text))
                    SettingsNote("Off only types it, so you can look first")
                }
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(.look(.quiet))
                Button("Save", action: commit).buttonStyle(.look(.main)).disabled(!ready)
            }
        }
        .padding(14)
        .onAppear { name = command.name ?? ""; text = command.text; runs = command.pressReturn; focused = true }
        .onExitCommand(perform: cancel)
    }

    private func commit() {
        guard ready else { return }
        var made = command
        made.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        made.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        made.pressReturn = runs
        save(made)
    }
}
