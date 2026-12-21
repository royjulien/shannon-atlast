import SwiftUI
import AtlastKit
import ShannonCore

/// A session's own header, on top of its pane: what it's doing, its name, and everything that changes it:
/// whether Claude's steps show, chat or terminal, splitting it, and the rest behind the dots.
struct PaneHeader: View {
    let paneID: UUID
    let model: AppModel

    static let height: CGFloat = 44

    @State private var width: CGFloat = 800

    var body: some View {
        if let (windowID, tab) = model.layout.location(ofPane: paneID) {
            content(tab, windowID: windowID)
        }
    }

    private func content(_ tab: TerminalTab, windowID: UUID) -> some View {
        let focused = tab.focusedPaneID == paneID
        let status = model.status(ofPane: paneID, in: tab)
        let title = model.title(ofPane: paneID, in: tab)
        let claude = model.agents[paneID] != nil
        return HStack(spacing: 10) {
            StatusDot(status: status, active: focused && tab.isSplit, tint: Color(Theme.accent),
                      background: model.hasBackgroundWork(pane: paneID))
            Text(title)
                .font(Look.bodyStrong)
                .foregroundStyle(.look(focused || !tab.isSplit ? Look.text : Look.muted))
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            if !claude, width > 420, let folder = folder(tab), !title.contains(TerminalSession.prettyFolder(folder)) {
                Text(Folder.short(folder)).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 4)
            if claude {
                if width > 600 { ShowStepsToggle(paneID: paneID, model: model) }
            }
            HStack(spacing: 0) {
                if claude { TerminalToggle(paneID: paneID, model: model) }
                if width > 520 { LookIcon("rectangle.split.1x2", "Split down", keys: "⇧⌘D") { model.splitPane(paneID, toward: .down) } }
                if tab.isSplit { LookIcon("xmark", "Close this pane", keys: "⌘W", size: 12) { model.requestClosePane(paneID) } }
                menu(tab, windowID: windowID, claude: claude)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(height: Self.height)
        .background(Color(Theme.terminal))
        .overlay(alignment: .bottom) {
            // In a split, the pane you type in has a line in your accent; one that needs you, in amber.
            let marked = focused && tab.isSplit
            Rectangle().fill(status == .needsYou && tab.isSplit ? Color(Theme.amber) : marked ? Color(Theme.accent) : Color(Theme.hairline))
                .frame(height: marked || (status == .needsYou && tab.isSplit) ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onTapGesture { model.select(pane: paneID) }
        .contextMenu { items(tab, windowID: windowID, claude: claude) }
    }

    private func folder(_ tab: TerminalTab) -> String? {
        tab.pane(paneID).flatMap { $0.filePath.map { ($0 as NSString).deletingLastPathComponent } ?? $0.cwd }
    }

    private func menu(_ tab: TerminalTab, windowID: UUID, claude: Bool) -> some View {
        Menu { items(tab, windowID: windowID, claude: claude) } label: { LookIconLabel(symbol: "ellipsis") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("More for this session")
            .accessibilityLabel("More for this session")
    }

    @ViewBuilder private func items(_ tab: TerminalTab, windowID: UUID, claude: Bool) -> some View {
        Button("Split Down") { model.splitPane(paneID, toward: .down) }.keyboardShortcut("d", modifiers: [.command, .shift])
        Button("Split Right") { model.splitPane(paneID, toward: .right) }.keyboardShortcut("d", modifiers: .command)
        Menu("Split") {
            Button("Left") { model.splitPane(paneID, toward: .left) }
            Button("Up") { model.splitPane(paneID, toward: .up) }
        }
        Divider()
        if claude, width <= 600 { Button(model.isFocused(paneID) ? "Show Steps" : "Hide Steps") { model.toggleFocus(paneID) } }
        Button("Rename…") { model.askName(of: tab) }
        Button(tab.important == true ? "Unpin" : "Pin to the Top of Its Project") { model.setImportant(tab.id, tab.important != true) }
        Menu("Browser Profile") { SessionProfileChoices(tab: tab, model: model) }
        Button("Open in a New Window") { model.moveTabToNewWindow(tab.id) }.disabled((model.window(windowID)?.tabs.count ?? 0) < 2)
        Divider()
        if tab.isSplit { Button("Close Pane") { model.requestClosePane(paneID) } }
        Button("Close Session") { model.requestCloseTab(tab.id) }
    }
}

/// Which profile this session's Claude browses as: its project's, or one of its own.
struct SessionProfileChoices: View {
    let tab: TerminalTab
    let model: AppModel

    var body: some View {
        let project = tab.projectID.flatMap { model.project($0)?.browserProfile }
        BrowserProfileChoices(selected: tab.browserProfile,
                              none: project.flatMap { AtlastHost.profileName($0) }.map { "Its Project’s: \($0)" } ?? "Ask When Claude Needs the Browser") {
            model.setBrowserProfile($0, tab: tab.id)
        }
    }
}

/// Claude's work along with its answers, or only the answers.
/// Claude Code itself in place of the chat, and back: one button, lit while the terminal shows. The
/// window's own Chat · Side by side · Web stays the only "Chat" on screen.
struct TerminalToggle: View {
    let paneID: UUID
    let model: AppModel
    @State private var hovering = false

    var body: some View {
        let terminal = !model.isReading(paneID)
        Button {
            model.toggleReader(paneID)
            model.select(pane: paneID)
        } label: {
            Image(systemName: "apple.terminal")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(terminal ? Color(Theme.accent) : .look(hovering ? Look.text : Look.muted))
                .frame(width: Look.target, height: Look.target)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous)
                    .fill(terminal ? Color(Theme.accent).opacity(0.16) : Color.look(Look.hover))
                    .opacity(terminal || hovering ? 1 : 0))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .help(terminal ? "Back to the chat (⇧⌘R)" : "Show Claude Code’s terminal (⇧⌘R)")
        .accessibilityLabel("Terminal")
        .accessibilityAddTraits(terminal ? .isSelected : [])
    }
}

struct ShowStepsToggle: View {
    let paneID: UUID
    let model: AppModel

    var body: some View {
        Toggle("Show steps", isOn: Binding(get: { !model.isFocused(paneID) }, set: { if $0 == model.isFocused(paneID) { model.toggleFocus(paneID) } }))
            .toggleStyle(StepsCheck())
            .help("Claude’s steps along with its answers")
    }
}

private struct StepsCheck: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(configuration.isOn ? Color(Theme.accent) : .clear)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.look(Look.quiet), lineWidth: 1.5).opacity(configuration.isOn ? 0 : 1))
                    .overlay { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white).opacity(configuration.isOn ? 1 : 0) }
                    .frame(width: 16, height: 16)
                configuration.label.font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1).fixedSize()
            }
            .frame(height: 28)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
