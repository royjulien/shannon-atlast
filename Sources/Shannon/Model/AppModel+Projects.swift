import AppKit
import AtlastKit
import ShannonCore

/// Projects: a folder, its launchers, and the tabs and groups that belong to it, each a
/// section of the left sidebar.
extension AppModel {
    var projects: [Project] { layout.projects ?? [] }

    /// The projects a window lists: those with sessions in it, and those that browse as its profile or as
    /// none yet. One that signs in as another profile, with nothing here, belongs to that profile's windows.
    func projects(in windowID: UUID) -> [Project] {
        let profile = atlast(windowID).homeProfileID
        let here = Set(window(windowID)?.tabs.compactMap(\.projectID) ?? [])
        return projects.filter { p in
            here.contains(p.id) || p.browserProfile == nil || p.browserProfile == profile || (p.otherBrowserProfiles ?? []).contains(profile)
        }
    }

    func project(_ id: UUID) -> Project? { layout.project(id) }

    func project(ofTab tab: TerminalTab) -> Project? { tab.projectID.flatMap(project) }

    /// The project's color: the one picked in its editor, else one from its place in the list.
    func color(of project: Project) -> GroupColor {
        if let c = project.color { return c }
        let palette: [GroupColor] = [.orange, .green, .blue, .purple, .cyan, .pink, .red, .yellow]
        return palette[(projects.firstIndex { $0.id == project.id } ?? 0) % palette.count]
    }

    /// Sessions of a window that ask you something (or rang): listed under "Needs you" until you answer.
    func tabsAsking(in windowID: UUID) -> [TerminalTab] {
        (window(windowID)?.tabs ?? []).filter { status(ofTab: $0) == .needsYou }
    }

    /// Asks first: its sessions stay, its start buttons don't.
    func askToDelete(_ project: Project, in windowID: UUID) {
        let count = layout.windows.flatMap(\.tabs).count { $0.projectID == project.id }
        let sessions = count == 0 ? "" : count == 1 ? "Its session stays open, outside any project. " : "Its \(count) sessions stay open, outside any project. "
        let buttons = project.launchers.isEmpty ? "" : "Its start buttons are removed. "
        Task {
            if await Dialogs.shared.confirm("Delete “\(project.name)”?", sessions + buttons + "Files in the folder are not touched.",
                                            action: "Delete project", danger: true, in: nsWindow(windowID)) { deleteProject(project.id) }
        }
    }

    func setImportant(_ tabID: UUID, _ on: Bool) {
        updateTab(tabID) { $0.important = on ? true : nil }
    }

    /// Something in the tab waits for you (a dot in blue or amber).
    func isUnread(_ tab: TerminalTab) -> Bool { tab.paneIDs.contains(where: attentionPanes.contains) }

    /// Marks the tab as waiting for you, as if Claude had just finished there, until you go to it again.
    func markUnread(_ tabID: UUID) {
        guard let tab = layout.location(ofPane: tabID)?.tab else { return }
        markAttention(pane: tab.focusedPaneID, force: true)
        markedUnread.insert(tab.id)
    }

    func markRead(_ tabID: UUID) { clearIndicators(tabID, allPanes: true, reason: "marked read") }

    // MARK: - Editing

    /// Adds a project for a folder you pick, with a launcher that starts Claude there, and
    /// opens its editor.
    func newProject(in windowID: UUID) {
        guard let folder = chooseFolder(title: "New Project", message: "Choose the project’s folder. Its sessions start there.") else { return }
        let name = Self.projectName(folder)
        var project = Project(name: name, folder: folder)
        // Made in a profile's window, it belongs to that profile: Claude browses as it, and it's listed there.
        project.browserProfile = atlast(windowID).homeProfileID
        mutate { $0.projects = ($0.projects ?? []) + [project] }
        editingProject = (project.id, windowID)
    }

    func updateProject(_ id: UUID, _ change: (inout Project) -> Void) {
        mutate { layout in
            guard let i = layout.projects?.firstIndex(where: { $0.id == id }) else { return }
            change(&layout.projects![i])
        }
    }

    /// Removes a project; its tabs stay open, in no project.
    func deleteProject(_ id: UUID) {
        mutate { layout in
            layout.projects?.removeAll { $0.id == id }
            layout.updateAllWindows { $0.removeProject(id) }
        }
        if editingProject?.id == id { editingProject = nil }
    }

