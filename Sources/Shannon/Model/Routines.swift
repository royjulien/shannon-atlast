import AppKit
import Observation
import ShannonCore
import AtlastKit

/// Your routines (Scheduled): kept in `routines.json`, looked at every half minute, and once soon after
/// launch so a time missed while Shannon was closed runs then.
@MainActor
@Observable
final class RoutineBook {
    static let shared = RoutineBook()

    private(set) var routines: [Routine] = []
    /// The routine being made or changed, and the window its dialog is in.
    struct Editing { var routine: Routine; var windowID: UUID }
    var editing: Editing?
    @ObservationIgnored private var store: RoutineStore?
    @ObservationIgnored private weak var model: AppModel?

    func start(_ model: AppModel) {
        self.model = model
        let store = RoutineStore(url: model.supportFolder.appendingPathComponent("routines.json"))
        self.store = store
        routines = store.load()
        model.tagRoutineRuns(routines)
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated { RoutineBook.shared.runWhatsDue() }
        }
        // After the windows are back, so a missed run lands in one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { RoutineBook.shared.runWhatsDue() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { RoutineBook.shared.runWhatsDue() }
        }
    }

    func routine(_ id: UUID) -> Routine? { routines.first { $0.id == id } }

    /// New Routine: Scheduled, with the dialog open, for the project of the session you're on, weekdays at 9.
    func startNew(in windowID: UUID) {
        guard let model else { return }
        model.go(to: .scheduled, in: windowID)
        let project = model.window(windowID)?.activeTab.flatMap(model.project(ofTab:)) ?? model.projects.first
        editing = Editing(routine: Routine(name: "", prompt: "", projectID: project?.id, repeats: .weekdays, hour: 9, minute: 0), windowID: windowID)
    }

    func edit(_ routine: Routine, in windowID: UUID) { editing = Editing(routine: routine, windowID: windowID) }

    func add(_ routine: Routine) {
        routines.append(routine)
        save()
    }

    func update(_ routine: Routine) {
        guard let i = routines.firstIndex(where: { $0.id == routine.id }) else { return add(routine) }
        routines[i] = routine
        save()
    }

    func remove(_ id: UUID) {
        routines.removeAll { $0.id == id }
        save()
    }

    func setPaused(_ id: UUID, _ paused: Bool) {
        guard var r = routine(id) else { return }
        r.paused = paused
        // Picked up again from now: what it missed while paused doesn't come at once.
        if !paused { r.startsFrom = Date() }
        update(r)
    }

    func runWhatsDue(now: Date = Date()) {
        for r in routines where r.isDue(now: now) { run(r.id) }
    }

    /// Starts it now, as its time does: in `windowID` (Run Now), else the window you're in, else the first.
    func run(_ id: UUID, in windowID: UUID? = nil) {
        guard var r = routine(id), let model else { return }
        r.lastRun = Date()
        switch model.startRoutine(r, in: windowID) {
        case .success(let tab): r.lastTab = tab; r.problem = nil
        case .failure(let problem): r.problem = problem.message
        }
        update(r)
    }

    private func save() {
        try? store?.save(routines)
    }
}

struct RoutineProblem: Error { let message: String }

extension AppModel {
    /// A routine's run: a new session in its project, named after it and started with its words, without
    /// taking you from what you're doing. It shows in the sidebar, and says when it needs you or is done.
    func startRoutine(_ routine: Routine, in chosen: UUID? = nil) -> Result<UUID, RoutineProblem> {
        let key = (NSApp.keyWindow as? TerminalWindow)?.windowID
        // With every window closed, one comes back behind what you're doing.
        let windowID = chosen ?? key.flatMap { window($0) != nil ? $0 : nil } ?? layout.windows.first?.id ?? newWindow(open: false)
        if windows?.isOpen(windowID) == false { windows?.openBehind(windowID) }
        var command = "claude"
        var tab: TerminalTab
        if let id = routine.projectID {
            guard let project = project(id) else { return .failure(RoutineProblem(message: "Its project was removed. Pick another one.")) }
            guard FileManager.default.fileExists(atPath: project.folder) else {
                return .failure(RoutineProblem(message: "The folder of \(project.name) isn’t there anymore."))
            }
            tab = TerminalTab(cwd: project.folder)
            tab.projectID = id
            if let launcher = freshClaudeLauncher(of: project) { command = launcher }
        } else {
            tab = TerminalTab(cwd: TerminalSession.homeDirectory)
        }
        tab.customTitle = routine.name
        tab.routineID = routine.id
        retireRuns(of: routine.id)
        // Another AI, when it was given one and it's ready (Settings › AI); Claude otherwise.
        if let ai = routine.ai, ai != .claude {
            guard AIAccounts.shared.status(ai).ready else {
                return .failure(RoutineProblem(message: "\(ai.name) isn’t signed in. Sign in from Settings › AI."))
            }
            command = AIAccounts.shared.command(ai) + (ai == .google ? " -i" : "")
            tab.updatePane(tab.focusedPaneID) { $0.ai = ai }
        }
        let made = tab
        update(windowID) { window in
            if let id = routine.projectID { window.insert(made, at: .intoProject(id), select: false) }
            else { _ = window.addTab(made, nextToActive: false, select: false) }
        }
        askedAtStart.insert(made.focusedPaneID)
        enter(Self.start(command, with: routine.prompt), in: made.focusedPaneID)
        return .success(made.id)
    }

