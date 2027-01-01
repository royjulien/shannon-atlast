import AppKit
import ShannonCore

/// Owns every live TerminalSession, keyed by pane id (a tab's own pane has the
/// tab's id). Sessions are created lazily the first time a pane is shown, so a
/// restored layout with many tabs only spawns shells for tabs the user actually opens.
@MainActor
final class SessionRegistry {
    weak var model: AppModel?
    private var sessions: [UUID: TerminalSession] = [:]
    /// Which pane a process was found in, and that pane's shell then.
    private var panesByProcess: [pid_t: (pane: UUID, shell: pid_t, started: Double?)] = [:]

    /// Smart, or Terminal.app's default profile when asked for (see `TerminalProfile.load`).
    let profile = TerminalProfile.load()

    /// User zoom (⌘+/⌘-); nil means the profile's own size.
    private(set) var fontSizeOverride: CGFloat? = {
        let saved = UserDefaults.standard.double(forKey: "fontSize")
        return saved > 0 ? CGFloat(saved) : nil
    }()

    var fontSize: CGFloat { fontSizeOverride ?? profile.font.pointSize }

    /// Chat zooms with the terminal.
    func syncReaderZoom() { ReaderZoom.shared.scale = fontSize / profile.font.pointSize }

    func existing(_ paneID: UUID) -> TerminalSession? { sessions[paneID] }

    /// Returns the pane's session, starting its shell if needed.
    func session(for paneID: UUID, cwd: String?) -> TerminalSession {
        if let s = sessions[paneID] { return s }
        let s = TerminalSession(paneID: paneID, profile: profile, fontSize: fontSizeOverride)
        s.onChange = { [weak self] s in
            self?.model?.sessionUpdated(paneID: s.paneID, autoTitle: s.autoTitle, cwd: s.currentDirectory)
            self?.model?.agentUpdated(paneID: s.paneID, agent: s.agent, ref: s.agentRef,
                                      agentStillRunning: s.agentStillRunning, tmux: s.tmuxSession)
            self?.model?.claudeAsksFirst(pane: s.paneID, s.claudeAsksFirst)
        }
        s.mayOpenQuestions = { [weak self] in self?.model?.mayOpenQuestions(paneID) ?? false }
        s.isPutOff = { [weak self] asked in asked != nil && self?.model?.putOff[paneID] == asked }
        s.onCommand = { [weak self] s in self?.model?.running[s.paneID] = s.commandLine }
        s.onBell = { [weak self] s in self?.model?.rang(pane: s.paneID) }
        s.onOutput = { [weak self] s in self?.model?.markActivity(pane: s.paneID) }
        s.onFocus = { [weak self] s in self?.model?.focusPane(s.paneID) }
        s.onReturn = { [weak self] s in self?.model?.prompted[s.paneID] = Date() }
        s.onFileLink = { [weak self] s, link, how in self?.model?.openFile(link, from: s.paneID, as: how) }
        s.onExit = { [weak self] s, code in self?.sessionExited(s, code: code) }
        sessions[paneID] = s
        s.start(cwd: cwd)
        return s
    }

    /// The pane a process runs in: the one whose shell is among its parents.
    func pane(ofProcess pid: pid_t) -> UUID? {
        guard pid > 1 else { return nil }
        // Its parents don't change while it runs, and the browser asks on every redraw.
        // One that ended keeps its pane, until another gets its number.
        let started = ProcessInspector.startTime(of: pid)
        if let known = panesByProcess[pid], sessions[known.pane]?.shellPid == known.shell, started == nil || started == known.started { return known.pane }
        // One outside Shannon (Claude desktop) stays outside: looked up again once a minute, not on every redraw.
        if let missed = outsideProcesses[pid], missed.started == started, Date.now.timeIntervalSince(missed.at) < 60 { return nil }
        guard let pane = findPane(ofProcess: pid), let shell = sessions[pane]?.shellPid else {
            outsideProcesses[pid] = (.now, started)
            return nil
        }
        outsideProcesses[pid] = nil
        panesByProcess[pid] = (pane, shell, started)
        return pane
    }

