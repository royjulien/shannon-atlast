import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ShannonCore
import AtlastKit

struct TabItemView: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let tab: TerminalTab
    let group: TabGroup?
    let isActive: Bool
    let width: CGFloat
    let model: AppModel

    @State private var hovering = false

    private var isRenaming: Bool { model.renamingTabID == tab.id }
    private var tint: Color { group?.color.color ?? Color(Theme.accent) }
    private var status: AppModel.PaneStatus { model.status(ofTab: tab) }
    /// Amber or blue when something waits for you: the name and bottom bar take it.
    private var alertColor: Color? { StatusStyle.alertColor(status) }

    /// The same as a web tab's.
    private static let shape = RoundedRectangle(cornerRadius: Look.small, style: .continuous)

    var body: some View {
        HStack(spacing: 0) {
            if isRenaming {
                SessionNameField(prompt: "Session name", tab: tab, model: model).padding(.horizontal, 12)
            } else if tab.isSplit {
                // One segment per pane, so you can see what each one is doing and go to it.
                ForEach(Array(tab.paneIDs.enumerated()), id: \.element) { i, pane in
                    if i > 0 {
                        Rectangle().fill(Color(Theme.hairline)).frame(width: 1 * scale).padding(.vertical, 9)
                    }
                    PaneSegment(pane: pane, tab: tab, isActiveTab: isActive, model: model)
                }
                .padding(.horizontal, 3)
            } else {
                HStack(spacing: 8) {
                    StatusDot(status: status, background: model.hasBackgroundWork(tab))
                    TabLabel(title: tab.displayTitle, active: isActive, alert: alertColor)
                    if hovering || isActive { closeButton }
                }
                .padding(.leading, 12)
                .padding(.trailing, hovering || isActive ? 6 : 12)
            }
        }
        .frame(width: width, height: StripMetrics.height - 4)
        .background(background)
        .overlay(alignment: .bottom) {
            if let bottomBarColor { Capsule().fill(bottomBarColor).frame(height: 2.5 * scale).padding(.horizontal, 12) }
        }
        .clipShape(Self.shape)
        .animation(.easeInOut(duration: 0.2), value: status)
        .overlay(alignment: .leading) { if hint == .beforeTab(tab.id) { DropBar(color: tint).offset(x: -2) } }
        .overlay(alignment: .trailing) { if hint == .afterTab(tab.id) { DropBar(color: tint).offset(x: 2) } }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        // A drag moves views out from under the pointer without a hover-exit.
        .onChange(of: model.currentDrag) { _, _ in hovering = false }
        .onTapGesture(count: 2) { model.renamingTabID = tab.id }
        .handCursor()
        .simultaneousGesture(TapGesture().onEnded { model.select(tab.id) })
        .onDrag {
            model.beginDrag(.tab(tab.id))
            return NSItemProvider(item: tab.id.uuidString as NSString,
                                  typeIdentifier: UTType.shannonTab.identifier)
        } preview: {
            TabDragPreview(title: tab.displayTitle, color: group?.color.color)
        }
        .stripDrop(windowID, model) { point in point.x < width / 2 ? .beforeTab(tab.id) : .afterTab(tab.id) }
        .contextMenu { TabContextMenu(tab: tab, windowID: windowID, model: model) }
        .help(tab.isSplit ? "" : tooltip)
    }

    /// What needs doing first, then the group.
    private var bottomBarColor: Color? { alertColor ?? group?.color.color.opacity(0.7) }

    private var tooltip: String {
        var lines = [tab.displayTitle]
        if let agent = model.agent(inTab: tab) { lines += StatusStyle.describe(agent) }
        if let cwd = tab.pane(tab.focusedPaneID)?.cwd { lines.append(cwd) }
        return lines.joined(separator: "\n")
    }

    private var hint: DropTarget? { model.dropTarget(in: windowID) }

    @ViewBuilder private var background: some View {
        if isActive {
            Self.shape.fill(.look(Look.on))
        } else if let group {
            Self.shape.fill(group.color.color.opacity(hovering ? 0.16 : 0.08))
        } else {
            Self.shape.fill(hovering ? Color(Theme.raised) : .clear)
        }
    }

    private var closeButton: some View {
        Button { model.requestCloseTab(tab.id) } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11 * scale, weight: .medium))
                .frame(width: 24 * scale, height: 24 * scale)
                .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .foregroundStyle(Color(Theme.textFaint))
        .help("Close session (⌘W)")
    }
}