    /// Earlier runs of a routine that are done and seen give way to the new one: one run per routine stays
    /// listed, plus any still working (its agents or a workflow too, though the chat is free), waiting for you, or
    /// done and not looked at yet.
    private func retireRuns(of routine: UUID) {
        for window in layout.windows {
            for old in window.tabs where old.routineID == routine && status(ofTab: old) < .working && old.paneIDs.allSatisfy({ pane in
                agents[pane]?.status != .busy && (agents[pane]?.usage).map { $0.runningAgents + $0.running(.workflow) == 0 } != false
            }) {
                closeTab(old.id)
            }
        }
    }

    /// Runs from before runs were marked: the sessions named after a routine, in its project.
    func tagRoutineRuns(_ routines: [Routine]) {
        for window in layout.windows {
            for tab in window.tabs where tab.routineID == nil {
                guard let r = routines.first(where: { tab.id == $0.lastTab || (tab.customTitle == $0.name && tab.projectID == $0.projectID) }) else { continue }
                updateTab(tab.id) { $0.routineID = r.id }
            }
        }
    }

    /// The runs a project's Scheduled lists: not those of a routine that runs in the background.
    func listedRuns(inProject id: UUID?, in windowID: UUID) -> [TerminalTab] {
        let asking = Set(tabsAsking(in: windowID).map(\.id)) // listed under Needs you instead
        return (window(windowID)?.routineRuns(inProject: id) ?? []).filter { tab in
            !asking.contains(tab.id) && tab.routineID.flatMap { RoutineBook.shared.routine($0) }?.hidesRuns != true
        }
    }

    func isScheduledOpen(_ project: UUID?) -> Bool { scheduledOpen.contains(project?.uuidString ?? "") }

    func toggleScheduledOpen(_ project: UUID?) {
        let key = project?.uuidString ?? ""
        if scheduledOpen.remove(key) == nil { scheduledOpen.insert(key) }
    }

    /// Asked by Claude (routine_create): a routine in the project of the chat that asked.
    func scheduleRoutine(name: String, prompt: String, every: String, time: String?, weekday: String?, for caller: ClaudeCaller) async -> String {
        let repeats: Routine.Repeat
        switch every.lowercased() {
        case "hour", "hourly": repeats = .hourly
        case "day", "daily": repeats = .daily
        case "weekday", "weekdays": repeats = .weekdays
        case "week", "weekly": repeats = .weekly
        default: return "every must be hour, day, weekday or week."
        }
        var hour = 9, minute = 0
        if let time, !time.isEmpty {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return "time must be HH:MM, 24-hour, like 07:30." }
            (hour, minute) = (parts[0], parts[1])
        }
        var day = 2
        if repeats == .weekly {
            let names = Calendar(identifier: .gregorian).weekdaySymbols.map { $0.lowercased() }
            guard let w = weekday?.lowercased(), let i = names.firstIndex(where: { $0.hasPrefix(w.prefix(3)) }) else {
                return "A weekly routine needs weekday, like monday."
            }
            day = i + 1
        }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !words.isEmpty else { return "A routine needs a name and a prompt." }
        let project = project(of: caller)
        let routine = Routine(name: clean, prompt: words, projectID: project?.id, repeats: repeats, hour: hour, minute: minute, weekday: day)
        // Asked twice (a retry), it's the same routine.
        if let same = RoutineBook.shared.routines.first(where: { $0.name == clean && $0.prompt == words && $0.projectID == project?.id }) {
            return "“\(same.name)” is already scheduled: \(same.schedule().lowercasedFirst). Nothing was added."
        }
        let place = project.map { "in \($0.name)" } ?? "in your home folder"
        let window = sessions.pane(ofProcess: caller.pid).flatMap { layout.location(ofPane: $0)?.windowID }.flatMap(nsWindow)
        guard await Dialogs.shared.confirm("Add a routine for Claude?",
                                           "“\(clean)”, \(routine.schedule().lowercasedFirst), \(place):\n\n\(words)\n\nEach time, a new session does this, signed in to the web as this project. You can pause or remove it under Scheduled.",
                                           action: "Add Routine", in: window) else {
            return "The user didn’t want this routine, so it wasn’t added. Don’t schedule it another way."
        }
        RoutineBook.shared.add(routine)
        let next = routine.next(after: Date()).formatted(date: .abbreviated, time: .shortened)
        return "Scheduled “\(clean)”: \(routine.schedule().lowercasedFirst)" + (project.map { ", in \($0.name)" } ?? ", in the home folder")
            + ". First run: \(next). The user can pause, change or remove it under Scheduled in Shannon's sidebar."
    }

    func listRoutines() -> String {
        let all = RoutineBook.shared.routines
        guard !all.isEmpty else { return "No routines yet." }
        return all.map { r in
            "\(r.name) · \(r.schedule())\(r.paused ? " · paused" : "") · \(r.projectID.flatMap(project)?.name ?? "home folder")"
        }.joined(separator: "\n")
    }
}