    private var outsideProcesses: [pid_t: (at: Date, started: Double?)] = [:]

    /// The pane a process already gone most likely came from (`open`, run by a tool to show a sign-in page):
    /// the one holding the newest process started just before it. Pids go up as processes start, so the
    /// program that ran it is the closest one below it still running in a pane. Only processes started in
    /// the last 10 minutes, at most `gap` pids before it: past that, nil rather than a guess.
    func pane(startedJustBefore pid: pid_t, gap: pid_t = 600) -> UUID? {
        guard pid > gap else { return nil }
        let now = Date.now.timeIntervalSince1970
        var best: (pid: pid_t, pane: UUID)?
        for session in sessions.values where session.shellPid > 0 {
            var stack = ProcessInspector.children(of: session.shellPid)
            var looked = 0
            while let p = stack.popLast(), looked < 500 {
                looked += 1
                stack += ProcessInspector.children(of: p)
                guard p < pid, pid - p <= gap, p > (best?.pid ?? 0),
                      let start = ProcessInspector.startTime(of: p), now - start < 600 else { continue }
                best = (p, session.paneID)
            }
        }
        return best?.pane
    }

    private func findPane(ofProcess pid: pid_t) -> UUID? {
        let shells = Dictionary(sessions.values.filter { $0.shellPid > 0 }.map { ($0.shellPid, $0.paneID) }, uniquingKeysWith: { a, _ in a })
        var current = pid
        for _ in 0..<16 where current > 1 {
            if let pane = shells[current] { return pane }
            guard let parent = ProcessInspector.parent(of: current) else { break }
            current = parent
        }
        // Its parent ended before it did: the Mac still knows the terminal it was started in.
        return shells[getsid(pid)]
    }

    func currentDirectory(of paneID: UUID) -> String? { sessions[paneID]?.currentDirectory }

    func runningCommand(of paneID: UUID) -> String? { sessions[paneID]?.runningCommand }

    /// A pane inherited its tab's id (the tab's own pane was closed): its shell goes with it.
    func rekey(_ old: UUID, to new: UUID) {
        guard let s = sessions.removeValue(forKey: old) else { return }
        s.paneID = new
        sessions[new] = s
    }

    func terminate(_ paneID: UUID) {
        guard let s = sessions.removeValue(forKey: paneID) else { return }
        s.terminate()
        s.view.removeFromSuperview()
    }

    func terminateAll() {
        sessions.keys.forEach(terminate)
    }

    /// A new accent color: the terminals' cursors take it.
    func applyAccent() {
        sessions.values.forEach { $0.view.caretColor = Theme.accent }
    }

    // MARK: - Font

    /// nil resets to the profile's size.
    func setFontSize(_ size: CGFloat?) {
        fontSizeOverride = size.map { min(max($0, 8), 36) }
        if let v = fontSizeOverride {
            UserDefaults.standard.set(Double(v), forKey: "fontSize")
        } else {
            UserDefaults.standard.removeObject(forKey: "fontSize")
        }
        let font = NSFont(descriptor: profile.font.fontDescriptor, size: fontSize) ?? profile.font
        sessions.values.forEach { $0.view.font = font }
        model?.fileEditors.values.forEach { $0.setFont(font) }
        syncReaderZoom()
    }

    /// Light or dark mode changed: the terminals take the new mode's colors.
    func applyMode() {
        sessions.values.forEach {
            profile.apply(to: $0.view, fontSize: fontSizeOverride)
            $0.view.needsDisplay = true
        }
    }

    // MARK: - Exit

    /// A clean exit (`exit`, ^D) closes the pane (the tab, if it was the only one),
    /// like Terminal.app's default. A failing shell stays open so the error can be read.
    private func sessionExited(_ s: TerminalSession, code: Int32?) {
        if code == 0 || code == nil {
            model?.closePane(s.paneID)
        } else {
            s.view.show("\r\n\u{1b}[2m[Process exited with code \(code!)]\u{1b}[0m\r\n")
        }
    }
}