    /// Moves a project up (-1) or down (+1) in the sidebar.
    func moveProject(_ id: UUID, by offset: Int) {
        keepColors()
        mutate { layout in
            guard var list = layout.projects, let i = list.firstIndex(where: { $0.id == id }),
                  list.indices.contains(i + offset) else { return }
            list.swapAt(i, i + offset)
            layout.projects = list
        }
    }

    /// Drops a dragged project before or after another one.
    func moveProject(_ id: UUID, nextTo target: UUID, after: Bool) {
        keepColors()
        mutate { $0.moveProject(id, nextTo: target, after: after) }
    }

    /// A color that came from a project's place in the list becomes its own before the
    /// list is reordered, so a project keeps its color when it moves.
    private func keepColors() {
        let colors = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, color(of: $0)) })
        guard projects.contains(where: { $0.color == nil }) else { return }
        mutate { layout in
            for i in (layout.projects ?? []).indices where layout.projects![i].color == nil {
                layout.projects![i].color = colors[layout.projects![i].id]
            }
        }
    }

    func toggleProjectCollapsed(_ id: UUID) {
        updateProject(id) { $0.isCollapsed.toggle() }
    }

    /// Picks a new folder for a project.
    func chooseProjectFolder(_ id: UUID) {
        guard let p = project(id), let folder = chooseFolder(title: "Project Folder", message: "Choose \(p.name)'s folder.", start: p.folder) else { return }
        updateProject(id) { $0.folder = folder }
    }

    /// Puts a tab (or its whole group) into a project, at the end of that project's tabs.
    func moveTab(_ tabID: UUID, toProject projectID: UUID?) {
        guard let wid = layout.windowID(containingTab: tabID), let tab = window(wid)?.tab(tabID) else { return }
        if let g = tab.groupID {
            update(wid) { $0.moveGroup(g, to: .intoProject(projectID)) }
        } else {
            update(wid) { $0.move(tab: tabID, to: .intoProject(projectID)) }
        }
    }

    // MARK: - Starting work

    /// The project's folder, if it's still there.
    func folderIfPresent(_ project: Project) -> String? {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: project.folder, isDirectory: &isDir) && isDir.boolValue ? project.folder : nil
    }

    /// A tab in the project's folder, at the end of its tabs, running `command` if given.
    /// Asks for the folder first when it moved.
    @discardableResult
    func newTab(inProject id: UUID, windowID: UUID, command: String? = nil) -> UUID? {
        guard var project = project(id) else { return nil }
        if folderIfPresent(project) == nil {
            chooseProjectFolder(id)
            guard let moved = self.project(id), folderIfPresent(moved) != nil else { return nil }
            project = moved
        }
        var tab = TerminalTab(cwd: project.folder)
        tab.projectID = id
        update(windowID) { $0.insert(tab, at: .intoProject(id)) }
        showNewChat(in: windowID)
        if self.project(id)?.isCollapsed == true { updateProject(id) { $0.isCollapsed = false } }
        guard let command, !command.trimmingCharacters(in: .whitespaces).isEmpty else { return tab.focusedPaneID }
        enter(command, in: tab.focusedPaneID)
        return tab.focusedPaneID
    }

    /// A new session in the project of the tab you're in, started the way the project's own button does.
    /// A tab in no project: in that tab's folder. `anyAI` false: with Claude, whatever the project or Settings
    /// start with.
    func newSession(in windowID: UUID, message: String? = nil, anyAI: Bool = true) {
        PluginShelf.shared.changedSince = false // a session that has the plugins as they are now
        let active = window(windowID)?.activeTab
        // The project's own AI comes before the one Settings › AI starts with.
        if let project = active.flatMap(project(ofTab:)) {
            newSession(inProject: project.id, windowID: windowID, message: message, anyAI: anyAI)
            return
        }
        let ai = AIAccounts.shared.defaultAI
        if anyAI, ai != .claude, AIAccounts.shared.status(ai).ready {
            newSession(with: ai, in: windowID, message: message)
            return
        }
        newTab(in: windowID)
        guard let tab = window(windowID)?.activeTab, tab.id != active?.id else { return }
        if message?.isEmpty == false { askedAtStart.insert(tab.focusedPaneID) }
        enter(Self.start(AIAccounts.shared.command(.claude), with: message), in: tab.focusedPaneID)
    }

    /// The project's +: with its own AI, or its own way of starting Claude. With `message`, that's its first one.
    /// `anyAI` false: with Claude.
    func newSession(inProject id: UUID, windowID: UUID, message: String? = nil, anyAI: Bool = true) {
        // The project's own AI, else the one Settings › AI starts with.
        let ai = project(id)?.ai.flatMap(AIProvider.init(rawValue:)) ?? AIAccounts.shared.defaultAI
        if anyAI, ai != .claude, AIAccounts.shared.status(ai).ready {
            newSession(with: ai, in: windowID, project: id, message: message)
            return
        }
        let launcher = message?.isEmpty == false ? project(id).flatMap(freshClaudeLauncher)
            : project(id).flatMap { p in p.launchers.first { $0.ai == AIProvider.claude.rawValue }.map { Launcher.chain($0.command, then: "claude") }
                ?? p.launchers.first { $0.ai == nil && $0.command.contains("claude") }?.command }
        let pane = newTab(inProject: id, windowID: windowID, command: Self.start(launcher ?? AIAccounts.shared.command(.claude), with: message))
        if message?.isEmpty == false, let pane { askedAtStart.insert(pane) }
    }

    /// A group's +: as its last session would start one, at the end of the group.
    func newSession(inGroup groupID: UUID) {
        guard let windowID = layout.windowID(containingGroup: groupID), let last = window(windowID)?.tabs(in: groupID).last else { return }
        if window(windowID)?.activeTabID != last.id { update(windowID) { $0.select(last.id) } }
        newSession(in: windowID)
        guard let made = window(windowID)?.activeTab, made.id != last.id else { return }
        update(windowID) { $0.move(tab: made.id, to: .intoGroup(groupID)) }
    }

    /// The project's own way of starting Claude, for a new conversation: not one that picks up an old one
    /// (`-c`, `--resume`), which a message would be added to.
    func freshClaudeLauncher(of project: Project) -> String? {
        if let button = project.launchers.first(where: { $0.ai == AIProvider.claude.rawValue }) { return Launcher.chain(button.command, then: "claude") }
        return project.launchers.first { launcher in
            guard launcher.ai == nil else { return false }
            let words = launcher.command.split(separator: " ").map(String.init)
            return words.contains { $0 == "claude" || $0.hasSuffix("/claude") }
                && !words.contains { ["-c", "--continue", "-r", "--resume", "--from-pr"].contains($0) || $0.hasPrefix("--resume=") }
        }?.command
    }

    static func start(_ command: String, with message: String?) -> String {
        guard let message, !message.isEmpty else { return command }
        // One shell word, line breaks and all. A launcher ending in claude takes it as its prompt.
        return command + " " + RunScript.quoted(message)
    }

    /// A start button: its AI, after what it runs first; or only its command.
    func run(_ launcher: Launcher, of projectID: UUID, in windowID: UUID) {
        guard let ai = launcher.ai.flatMap(AIProvider.init(rawValue:)) else {
            newTab(inProject: projectID, windowID: windowID, command: launcher.command)
            return
        }
        newSession(with: ai, in: windowID, project: projectID, first: launcher.command)
    }

    // MARK: - Helpers

    func chooseFolder(title: String, message: String, start: String? = nil) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: start ?? TerminalSession.homeDirectory)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }

    /// "storefront" → "Storefront", "project42" → "Project42".
    static func projectName(_ folder: String) -> String {
        let base = (folder as NSString).lastPathComponent
        return base.prefix(1).uppercased() + base.dropFirst()
    }

    /// Projects for a layout saved before projects existed: one per repository the tabs
    /// are in (a git worktree counts as its main repository; a folder outside any
    /// repository is its own), largest first. Each group goes where
    /// most of its tabs went; tabs in your home folder stay in no project.
    static func projectsFromFolders(of layout: inout AppLayout) -> [Project] {
        var rootOf: [String: String?] = [:]
        func root(_ cwd: String?) -> String? {
            guard let cwd else { return nil }
            if let known = rootOf[cwd] { return known }
            // Not in a repository: the folder itself (but not your home folder).
            let r = repositoryRoot(cwd) ?? ((cwd as NSString).standardizingPath == TerminalSession.homeDirectory ? nil : cwd)
            rootOf[cwd] = r
            return r
        }
        let allTabs = (layout.windows + layout.closedWindows).flatMap(\.tabs)
        var counts: [String: Int] = [:]
        for t in allTabs { if let r = root(t.cwd) { counts[r, default: 0] += 1 } }
        counts[TerminalSession.homeDirectory] = nil
        let projects = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { Project(name: projectName($0.key), folder: $0.key, launchers: []) }
        let idOf = Dictionary(uniqueKeysWithValues: projects.map { ($0.folder, $0.id) })
        layout.updateAllWindows { w in w.assignProjects { t in root(t.cwd).flatMap { idOf[$0] } } }
        return projects
    }

    /// The repository a folder is in: the nearest folder up with a `.git`; for a worktree
    /// (whose `.git` is a file pointing into another repository's `.git/worktrees/`), that
    /// other repository.
    static func repositoryRoot(_ path: String) -> String? {
        let fm = FileManager.default
        var dir = (path as NSString).standardizingPath
        while dir != "/" && !dir.isEmpty {
            let git = (dir as NSString).appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: git, isDirectory: &isDir) {
                if isDir.boolValue { return dir }
                if let text = try? String(contentsOfFile: git, encoding: .utf8),
                   let line = text.components(separatedBy: "\n").first(where: { $0.hasPrefix("gitdir:") }) {
                    let target = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                    if let r = target.range(of: "/.git/worktrees/") { return String(target[..<r.lowerBound]) }
                }
                return dir
            }
            dir = (dir as NSString).deletingLastPathComponent
        }
        return nil
    }
}

