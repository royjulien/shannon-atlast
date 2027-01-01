import SwiftUI
import AtlastKit
import ShannonCore

/// A session's own header, on top of its pane: what it's doing, its name and its project, its terminal, and
/// everything else about it behind the dots.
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
        // Beside a page, the link between the two sits over the end of this row.
        let linked = model.view(of: windowID) == .both
        return HStack(spacing: 8) {
            StatusDot(status: status, background: model.hasBackgroundWork(pane: paneID))
            Text(title)
                .font(Look.readingStrong)
                .foregroundStyle(.look(focused || !tab.isSplit ? Look.text : Look.muted))
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
                .padding(.leading, 2)
            if let cloud = model.cloud(paneID) { CloudMark(ai: cloud.ai, size: 13) }
            if width > 345, let about = about(tab, title: title, claude: claude) {
                Text(about).font(Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(claude ? .tail : .head)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if WindowLayout.canLink(tab), model.ai(ofPane: paneID) != nil { LinkButton(paneID: paneID, tab: tab, model: model, wide: width > 520) }
                if claude, model.cloud(paneID) == nil { TerminalToggle(paneID: paneID, model: model) }
                if tab.isSplit { LookIcon("xmark", "Close this pane", keys: "⌘W", size: 12) { model.requestClosePane(paneID) } }
                LookMenu("ellipsis", "More for this session") { items(tab, windowID: windowID, claude: claude) }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, !linked ? 8 : model.browserVibe == .chrome ? 44 : 20)
        .frame(height: Self.height)
        .background(Color(Theme.terminal))
        .overlay(alignment: .bottom) {
            // In a split, the pane you type in has a line under its name; one that needs you, a yellow one.
            if tab.isSplit {
                Rectangle().fill(.look(status == .needsYou ? Look.needsYou : focused ? Look.muted : Look.hairline))
                    .frame(height: focused || status == .needsYou ? 1.5 : 1)
            }
        }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onTapGesture { model.select(pane: paneID) }
        .contextMenu { items(tab, windowID: windowID, claude: claude) }
    }

    /// A chat's project; a terminal's folder, unless its name says it.
    private func about(_ tab: TerminalTab, title: String, claude: Bool) -> String? {
        if claude || tab.pane(paneID)?.filePath != nil { return model.project(ofTab: tab)?.name }
        guard let folder = tab.pane(paneID)?.cwd, !title.contains(TerminalSession.prettyFolder(folder)) else { return nil }
        return Folder.short(folder)
    }

    @ViewBuilder private func items(_ tab: TerminalTab, windowID: UUID, claude: Bool) -> some View {
        if claude { Toggle("Show Steps", isOn: Binding(get: { !model.isFocused(paneID) }, set: { _ in model.toggleFocus(paneID) })); Divider() }
        Button("Split Down") { model.splitPane(paneID, toward: .down) }.keyboardShortcut("d", modifiers: [.command, .shift])
        Button("Split Right") { model.splitPane(paneID, toward: .right) }.keyboardShortcut("d", modifiers: .command)
        Menu("Split") {
            Button("Left") { model.splitPane(paneID, toward: .left) }
            Button("Up") { model.splitPane(paneID, toward: .up) }
        }
        Divider()
        LinkMenuItems(tab: tab, model: model)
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

/// The AI's own terminal in place of the chat, and back: one button, lit while the terminal shows. The
/// window's own Chat · Side by side · Web stays the only "Chat" on screen.
struct TerminalToggle: View {
    let paneID: UUID
    let model: AppModel

    var body: some View {
        let terminal = !model.isReading(paneID)
        LookIcon("apple.terminal", terminal ? "Back to the chat" : "Show \(model.agents[paneID]?.ai?.name ?? "the")\(model.agents[paneID]?.ai == nil ? "" : "’s") terminal", keys: "⇧⌘R", lit: terminal) {
            model.toggleReader(paneID)
            model.select(pane: paneID)
        }
        .accessibilityLabel("Terminal")
    }
}
