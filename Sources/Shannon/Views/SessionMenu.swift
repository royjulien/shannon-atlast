import AtlastKit
import ShannonCore
import SwiftUI

/// Right-click on a session, in the strip and in the sidebar.
struct SessionMenu: View {
    let tab: TerminalTab
    let windowID: UUID
    let model: AppModel

    private var id: UUID { tab.id }
    private var window: WindowLayout? { model.window(windowID) }
    private var isAlone: Bool { (window?.tabs.count ?? 0) < 2 }

    var body: some View {
        Section { marks }
        Section { LinkMenuItems(tab: tab, model: model) }
        Section {
            Button("Rename…") { model.askName(of: tab) }
            if tab.customTitle != nil { Button("Use Automatic Name") { model.rename(tab: id, to: nil) } }
        }
        Section {
            groups
            if !model.projects.isEmpty { projects }
            Menu("Browser Profile") { SessionProfileChoices(tab: tab, model: model) }
        }
        Section {
            split("Split Right", .horizontal)
            split("Split Down", .vertical)
            if tab.isSplit { Button("Close Focused Pane") { model.requestClosePane(tab.focusedPaneID) } }
        }
        Section { Button("Open in a New Window") { model.openInNewWindow(.tab(id)) }.disabled(isAlone) }
        Section {
            Button("Close Session") { model.requestCloseTab(id) }
            Button("Close Other Sessions") { model.closeOtherTabs(keeping: id) }.disabled(isAlone)
        }
    }

    @ViewBuilder private var marks: some View {
        let unread = model.isUnread(tab), pinned = tab.important == true
        Button(unread ? "Mark as Read" : "Mark as Unread") { if unread { model.markRead(id) } else { model.markUnread(id) } }
        Button(pinned ? "Unpin" : "Pin to the Top of Its Project") { model.setImportant(id, !pinned) }
        if tab.linkedPage != nil { Button("Unlink Its Page") { model.link(id, to: nil) } }
    }

    @ViewBuilder private var groups: some View {
        Button("Add to New Group") { model.createGroup(with: id) }
        let others = window?.groups.filter { $0.id != tab.groupID } ?? []
        if !others.isEmpty {
            Menu("Add to Group") {
                ForEach(others) { group in
                    Button(group.name.isEmpty ? "Unnamed \(group.color.displayName) Group" : group.name) { model.put(id, inGroup: group.id) }
                }
            }
        }
        if tab.groupID != nil { Button("Remove from Group") { model.removeFromGroup(id) } }
    }

    /// A group is in one project: its sessions go together.
    private var projects: some View {
        Menu(tab.groupID == nil ? "Move to Project" : "Move Group to Project") {
            ForEach(model.projects) { project in
                if project.id != tab.projectID { Button(project.name) { model.moveTab(id, toProject: project.id) } }
            }
            if tab.projectID != nil { Section { Button("No Project") { model.moveTab(id, toProject: nil) } } }
        }
    }

    private func split(_ title: String, _ axis: SplitAxis) -> some View {
        Button(title) {
            model.open(id)
            model.splitPane(inWindow: windowID, axis: axis)
        }
    }
}