/// A session's name while you change it, in the strip and in the sidebar: Return or a click elsewhere keeps it,
/// Escape leaves it as it was.
struct SessionNameField: View {
    @Environment(\.interfaceScale) private var scale
    let prompt: String
    let tab: TerminalTab
    let model: AppModel
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $draft)
            .textFieldStyle(.plain)
            .font(Theme.ui(13 * scale))
            .focused($focused)
            .onSubmit(commit)
            .onExitCommand { model.renamingTabID = nil }
            .onChange(of: focused) { _, focused in if !focused { commit() } }
            .onAppear {
                draft = tab.customTitle ?? tab.displayTitle
                DispatchQueue.main.async { focused = true }
            }
    }

    private func commit() {
        guard model.renamingTabID == tab.id else { return }
        // Renaming to the automatic title (or blank) clears the custom name.
        let value = draft == tab.autoTitle ? nil : draft
        model.rename(tab: tab.id, to: value)
        model.renamingTabID = nil
    }
}

/// A session's name, white on the tab you're on.
private struct TabLabel: View {
    @Environment(\.interfaceScale) private var scale
    let title: String
    let active: Bool
    let alert: Color?

    var body: some View {
        Text(title)
            .font(Theme.ui(13 * scale, active ? .medium : .regular))
            .foregroundStyle(alert ?? Color(active ? Theme.text : Theme.textMuted))
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One pane of a split tab in the strip: status dot, name, and a close button on hover.
/// Highlighted when it's the pane you're typing in; click it to go there.
private struct PaneSegment: View {
    @Environment(\.interfaceScale) private var scale
    let pane: UUID
    let tab: TerminalTab
    let isActiveTab: Bool
    let model: AppModel
    @State private var hovering = false

    var body: some View {
        let status = model.status(ofPane: pane, in: tab)
        let focused = isActiveTab && tab.focusedPaneID == pane
        let title = model.title(ofPane: pane, in: tab)
        HStack(spacing: 7) {
            StatusDot(status: status, background: model.hasBackgroundWork(pane: pane))
            TabLabel(title: title, active: focused, alert: StatusStyle.alertColor(status))
            Button { model.requestClosePane(pane) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11 * scale, weight: .medium))
                    .frame(width: 20 * scale, height: 24 * scale)
                    .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .foregroundStyle(Color(Theme.textFaint))
            .opacity(hovering ? 1 : 0)
            .help("Close this one (⌘W when you’re in it)")
        }
        .padding(.leading, 9)
        .padding(.trailing, 3)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(.look(Look.on)).opacity(focused ? 1 : hovering ? 0.5 : 0)
                .padding(.vertical, 5)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.select(pane: pane) }
        .handCursor()
        .help(tooltip(title: title))
    }

    private func tooltip(title: String) -> String {
        var lines = [title]
        if let agent = model.agents[pane] { lines += StatusStyle.describe(agent) }
        if let cwd = tab.pane(pane)?.cwd { lines.append(cwd) }
        lines.append("Click to go to this pane")
        return lines.joined(separator: "\n")
    }
}

/// The colors behind a tab's or pane's status.
enum StatusStyle {
    /// Only the states that ask something of you color the tab's name and bar.
    static func alertColor(_ s: AppModel.PaneStatus) -> Color? {
        switch s {
        case .needsYou: Color(Theme.amber)
        case .finished: Color(Theme.blue)
        default: nil
        }
    }

    static func describe(_ agent: AgentSnapshot) -> [String] {
        let ai = (agent.ai ?? .claude).name
        var lines = switch agent.status {
        case .busy: ["\(ai) is working"]
        case .waiting: ["\(ai) needs your answer" + (agent.waitingFor.map { ": \($0)" } ?? "")]
        case .idle: ["\(ai) is " + (agent.backgroundSummary ?? "waiting for you")]
        }
        if let p = agent.asked { lines.append("You asked: " + String(p.prefix(140))) }
        if let n = agent.prNumber { lines.append("Pull request #\(n)" + (agent.prURL.map { ", \($0)" } ?? "")) }
        return lines
    }
}

/// The O in front of every tab and pane name (VoiceRing). Orange lines always changing shape: the AI is
/// working, and only then. Yellow, swelling slowly: needs you. Blue and still: it finished (or a shell printed
/// something) while you were elsewhere. Green, turning slowly: the chat is free and what it started (agents,
/// shells, a workflow) still runs. A grey circle: nothing new.
struct StatusDot: View {
    @Environment(\.interfaceScale) private var scale
    let status: AppModel.PaneStatus
    /// What it started still runs: an answer you haven't seen stays blue, and turns as the green O does.
    var background = false
    /// The AI in it.
    var who = "Claude"
    /// Its mark, inside the circle, with clear space all around it: no line of the circle touches it, whatever the
    /// row's color. The circle is bigger then, and takes the same room, so the names stay in line.
    var around: AIProvider?
    /// Big enough for the three lines to read.
    static let side: CGFloat = 14