extension String {
    /// "Every day" → "every day".
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

extension AppModel {
    /// The name a Claude session goes by: its tab's, if it's open here, else the one in its file.
    func chatTitle(session id: String) -> String? {
        if let pane = agents.first(where: { $0.value.sessionID == id })?.key, let (_, tab) = layout.location(ofPane: pane) {
            return title(ofPane: pane, in: tab)
        }
        return ClaudeLibrary.shared.title(ofSession: id)
    }

    /// Goes to the chat a session is: its tab if it's open, else a new one that resumes it in its folder.
    /// Returns that tab.
    @discardableResult
    func openChat(session id: String, folder: String?, in windowID: UUID) -> UUID? {
        openChat(AgentSessionRef(sessionID: id, title: nil, arguments: ["claude"], cwd: folder), in: windowID)
    }

    @discardableResult
    func openChat(_ session: AgentSessionRef, in windowID: UUID) -> UUID? {
        let id = session.sessionID, folder = session.cwd
        let shown = agents.first { $0.value.sessionID == id }?.key
            ?? layout.windows.flatMap(\.tabs).flatMap(\.panes).first { $0.agentSession?.sessionID == id && agents[$0.id] == nil }?.id
        if let pane = shown, let (home, tab) = layout.location(ofPane: pane) {
            if agents[pane] == nil { resumeAgent(pane) } // it stopped there: it goes on there
            if tab.isSplit { focusPane(pane) }
            open(tab.id)
            if home != windowID { windows?.focusWindow(for: home) }
            return tab.id
        }
        let cwd = folder ?? TerminalSession.homeDirectory
        guard FileManager.default.fileExists(atPath: cwd) else {
            Task { await Dialogs.shared.tell("That chat’s folder isn’t there anymore", Folder.short(cwd), in: nsWindow(windowID)) }
            return nil
        }
        var tab = TerminalTab(cwd: cwd)
        let project = Project.holding(folder: cwd, in: projects)
        tab.projectID = project?.id
        let made = tab
        update(windowID) { $0.insert(made, at: project.map { .intoProject($0.id) } ?? .end) }
        showNewChat(in: windowID)
        let pane = made.focusedPaneID
        updatePane(pane) { $0.agentSession = session; $0.ai = session.ai }
        if let title = session.title { updateTab(made.id) { $0.autoTitle = title } }
        resumeAgent(pane)
        if let kept = draftStore.take(session: id) { putBack(kept, in: pane) }
        return made.id
    }

    /// A command to finish in a terminal of its own, where it can ask you things.
    func runInNewSession(_ command: String, in windowID: UUID) {
        var tab = TerminalTab(cwd: TerminalSession.homeDirectory)
        tab.customTitle = command.split(separator: " ").prefix(4).joined(separator: " ")
        let made = tab
        update(windowID) { _ = $0.addTab(made, nextToActive: false) }
        showNewChat(in: windowID)
        enter(command, in: made.focusedPaneID)
    }
}
