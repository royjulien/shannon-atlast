import SwiftUI
import AtlastKit
import ShannonCore

// Linked chats on screen: the button in a chat's bar, the thread in the sidebar, and the boxes in the chat
// that asked.

// MARK: - In the chat's bar

/// Who this chat is linked with; a click links another, or unlinks one.
struct LinkButton: View {
    let paneID: UUID
    let tab: TerminalTab
    let model: AppModel
    /// Room for words.
    let wide: Bool
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        let others = model.linked(with: tab.id)
        let words = others.isEmpty ? "Link a chat with another AI" : "Linked with " + others.map(\.displayTitle).formatted(.list(type: .and))
        Button { open.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: "link").font(.system(size: 12, weight: .medium)).foregroundStyle(.look(hovering || open ? Look.text : Look.muted))
                ForEach(others.prefix(4)) { other in
                    if let ai = model.ai(ofTab: other) { AIBadge(ai: ai, size: 13) }
                }
                if others.isEmpty, wide { Text("Link a chat").font(Look.body).foregroundStyle(.look(hovering || open ? Look.text : Look.muted)).fixedSize() }
            }
            .padding(.horizontal, others.isEmpty && !wide ? 7 : 9)
            .frame(height: Look.target)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(hovering || open ? Look.on : Look.raised))
                .opacity(others.isEmpty && !wide && !hovering && !open ? 0 : 1))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help(words)
        .accessibilityLabel(words)
        .pops($open, width: 330, align: .trailing) { LinkList(paneID: paneID, tabID: tab.id, model: model) { open = false } }
    }
}

private struct LinkList: View {
    let paneID: UUID
    let tabID: UUID
    let model: AppModel
    let close: () -> Void

    var body: some View {
        let others = model.linked(with: tabID), free = model.linkable(with: tabID), full = others.count >= AppModel.mostLinked
        VStack(alignment: .leading, spacing: 0) {
            if !others.isEmpty {
                heading("Linked with this chat")
                ForEach(others) { other in LinkedRow(tab: other, model: model, open: { close(); model.open(other.id) }) { unlink(other) } }
            }
            if !full {
                heading("Link a new chat")
                HStack(spacing: 6) {
                    ForEach(model.readyAIs) { ai in NewChatTile(ai: ai) { model.startLinked(ai, with: paneID) } }
                }
                .padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 8)
                if !free.isEmpty {
                    heading("Or one that’s open")
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(free) { other in
                                LookMenuRow(other.displayTitle, height: 32) { mark(other) } action: { model.linkChat(other.id, to: tabID) }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: 200)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            LookRule()
            Text("Linked chats can ask each other for help. Only you can answer when one needs a yes.")
                .font(Look.label).foregroundStyle(.look(Look.muted)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 8)
        }
    }

    /// The chat you're in leaves the thread, whether it helps or is helped, only when that's what you unlink.
    private func unlink(_ other: TerminalTab) {
        // The one the others help, seen from one of them: this chat leaves, the others stay together.
        model.unlinkChat(other.helps == nil ? tabID : other.id)
    }

    private func heading(_ words: String) -> some View {
        Text(words).font(Look.labelStrong).foregroundStyle(.look(Look.faint)).padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func mark(_ tab: TerminalTab) -> some View {
        if let ai = model.ai(ofTab: tab) { AIBadge(ai: ai, size: 14) }
    }
}

private struct LinkedRow: View {
    let tab: TerminalTab
    let model: AppModel
    let open: () -> Void
    let unlink: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: open) {
                HStack(spacing: 12) {
                    if let ai = model.ai(ofTab: tab) { AIBadge(ai: ai, size: 14).frame(width: 22) }
                    Text(tab.displayTitle).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 12)
                .frame(height: 36)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .help("Open its chat")
            Button("Unlink", action: unlink).buttonStyle(.look(.quiet, height: 28)).help("It stays open, as a chat on its own")
        }
        .padding(.trailing, 4)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hovering ? 1 : 0))
        .onHover { hovering = $0 }
    }
}

