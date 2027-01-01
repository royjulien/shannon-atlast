import AppKit
import AtlastKit
import PhoneLink
import ShannonCore
import SwiftUI

/// What the phone sees of the chats, and what it asks for, in Shannon's own terms.
extension AppModel {
    /// The chats as the sidebar has them: each profile's projects, and of a schedule only the latest run (the others are there, unlisted), and none of one you hid.
    func chatsForPhone() -> ChatList {
        var list = ChatList()
        list.mac = PhoneDesk.macName
        var profiles: [String: String] = [:], order: [String] = [], groups: [ChatList.Group] = []
        for window in layout.windows {
            let browser = atlast(window.id)
            guard !browser.isPrivate else { continue }
            let profile = browser.homeProfileID
            if profiles[profile] == nil { profiles[profile] = browser.homeProfileName; order.append(profile) }
            for group in window.groups.values {
                let color = group.color.nsColor, ink = NSColor(group.color.onColor)
                groups.append(.init(id: group.id, name: group.name, dark: color.hex(dark: true), light: color.hex(dark: false), inkDark: ink.hex(dark: true), inkLight: ink.hex(dark: false), isFolded: group.isCollapsed))
            }
            let latest = Set(RoutineRuns.grouped(window.tabs.filter { $0.routineID != nil }, routines: []).map(\.latest.id))
            for tab in window.tabs {
                for pane in tab.paneIDs {
                    guard let ai = ai(ofPane: pane) else { continue }
                    let state = phoneState(ofPane: pane, in: tab)
                    var chat = ChatList.Chat(id: pane, title: title(ofPane: pane, in: tab), ai: ai.rawValue, profile: profile, project: tab.projectID, state: state,
                                            asks: state == .needsYou ? question(ofPane: pane) ?? "\(ai.name) needs you" : nil, scheduled: tab.routineID != nil)
                    // Still there to open, from Scheduled.
                    if tab.routineID != nil, state != .needsYou, isHidden(tab) || !latest.contains(tab.id) { chat.isUnlisted = true }
                    (chat.group, chat.isPinned) = (tab.groupID, tab.important == true ? true : nil)
                    if state == .done, hasBackgroundWork(pane: pane) { chat.runsOn = true }
                    // Under the chat it helps, by the pane that one's AI is in.
                    if let lead = tab.helps.flatMap({ window.tab($0) }) { chat.helps = chatPane(of: lead) }
                    if tab.foldsHelpers == true, pane == chatPane(of: tab) { chat.foldsHelpers = true }
                    list.chats.append(chat)
                }
            }
            for project in projects(in: window.id) {
                if let i = list.projects.firstIndex(where: { $0.id == project.id }) {
                    if !list.projects[i].profiles.contains(profile) { list.projects[i].profiles.append(profile) }
                    continue
                }
                let color = color(of: project).nsColor
                var new = ChatList.Project(id: project.id, name: project.name, dark: color.hex(dark: true), light: color.hex(dark: false), profiles: [profile])
                (new.isFolded, new.isScheduledFolded) = (project.isCollapsed, !isScheduledOpen(project.id))
                list.projects.append(new)
            }
        }
        // In the sidebar's order, whichever window lists it first.
        let places = Dictionary(projects.enumerated().map { ($1.id, $0) }) { a, _ in a }
        list.projects.sort { places[$0.id] ?? 0 < places[$1.id] ?? 0 }
        let pictures = PhonePlaces.shared.pictureKeys()
        list.profiles = order.map { .init(id: $0, name: profiles[$0] ?? "", color: AtlastHost.profileColor($0), picture: pictures[$0]) }
        // A dictionary has no order of its own, and a list that differs is sent again.
        list.groups = groups.sorted { $0.id.uuidString < $1.id.uuidString }
        list.isScheduledFolded = !isScheduledOpen(nil)
        list.look = .init(isLight: Appearance.shared.showsLight, isCompact: UserDefaults.standard.bool(forKey: SidebarDensity.key),
                          scale: interfaceScale("sidebar"), chatScale: ReaderZoom.shared.scale)
        list.givesSignIns = PhoneDesk.shared.givesSignIns
        let usual = AIAccounts.shared.defaultAI
        list.usual = usual.rawValue
        list.ais = readyAIs.sorted { ($0 == usual ? 0 : 1) < ($1 == usual ? 0 : 1) }.map { .init(id: $0.rawValue, name: $0.name) }
        return list
    }