    var body: some View {
        if background && (status == .finished || status == .activity) {
            ring(.done, turning: true).help("\(who) answered. What it started is still running")
        } else {
            dotForStatus
        }
    }

    @ViewBuilder private var dotForStatus: some View {
        switch status {
        case .needsYou: ring(.needsYou).help("Needs you")
        case .finished: ring(.done).help("\(who) finished")
        case .working: ring(.working).help("\(who) is working")
        case .activity: ring(.done).help("New output")
        case .background: ring(.background).help("Still running in the background")
        case .idle: ring(.quiet).help("\(who) is idle")
        case .none: ring(.quiet)
        }
    }

    private func ring(_ mode: VoiceRing.Mode, turning: Bool = false) -> some View {
        let side = around == nil ? Self.side : 26
        return VoiceRing(mode: mode, turning: turning, hollow: around != nil).frame(width: side * scale, height: side * scale)
            .background { if let around { AIBadge(ai: around, size: 11 * scale) } }
            .frame(width: Self.side * scale, height: Self.side * scale)
    }
}

private struct TabDragPreview: View {
    @Environment(\.interfaceScale) private var scale
    let title: String
    let color: Color?
    var body: some View {
        HStack(spacing: 6) {
            if let color { Circle().fill(color).frame(width: 8 * scale, height: 8 * scale) }
            Text(title).font(.system(size: 13 * scale, weight: .medium)).foregroundStyle(.look(Look.text)).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 26 * scale)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)))
    }
}

struct TabContextMenu: View {
    let tab: TerminalTab
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let window = model.window(windowID)
        if model.isUnread(tab) {
            Button("Mark as Read") { model.markRead(tab.id) }
        } else {
            Button("Mark as Unread") { model.markUnread(tab.id) }
        }
        if tab.important == true {
            Button("Unpin") { model.setImportant(tab.id, false) }
        } else {
            Button("Pin to the Top of Its Project") { model.setImportant(tab.id, true) }
        }
        if tab.linkedPage != nil {
            Button("Unlink Its Page") { model.link(tab.id, to: nil) }
        }
        Divider()
        LinkMenuItems(tab: tab, model: model)
        Button("Rename…") { model.askName(of: tab) }
        if tab.customTitle != nil {
            Button("Use Automatic Name") { model.rename(tab: tab.id, to: nil) }
        }
        Divider()
        Button("Add to New Group") { model.createGroup(with: tab.id) }
        let otherGroups = (window?.orderedGroups ?? []).filter { $0.id != tab.groupID }
        if !otherGroups.isEmpty {
            Menu("Add to Group") {
                ForEach(otherGroups) { g in
                    Button(g.name.isEmpty ? "Unnamed \(g.color.displayName) Group" : g.name) {
                        model.addTab(tab.id, toGroup: g.id)
                    }
                }
            }
        }
        if tab.groupID != nil {
            Button("Remove from Group") { model.removeFromGroup(tab.id) }
        }
        if !model.projects.isEmpty {
            Menu(tab.groupID == nil ? "Move to Project" : "Move Group to Project") {
                ForEach(model.projects.filter { $0.id != tab.projectID }) { p in
                    Button(p.name) { model.moveTab(tab.id, toProject: p.id) }
                }
                if tab.projectID != nil {
                    Divider()
                    Button("No Project") { model.moveTab(tab.id, toProject: nil) }
                }
            }
        }
        Menu("Browser Profile") { SessionProfileChoices(tab: tab, model: model) }
        Divider()
        Button("Split Right") { model.open(tab.id); model.splitPane(inWindow: windowID, axis: .horizontal) }
        Button("Split Down") { model.open(tab.id); model.splitPane(inWindow: windowID, axis: .vertical) }
        if tab.isSplit {
            Button("Close Focused Pane") { model.requestClosePane(tab.focusedPaneID) }
        }
        Divider()
        Button("Open in a New Window") { model.moveTabToNewWindow(tab.id) }
            .disabled((window?.tabs.count ?? 0) < 2)
        Divider()
        Button("Close Session") { model.requestCloseTab(tab.id) }
        Button("Close Other Sessions") { model.closeOtherTabs(keeping: tab.id) }
            .disabled((window?.tabs.count ?? 0) < 2)
    }
}