private struct NewChatTile: View {
    let ai: AIProvider
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                AIBadge(ai: ai, size: 18)
                Text(ai.name).font(.system(size: 11)).foregroundStyle(.look(Look.text)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 10).padding(.bottom, 8)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(hovering ? Look.on : Look.raised)))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help("A new chat with \(ai.name), linked with this one")
        .accessibilityLabel("New chat with \(ai.name)")
    }
}

// MARK: - In the sidebar

/// Where a chat is among its linked ones.
enum ThreadPlace: Equatable {
    case lead(helpers: [TerminalTab], folded: Bool)
    case helper(last: Bool)

    static func of(_ tab: TerminalTab, in window: WindowLayout?) -> ThreadPlace? {
        guard let window else { return nil }
        if let lead = tab.helps { return .helper(last: window.helpers(of: lead).last?.id == tab.id) }
        let helpers = window.helpers(of: tab.id)
        return helpers.isEmpty ? nil : .lead(helpers: helpers, folded: tab.foldsHelpers == true)
    }

    var isHelper: Bool { if case .helper = self { true } else { false } }
}

/// The line from the chat above to this one, and on to the next.
struct ThreadLine: Shape {
    let last: Bool
    var scale: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let x = 15 * scale, middle = rect.midY, bend = 6 * scale
        return Path { path in
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: last ? middle - bend : rect.maxY))
            path.move(to: CGPoint(x: x, y: middle - bend))
            path.addQuadCurve(to: CGPoint(x: x + bend, y: middle), control: CGPoint(x: x, y: middle))
            path.addLine(to: CGPoint(x: x + 10 * scale, y: middle))
        }
    }

    static let color = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: 0x4A443E) : NSColor(hex: 0xB9B1A9) }
}

/// "Link With" and "Unlink", in a chat's menus.
struct LinkMenuItems: View {
    let tab: TerminalTab
    let model: AppModel

    var body: some View {
        if WindowLayout.canLink(tab), let pane = model.chatPane(of: tab) {
            let open = model.linkable(with: tab.id), linked = model.linked(with: tab.id)
            if linked.count < AppModel.mostLinked {
                Menu("Link With") {
                    ForEach(model.readyAIs) { ai in Button("New Chat with \(ai.name)") { model.startLinked(ai, with: pane) } }
                    if !open.isEmpty {
                        Divider()
                        ForEach(open) { other in Button(other.displayTitle) { model.linkChat(other.id, to: tab.id) } }
                    }
                }
            }
            if !linked.isEmpty { Button(tab.helps == nil && linked.count > 1 ? "Unlink All" : "Unlink") { model.unlinkChat(tab.id) } }
        }
    }
}

// MARK: - In the chat that asked

/// A question to a linked chat: who asked, what, and the answer or how it stands.
struct LinkedAskBox: View {
    let ask: LinkedAsk
    let model: AppModel
    @State private var hovering = false