    func phoneState(ofPane pane: UUID, in tab: TerminalTab) -> ChatState {
        switch status(ofPane: pane, in: tab) {
        case .none, .idle, .activity: .quiet
        case .background: .background
        case .working: .working
        case .finished: .done
        case .needsYou: .needsYou
        }
    }

    /// A new chat, without taking you from what's open on the Mac: the phone's, started as a schedule's are.
    func startFromPhone(_ text: String, files: [URL], ai wanted: AIProvider?, project projectID: UUID?, profile: String?) -> Result<UUID, RoutineProblem> {
        let project = projectID.flatMap(project)
        if projectID != nil, project == nil { return .failure(RoutineProblem(message: "That project isn’t on your Mac anymore.")) }
        if let project, folderIfPresent(project) == nil { return .failure(RoutineProblem(message: "The folder of \(project.name) isn’t there anymore.")) }
        let ai = wanted ?? project?.ai.flatMap(AIProvider.init(rawValue:)) ?? AIAccounts.shared.defaultAI
        guard ai == .claude || AIAccounts.shared.status(ai).ready else { return .failure(RoutineProblem(message: "\(ai.name) isn’t signed in on your Mac.")) }

        var tab = TerminalTab(cwd: project?.folder ?? TerminalSession.homeDirectory)
        tab.projectID = projectID
        var command = AIAccounts.shared.command(ai)
        if ai == .claude { command = project.flatMap(freshClaudeLauncher) ?? command } else { tab.updatePane(tab.focusedPaneID) { $0.ai = ai } }
        command += ai.firstMessageFlag
        let made = tab
        let windowID = Routine.window(profile: profile ?? project?.browserProfile, project: projectID, in: layout.windows, preferred: []) {
            atlastWindows[$0.id]?.homeProfileID ?? $0.browserProfile
        } ?? newWindow(profile: profile)
        if windows?.isOpen(windowID) == false { windows?.openBehind(windowID) }
        update(windowID) { window in
            if let projectID { window.insert(made, at: .intoProject(projectID), select: false) } else { _ = window.addTab(made, nextToActive: false, select: false) }
        }
        let pane = made.focusedPaneID
        askedAtStart.insert(pane)
        let list = files.isEmpty ? "" : (text.isEmpty ? "" : "\n\n") + "Attached files:\n" + files.map { "- " + $0.path }.joined(separator: "\n")
        enter(Self.start(command, with: text + list), in: pane)
        return .success(pane)
    }

    /// Its AI is there, started again first when it was still to come back.
    func readyForPhone(_ pane: UUID) async -> Bool {
        if agents[pane] == nil, recovery(pane) != nil { resumeAgent(pane) }
        for _ in 0..<120 where !runs(pane) {
            guard layout.location(ofPane: pane) != nil else { return false }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return runs(pane)
    }

    /// Asked of the Mac itself: just awake, Shannon can still think it's there, and your words would go to the shell.
    private func runs(_ pane: UUID) -> Bool {
        guard agents[pane] != nil else { return false }
        guard let process = sessions.existing(pane)?.view.process else { return true }
        return ProcessInspector.foregroundGroup(ptyFD: process.childfd) != process.shellPid
    }
}

private extension NSColor {
    func hex(dark: Bool) -> UInt32 {
        var value: UInt32 = 0
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            guard let c = usingColorSpace(.sRGB) else { return }
            value = UInt32((c.redComponent * 255).rounded()) << 16 | UInt32((c.greenComponent * 255).rounded()) << 8 | UInt32((c.blueComponent * 255).rounded())
        }
        return value
    }
}