extension AppModel {
    /// The sessions as the sidebar lists them, top to bottom, leaving out the ones folded away: "Needs you",
    /// each project's (pinned first), then those in no project. ⌘1…9 and ⇧⌘[ ] follow this order, not the
    /// order the sessions were opened in, so they go where you put them.
    func sidebarTabs(in windowID: UUID) -> [UUID] {
        guard let window = window(windowID) else { return [] }
        let projects = projects(in: windowID)
        let needing = tabsAsking(in: windowID).map(\.id)
        let moved = Set(needing)
        var ids = needing
        for project in projects where !project.isCollapsed {
            ids += ProjectCard.blocks(window.stripItems(inProject: project.id).without(moved, in: window)).flatMap(\.tabs).map(\.id)
            if isScheduledOpen(project.id) { ids += listedRuns(inProject: project.id, in: windowID).flatMap(rows).map(\.id) }
        }
        for case .tab(let tab) in TabSidebar.itemsInNoProject(window, projects: projects).without(moved, in: window) { ids.append(tab.id) }
        if isScheduledOpen(nil) { ids += listedRuns(inProject: nil, in: windowID).flatMap(rows).map(\.id) }
        // A linked chat that needs you is up there and in its place: once is enough.
        var seen: Set<UUID> = []
        return ids.filter { seen.insert($0).inserted }
    }

    /// ⌘1…⌘8: the nth session in the sidebar; ⌘9 the last.
    func selectSidebarTab(number: Int, in windowID: UUID) {
        let ids = sidebarTabs(in: windowID)
        guard !ids.isEmpty, number >= 1 else { return }
        let i = number == 9 ? ids.count - 1 : number - 1
        guard i < ids.count else { return }
        update(windowID) { $0.select(ids[i]) }
    }

    /// ⇧⌘] and ⇧⌘[: the next or previous session down the sidebar, round to the other end.
    func selectSidebarTab(offset: Int, in windowID: UUID) {
        let ids = sidebarTabs(in: windowID)
        guard !ids.isEmpty else { return }
        // On an earlier run of a routine that's folded: from its row.
        let active = window(windowID)?.activeTab, row = active.flatMap { listedRuns(with: $0) }?.latest.id
        let current = ids.firstIndex { $0 == active?.id } ?? ids.firstIndex { $0 == row } ?? (offset > 0 ? -1 : 0)
        let n = ids.count
        update(windowID) { $0.select(ids[((current + offset) % n + n) % n]) }
    }
}