    var body: some View {
        let tab = model.layout.location(ofPane: ask.to)?.tab, name = ask.toAI.name
        // "Claude asked Claude" says nothing.
        let other = !ask.byUser && ask.fromAI == ask.toAI ? tab.map { "“\($0.displayTitle)”" } ?? "another \(name)" : name
        let title = ask.byUser ? "You asked \(other)" : "\(ask.fromAI.name) asked \(other)"
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AIBadge(ai: ask.toAI, size: 15 * ReaderZoom.shared.scale)
                Text(title).font(Theme.reader(14, .semibold)).foregroundStyle(.look(Look.text)).lineLimit(1)
                Spacer(minLength: 8)
                if let tab {
                    Button { model.open(tab.id) } label: {
                        HStack(spacing: 4) { Text("Open its chat"); Image(systemName: "chevron.right").font(Theme.reader(10, .medium)) }
                            .font(Theme.reader(12)).foregroundStyle(.look(hovering ? Look.text : Look.muted))
                            .padding(.horizontal, 8).frame(height: Look.target).contentShape(.rect)
                    }
                    .buttonStyle(.pointer)
                    .onHover { hovering = $0 }
                    .fixedSize()
                    .help(tab.displayTitle)
                }
            }
            .padding(.leading, 14).padding(.trailing, 6)
            .frame(minHeight: 44)
            VStack(alignment: .leading, spacing: 10) {
                // Yours is in your message, right above.
                if !ask.byUser { Folding { Text(ask.text).font(Theme.reader(14)).foregroundStyle(.look(Look.muted)).lineSpacing(3).textSelection(.enabled) } }
                if ask.isOpen { waiting(name) } else if let answer = ask.answer {
                    if !ask.byUser { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
                    if ask.state == .answered { Folding(height: 260) { MarkdownView(text: answer) } }
                    else { NoteRow(text: answer, isError: true) }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(Look.hairline)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func waiting(_ name: String) -> some View {
        let asks = model.status(of: ask) == .needsYou, side = 14 * ReaderZoom.shared.scale
        return HStack(spacing: 10) {
            VoiceRing(mode: asks ? .needsYou : .working).frame(width: side, height: side)
            Text(asks ? "\(name) is waiting for your answer" : ask.state == .waiting ? "\(name) gets this when it’s done with something else" : "\(name) is on it")
                .font(Theme.reader(14)).foregroundStyle(.look(Look.text))
        }
        .frame(minHeight: 21)
        .accessibilityElement(children: .combine)
    }
}

/// Something that can be long: its first lines, and all of it at a click.
private struct Folding<Content: View>: View {
    var height: CGFloat = 96
    @ViewBuilder let content: Content
    @State private var whole: CGFloat = 0
    @State private var open = false

    var body: some View {
        let most = height * ReaderZoom.shared.scale, long = whole > most + 24
        VStack(alignment: .leading, spacing: 6) {
            content
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0 }
                .frame(maxHeight: long && !open ? most : nil, alignment: .top)
                .clipped()
                .mask { if long, !open { LinearGradient(stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) } else { Rectangle() } }
            if long { LookLink(open ? "Show less" : "Show all of it", font: Theme.reader(13)) { withAnimation(.snappy(duration: 0.2)) { open.toggle() } } }
        }
    }
}

/// Over a message that another chat sent: who, and the way there.
struct SenderLine: View {
    let sender: ChatLink.Sender
    @Environment(\.openSender) private var open
    @State private var hovering = false

    var body: some View {
        Button { open?(sender) } label: {
            HStack(spacing: 6) {
                if let ai = sender.name.flatMap(AIProvider.named) { AIBadge(ai: ai, size: 13 * ReaderZoom.shared.scale).accessibilityHidden(true) }
                Text("\(sender.name ?? "You"), from \(sender.chat)").lineLimit(1).truncationMode(.tail)
            }
            .font(Theme.reader(12)).foregroundStyle(.look(hovering && open != nil ? Look.text : Look.muted))
            .frame(height: 24 * ReaderZoom.shared.scale)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help("Open that chat")
    }
}

extension EnvironmentValues {
    /// Goes to the chat a message came from.
    @Entry var openSender: ((ChatLink.Sender) -> Void)?
}

/// Where each question to a linked chat goes in the conversation: by when it was asked.
struct LinkedPlaces {
    /// Its AI's, under the turn it asked in; yours, after the message before.
    var inTurn: [Int: [LinkedAsk]] = [:], after: [Int: [LinkedAsk]] = [:]
    /// Before anything that's in the conversation.
    var first: [LinkedAsk] = []

    init(_ asks: [LinkedAsk], in sections: [(id: Int, prompt: Conversation.Turn?, rows: [QuietChat.Row])], hasEarlier: Bool, following: Bool) {
        guard !asks.isEmpty else { return }
        let rows = sections.flatMap { section in section.rows.map { (section: section.id, row: $0.id, at: $0.turn.startedAt) } }
        for ask in asks {
            guard let i = rows.lastIndex(where: { $0.at.map { $0 <= ask.at } == true }) else {
                if !hasEarlier { first.append(ask) }
                continue
            }
            // Reading further back, what came later isn't here.
            if i == rows.count - 1, !following { continue }
            if ask.byUser { after[rows[i].section, default: []].append(ask) } else { inTurn[rows[i].row, default: []].append(ask) }
        }
    }
}

/// Yours, with @: your message, then the box.
struct AskedByYou: View {
    let ask: LinkedAsk
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: ReaderStyle.gap) {
            MessageBubble(text: "@\(ask.toAI.name) \(ask.text)", startedAt: ask.at, dimmed: false)
            LinkedAskBox(ask: ask, model: model)
        }
    }
}
