import SwiftUI
import AtlastKit

/// Your commands: click one to run it in the session you're in. Made and changed right here.
struct CommandsPanel: View {
    let windowID: UUID
    let model: AppModel
    let commands: QuickCommands

    @State private var editing: UUID?
    @State private var adding = false
    /// The row showing that it was sent.
    @State private var sentID: UUID?

    var body: some View {
        if commands.items.isEmpty, !adding {
            VStack(spacing: 0) {
                PanelEmpty(symbol: "bolt", title: "No commands yet", text: "Save what you often type, like npm run dev, and run it with a click.")
                Button { adding = true } label: { Label("Add a command", systemImage: "plus") }
                    .buttonStyle(.look(.plain, height: 34)).padding(.bottom, 24)
            }
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(commands.items) { command in
                        if editing == command.id {
                            CommandForm(command: command, save: { commands.update($0); editing = nil }, cancel: { editing = nil })
                        } else {
                            CommandRow(command: command, isFirst: command.id == commands.items.first?.id, isLast: command.id == commands.items.last?.id,
                                       isSent: sentID == command.id, run: { run(command) },
                                       type: { model.run(command, inWindow: windowID, pressReturn: false) },
                                       edit: { adding = false; editing = command.id }, move: { commands.move(command, by: $0) },
                                       remove: { withAnimation(.snappy) { commands.remove(command) } })
                        }
                    }
                    if adding {
                        CommandForm(command: QuickCommand(text: ""), save: { made in
                            withAnimation(.snappy) { commands.add(made.text, name: made.name) }
                            if let last = commands.items.last, last.pressReturn != made.pressReturn { var c = last; c.pressReturn = made.pressReturn; commands.update(c) }
                            adding = false
                        }, cancel: { adding = false })
                    } else {
                        Button { editing = nil; adding = true } label: {
                            Label("Add a command", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.look(.plain, height: 34))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
    }

    private func run(_ command: QuickCommand) {
        model.run(command, inWindow: windowID)
        withAnimation(.snappy(duration: 0.2)) { sentID = command.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard sentID == command.id else { return }
            withAnimation(.easeOut(duration: 0.3)) { sentID = nil }
        }
    }
}

private struct CommandRow: View {
    let command: QuickCommand
    let isFirst: Bool
    let isLast: Bool
    let isSent: Bool
    let run: () -> Void
    let type: () -> Void
    let edit: () -> Void
    let move: (Int) -> Void
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: run) {
                HStack(spacing: 10) {
                    Image(systemName: isSent ? "checkmark" : "terminal").font(.system(size: 13)).foregroundStyle(.look(isSent ? Look.done : Look.muted)).frame(width: 18)
                    Text(command.title).font(command.name?.isEmpty == false ? Look.bodyOn : Look.code).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Spacer(minLength: 4)
                    if command.name?.isEmpty == false { Text(command.text).font(.system(size: 12, design: .monospaced)).foregroundStyle(.look(Look.muted)).lineLimit(1) }
                }
                .frame(minHeight: 28)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .help(command.pressReturn ? "Run in this session: \(command.text)" : "Type into this session: \(command.text)")
            Menu { items } label: { LookIconLabel(symbol: "ellipsis", size: 13) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Edit, move or remove").accessibilityLabel("Edit \(command.title)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)).brightness(hovering ? 0.03 : 0))
        .onHover { hovering = $0 }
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
            Toggle("Run right away", isOn: $runs).toggleStyle(.switch).controlSize(.small).font(Look.body)
                .help("Off only types it, so you can check it first")
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(.look)
                Button("Save", action: commit).buttonStyle(.look(.main)).disabled(!ready)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.line)))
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
