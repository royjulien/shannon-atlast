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

    /// Hidden, its runs aren't in the sidebar and color nothing there: they're under Scheduled, unless one needs you.
    func setHidden(_ ids: [UUID], _ hidden: Bool) {
        for id in ids {
            guard var r = routine(id) else { continue }
            r.hidesRuns = hidden ? true : nil
            update(r)
        }
    }

    func runWhatsDue(now: Date = Date()) {
        for r in routines where r.isDue(now: now) { run(r.id) }
    }

    /// Starts it now, as its time does, in a window of its profile: `windowID` (Run Now) or the one you're in, if they are.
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
    /// A routine's run: a new conversation in its project, named after it and started with its words, without
    /// taking you from what you're doing. The runs before it are read above it, in the same session. It shows in the sidebar, and says when it needs you or is done.
    func startRoutine(_ routine: Routine, in chosen: UUID? = nil) -> Result<UUID, RoutineProblem> {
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
        tab.ranAt = Date()
        // Another AI, when it was given one and it's ready (Settings › AI); Claude otherwise.
        if let ai = routine.ai, ai != .claude {
            guard AIAccounts.shared.status(ai).ready else {
                return .failure(RoutineProblem(message: "\(ai.name) isn’t signed in. Sign in from Settings › AI."))
            }
            command = AIAccounts.shared.command(ai) + (ai == .google ? " -i" : "")
            tab.updatePane(tab.focusedPaneID) { $0.ai = ai }
        }
        if let own = routine.profile {
            guard AtlastHost.profileName(own) != nil else { return .failure(RoutineProblem(message: "Its browser profile was removed. Pick another one.")) }
            tab.browserProfile = own
        }
        let made = tab
        // Never in the window you happen to be in, if that's another profile's: a job for work isn't listed in your own.
        let key = (NSApp.keyWindow as? TerminalWindow)?.windowID
        let windowID = Routine.window(profile: profile(of: routine), project: routine.projectID, in: layout.windows, preferred: [chosen, key].compactMap { $0 }) {
            atlastWindows[$0.id]?.homeProfileID ?? $0.browserProfile
        } ?? newWindow(profile: profile(of: routine))
        if windows?.isOpen(windowID) == false { windows?.openBehind(windowID) } // behind what you're doing
        update(windowID) { window in
            if let id = routine.projectID { window.insert(made, at: .intoProject(id), select: false) }
            else { _ = window.addTab(made, nextToActive: false, select: false) }
        }
        askedAtStart.insert(made.focusedPaneID)
        enter(Self.start(command, with: routine.prompt), in: made.focusedPaneID)
        foldRuns(of: routine.id)
        return .success(made.id)
    }

    /// The profile a routine runs in: its own, else its project's. Nil if neither has one that's still there.
    func profile(of routine: Routine) -> String? {
        [routine.profile, routine.projectID.flatMap(project)?.browserProfile].compactMap { $0 }.first { AtlastHost.profileName($0) != nil }
    }

    /// A window for a routine's run, not shown yet, when its profile has none.
    func newWindow(profile: String?) -> UUID {
        var made = WindowLayout()
        made.browserProfile = profile
        mutate { $0.windows.append(made) }
        return made.id
    }

    /// Goes to a chat, in whichever window it is.
    func goTo(chat tabID: UUID) {
        open(tabID)
        if let home = windowID(containingTab: tabID) { windows?.focusWindow(for: home) }
    }

    /// One session per routine: its earlier runs' conversations go above the latest one's, and their sessions close.
    /// `read`: only those with nothing new, as Shannon opens (what's unread stays blue until you look).
    func foldRuns(of routine: UUID, onlyRead read: Bool = false) {
        let runs = layout.windows.flatMap(\.tabs).filter { $0.routineID == routine && $0.groupID == nil }
        guard let all = RoutineRuns.grouped(runs, routines: []).first, case let latest = all.latest, !all.earlier.isEmpty else { return }
        let done = all.earlier.filter { canFold($0) && !(read && status(ofTab: $0) == .finished) }
        guard !done.isEmpty else { return }
        let before = done.flatMap { run -> [EarlierRun] in
            guard let pane = run.panes.first, let session = pane.agentSession else { return run.earlierRuns ?? [] }
            return (run.earlierRuns ?? []) + [EarlierRun(session: session, ranAt: run.ranAt, transcript: agents[pane.id]?.transcriptPath)]
        }
        updateTab(latest.id) { $0.earlierRuns = EarlierRun.kept(before + ($0.earlierRuns ?? [])) }
        for run in done {
            // The one its window was left on: still this routine's session, so its latest run.
            if let home = windowID(containingTab: run.id), window(home)?.activeTabID == run.id, window(home)?.tab(latest.id) != nil {
                update(home) { $0.select(latest.id) }
            }
            closeTab(run.id)
        }
    }

    /// Done, and nothing of yours in it: not at work (its agents or a workflow neither, though the chat is free), nor
    /// waiting for you, nor what you're reading or writing in, nor one you split.
    private func canFold(_ run: TerminalTab) -> Bool {
        let status = status(ofTab: run)
        guard status < .working || status == .finished, !run.isSplit, !isTabVisible(run.id) else { return false }
        // Just started, its AI isn't up yet.
        if run.paneIDs.contains(where: askedAtStart.contains), let ran = run.ranAt, Date().timeIntervalSince(ran) < 120 { return false }
        return run.paneIDs.allSatisfy { pane in
            let draft = readerDrafts[pane]
            return draft?.text.isEmpty != false && draft?.files.isEmpty != false && draft?.pending.isEmpty != false
                && agents[pane]?.status != .busy && (agents[pane]?.usage).map { $0.runningAgents + $0.running(.workflow) == 0 } != false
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
        for r in routines { // nor did they say when they ran
            if let last = r.lastTab, let at = r.lastRun, layout.windows.contains(where: { $0.tab(last).map { $0.ranAt == nil } == true }) { updateTab(last) { $0.ranAt = at } }
            foldRuns(of: r.id, onlyRead: true)
        }
    }

    /// The runs a project's Scheduled lists, one entry per routine: not those of a routine you hid.
    func listedRuns(inProject id: UUID?, in windowID: UUID, hiddenToo: Bool = false) -> [RoutineRuns] {
        let asking = Set(tabsAsking(in: windowID).map(\.id)) // listed under Needs you instead
        return RoutineRuns.grouped((window(windowID)?.routineRuns(inProject: id) ?? []).filter { tab in
            !asking.contains(tab.id) && (hiddenToo || !isHidden(tab))
        }, routines: RoutineBook.shared.routines.map(\.id))
    }

    /// The runs a session goes with, when it's a routine's, hidden or not.
    func listedRuns(with tab: TerminalTab) -> RoutineRuns? {
        guard tab.routineID != nil, let home = windowID(containingTab: tab.id) else { return nil }
        return listedRuns(inProject: tab.projectID, in: home, hiddenToo: true).first { $0.all.contains { $0.id == tab.id } }
    }

    /// A run of a routine you hid from the sidebar. One you put in a group is there because you want it there.
    func isHidden(_ tab: TerminalTab) -> Bool {
        tab.groupID == nil && tab.routineID.flatMap { RoutineBook.shared.routine($0) }?.hidesRuns == true
    }

    /// The sessions a project's circle speaks for: all but the hidden runs, which count only when one needs you.
    func shownTabs(inProject id: UUID?, in windowID: UUID) -> [TerminalTab] {
        (window(windowID)?.tabs(inProject: id) ?? []).filter { !isHidden($0) || status(ofTab: $0) == .needsYou }
    }

    /// The sessions of a routine's entry that have a row: its latest run, and the earlier ones once unfolded.
    func rows(of runs: RoutineRuns) -> [TerminalTab] { earlierRunsOpen.contains(runs.id) ? runs.all : [runs.latest] }

    func toggleEarlierRuns(_ routine: UUID) {
        if earlierRunsOpen.remove(routine) == nil { earlierRunsOpen.insert(routine) }
    }

    /// The × of a routine's folded row: the row goes, not only its latest run.
    func requestClose(_ runs: RoutineRuns) {
        guard let home = windowID(containingTab: runs.latest.id) else { return }
        requestClose(runs.all, in: home, title: runs.earlier.isEmpty ? "Close “\(runs.latest.displayTitle)”?" : "Close \(runs.all.count) runs of “\(runs.latest.displayTitle)”?")
    }

    func isScheduledOpen(_ project: UUID?) -> Bool { scheduledOpen.contains(project?.uuidString ?? "") }

    func toggleScheduledOpen(_ project: UUID?) {
        let key = project?.uuidString ?? ""
        if scheduledOpen.remove(key) == nil { scheduledOpen.insert(key) }
    }

    /// Asked by Claude (routine_create): a routine in the project of the chat that asked.
    func scheduleRoutine(name: String, prompt: String, every: String, time: String?, weekday: String?, for caller: ClaudeCaller) async -> String {
        var routine = Routine(name: "", prompt: "", projectID: nil)
        if let wrong = routine.set(every: every, time: time, weekday: weekday) { return wrong }
        // Without what you couldn't see in the question below: what you say yes to is what runs.
        let clean = TypedText.command(name).trimmingCharacters(in: .whitespacesAndNewlines)
        let words = TypedText.command(prompt).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !words.isEmpty else { return "A routine needs a name and a prompt." }
        let project = project(of: caller)
        (routine.name, routine.prompt, routine.projectID) = (clean, words, project?.id)
        let home = sessions.pane(ofProcess: caller.pid).flatMap { layout.location(ofPane: $0)?.windowID }
        // It runs as the chat that asked browses, else as the window it's in.
        let own = profileRules(for: caller)?.profile ?? home.map { atlast($0).homeProfileID }
        if own != project?.browserProfile { routine.profile = own }
        // Asked twice (a retry), it's the same routine.
        if let same = RoutineBook.shared.routines.first(where: { $0.name == clean && $0.prompt == words && $0.projectID == project?.id }) {
            return "“\(same.name)” is already scheduled: \(same.schedule().lowercasedFirst). Nothing was added."
        }
        let place = project.map { "in \($0.name)" } ?? "in your home folder"
        let window = home.flatMap(nsWindow)
        let account = AtlastHost.profileName(profile(of: routine)).map { "as “\($0)”" } ?? "as this project"
        guard await Dialogs.shared.confirm("Add a routine for Claude?",
                                           "“\(clean)”, \(routine.schedule().lowercasedFirst), \(place):\n\n\(words)\n\nEach time, a new session does this, signed in to the web \(account). You can pause or remove it under Scheduled.",
                                           action: "Add Routine", quiet: true, in: window) else {
            return "The user didn’t want this routine, so it wasn’t added. Don’t schedule it another way."
        }
        RoutineBook.shared.add(routine)
        let next = routine.next(after: Date()).formatted(date: .abbreviated, time: .shortened)
        return "Scheduled “\(clean)”: \(routine.schedule().lowercasedFirst)" + (project.map { ", in \($0.name)" } ?? ", in the home folder")
            + ". First run: \(next). The user can pause, change or remove it under Scheduled in Shannon's sidebar."
    }

    /// Asked by Claude (routine_change): one of your routines paused, picked up again, deleted or rewritten. You say yes first.
    func changeRoutine(_ change: RoutineChange, for caller: ClaudeCaller) async -> String {
        let book = RoutineBook.shared, wanted = change.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var named = book.routines.filter { $0.name.lowercased() == wanted }
        if named.count > 1 { named = named.filter { $0.projectID == project(of: caller)?.id } }
        guard named.count == 1 else {
            return named.isEmpty ? "No routine has exactly that name here. These are scheduled:\n\(listRoutines())" : "Several routines have that name. The user can change them under Scheduled in Shannon's sidebar."
        }
        let old = named[0]
        var new = old
        let window = sessions.pane(ofProcess: caller.pid).flatMap { layout.location(ofPane: $0)?.windowID }.flatMap(nsWindow)
        let title: String, text: String, action: String
        switch change.action.lowercased() {
        case "pause":
            guard !old.paused else { return "“\(old.name)” is already paused." }
            (title, text, action) = ("Pause “\(old.name)”?", "It won’t run until you turn it back on, under Scheduled.", "Pause")
        case "resume":
            guard old.paused else { return "“\(old.name)” isn’t paused." }
            (title, text, action) = ("Turn “\(old.name)” back on?", "\(old.schedule()), it does this again:\n\n\(old.prompt)", "Turn Back On")
        case "delete":
            (title, text, action) = ("Delete “\(old.name)”?", "\(old.schedule()). It won’t run again. Sessions it already started stay.", "Delete")
        case "edit":
            if let name = change.newName.map(TypedText.command)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { new.name = name }
            if let prompt = change.prompt.map(TypedText.command)?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty { new.prompt = prompt }
            if change.every != nil || change.time != nil || change.weekday != nil,
               let wrong = new.set(every: change.every ?? old.repeats.word, time: change.time ?? String(format: "%02d:%02d", old.hour, old.minute), weekday: change.weekday) { return wrong }
            guard new != old else { return "That’s how “\(old.name)” already is. Nothing was changed." }
            (title, text, action) = ("Change “\(old.name)”?", "“\(new.name)”, \(new.schedule().lowercasedFirst):\n\n\(new.prompt)", "Change It")
        default: return "do must be pause, resume, delete or edit."
        }
        let place = old.projectID.flatMap(self.project).map { "In \($0.name)" } ?? "In your home folder"
        let account = AtlastHost.profileName(profile(of: old)).map { ", signed in to the web as “\($0)”" } ?? ""
        guard await Dialogs.shared.confirm(title, "\(text)\n\n\(place)\(account). Claude asks for this.", action: action, danger: action == "Delete", quiet: true, in: window) else {
            return "The user didn’t want that, so “\(old.name)” stays as it is. Don’t ask again unless they bring it up."
        }
        // As it is now: it may have run, or be gone, while the question was up.
        guard var now = book.routine(old.id) else { return "“\(old.name)” is already gone." }
        switch action {
        case "Pause": book.setPaused(old.id, true); return "Paused “\(old.name)”."
        case "Turn Back On": book.setPaused(old.id, false); return "“\(old.name)” is back on. Next run: \(now.next(after: Date()).formatted(date: .abbreviated, time: .shortened))."
        case "Delete": book.remove(old.id); return "Deleted “\(old.name)”. It won’t run again."
        default:
            now.edit(as: new)
            book.update(now)
            return "Changed “\(now.name)”: \(now.schedule().lowercasedFirst). Next run: \(now.next(after: Date()).formatted(date: .abbreviated, time: .shortened))."
        }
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
