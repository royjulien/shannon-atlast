import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// The message field's look, the same in the chat and floating on a page: one rounded box, a + for what goes with
/// your message on the left, the microphone and the send button on the right, the text centered on their line.
enum Composer {
    /// The buttons' height, which a one-line message sits in the middle of.
    static let row: CGFloat = 32
    static let radius: CGFloat = Look.large
    /// While Claude wants to do something.
    static let instead = "Or say what to do instead"

    /// What to put above and below the text so that one line is as tall as the buttons.
    static func inset(_ font: NSFont) -> CGFloat {
        max(0, (row - NSLayoutManager().defaultLineHeight(for: font)) / 2)
    }
}

/// Speak instead of typing: the Mac's own dictation, into the field.
struct DictationButton: View {
    let focus: () -> Void

    var body: some View {
        LookIcon("mic", "Talk", size: 15) {
            focus()
            // Once the field has the keyboard: dictation types where the cursor is.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil) }
        }
        .frame(height: Composer.row)
    }
}

/// The round button at the end: it sends, or, while Claude works and you've written nothing, it stops it. Still:
/// what moves is the circle, and a button is a button.
/// In an empty field: brings back what was deleted from it.
struct UndoDelete: View {
    let text: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            LookLink("Undo delete", action: action)
            Text("⌘Z").font(Look.body).foregroundStyle(.look(Look.quiet)).accessibilityHidden(true)
        }
        .fixedSize()
        .help("Bring back “\(text.prefix(80).replacingOccurrences(of: "\n", with: " "))\(text.count > 80 ? "…" : "")”")
    }
}

struct SendOrStop: View {
    let stops: Bool
    let doing: String
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            Group {
                if stops { RoundedRectangle(cornerRadius: 2, style: .continuous).fill(.look(Look.mainInk)).frame(width: 10, height: 10) }
                else { Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(.look(Look.mainInk)) }
            }
            .frame(width: Composer.row, height: Composer.row)
            .background(Circle().fill(.look(Look.main)))
            .opacity(hovering ? 0.9 : 1)
            .contentShape(Circle())
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help(stops ? "Stop (esc)\n\(doing)" : "Send (⏎)")
        .accessibilityLabel(stops ? "Stop" : "Send")
    }
}

/// The field's box, the same everywhere.
struct ComposerBox: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Composer.radius, style: .continuous)
        content.background(shape.fill(.look(Look.field))).overlay(shape.strokeBorder(.look(Look.fieldEdge)))
    }
}

// MARK: - What goes with your message

/// The +: a file, something you copied, one of your commands.
struct AddMenu: View {
    let model: AppModel
    /// How many more files fit.
    let room: Int
    let attach: ([URL]) -> Void
    /// Puts words in the field, where the cursor is at its end.
    let insert: (String) -> Void
    /// Sends one of your commands.
    let send: (String) -> Void
    @State private var open = false

    var body: some View {
        LookIcon("plus", "Add to your message", size: 15, lit: open) { open.toggle() }
            .frame(height: Composer.row)
            .pops($open, width: 290, from: .top, gap: 14) {
                AddList(model: model, room: room, close: { open = false }, attach: attach, insert: insert, send: send)
            }
    }
}

private struct AddList: View {
    let model: AppModel
    let room: Int
    let close: () -> Void
    let attach: ([URL]) -> Void
    let insert: (String) -> Void
    let send: (String) -> Void
    private enum Page { case all, copied, commands }
    @State private var page = Page.all

    var body: some View {
        switch page {
        case .all:
            LookMenuRow("A file or picture", symbol: "doc") { if room == 0 { LookKey("5 at most") } } action: { close(); attach(AttachmentTray.choose(room)) }.disabled(room == 0)
            LookMenuRow("Something you copied", symbol: "clipboard") { next } action: { page = .copied }
            LookMenuRow("One of your commands", symbol: "bolt") { next } action: { page = .commands }
        case .copied:
            back("Something you copied")
            let copied = model.copied.all
            if copied.isEmpty { words("Nothing yet. What you copy anywhere shows up here.") }
            else {
                list { ForEach(copied) { one in CopiedRow(one: one, room: room, model: model) { pick(one) } } }
                LookRule()
                Button("Forget these") { model.copied.forgetAll() }.buttonStyle(.look(.quiet, height: 28)).padding(.horizontal, 2).padding(.bottom, 2)
            }
        case .commands:
            back("Your commands")
            let commands = model.commands.items
            if commands.isEmpty { words("None yet. Keep something you often type, and it’s one click from here.") }
            else {
                list {
                    ForEach(commands) { command in
                        LookMenuRow(command.title, detail: command.name?.isEmpty == false ? command.text : nil) { EmptyView() } action: {
                            close()
                            if command.pressReturn { send(command.text) } else { insert(command.text) }
                        }
                    }
                }
            }
            Button(commands.isEmpty ? "Add a command" : "Change them") { close(); SettingsPanel.shared.show(tab: "commands", model: model) }
                .buttonStyle(.look).padding(.horizontal, 6).padding(.top, commands.isEmpty ? 0 : 6).padding(.bottom, 6)
        }
    }

    private var next: some View { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.look(Look.text)) }

    private func back(_ title: String) -> some View {
        LookMenuRow(title, height: 40) { LookMenuSymbol("chevron.left") } action: { page = .all }.fontWeight(.semibold)
    }

    private func words(_ text: String) -> some View {
        Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 12)
    }

    private func list<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
        ScrollView { LazyVStack(spacing: 0, content: rows) }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 320)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func pick(_ one: Copied) {
        close()
        if case .text(let text) = one.thing { insert(text) } else { attach(model.copied.files(of: one)) }
    }
}

/// Something you copied: its first line or its picture, when and where.
private struct CopiedRow: View {
    let one: Copied
    let room: Int
    let model: AppModel
    let pick: () -> Void

    var body: some View {
        LookMenuRow(title, detail: [one.when.ago(), one.from].compactMap { $0 }.joined(separator: ", "), height: 48) {
            if let picture = one.preview {
                Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill).frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else if case .files = one.thing { LookMenuSymbol("doc") }
        } action: { pick() }
            .disabled(!isText && room == 0)
            .contextMenu {
                Button("Copy It Again") { model.copied.copyAgain(one) }
                Button("Forget It") { model.copied.forget(one) }
            }
    }

    private var isText: Bool { if case .text = one.thing { true } else { false } }

    private var title: String {
        switch one.thing {
        case .text(let text): text.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isNewline).first.map { String($0.prefix(120)) } ?? ""
        case .picture: "A picture"
        case .files(let urls): urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
        }
    }
}
