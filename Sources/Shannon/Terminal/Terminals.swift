import AppKit
import ShannonCore

/// The terminals that are open, by their panes' ids. One starts when its pane is first shown, so a window with many
/// saved chats only starts the shells you go to, and ends when its pane closes. The views only borrow it.
@MainActor
final class Terminals {
    weak var model: AppModel?
    let look = TerminalLook.chosen
    private var open: [UUID: TerminalSession] = [:]
    /// Which pane a process was found in, and that pane's shell then.
    private var panesByProcess: [pid_t: (pane: UUID, shell: pid_t, started: Double?)] = [:]

    func existing(_ pane: UUID) -> TerminalSession? { open[pane] }
    func currentDirectory(of pane: UUID) -> String? { open[pane]?.now.folder }
    func runningCommand(of pane: UUID) -> String? { open[pane]?.runningCommand }

    /// The terminal of a pane, started in `cwd` if it isn't yet.
    func session(for pane: UUID, cwd: String?) -> TerminalSession {
        if let there = open[pane] { return there }
        let new = TerminalSession(paneID: pane, look: look, fontSize: zoomed)
        new.tell = { [weak self, unowned new] in self?.heard($0, from: new) }
        new.mayOpenQuestions = { [weak self, unowned new] in self?.model?.mayOpenQuestions(new.paneID) ?? false }
        new.isPutOff = { [weak self, unowned new] asked in asked != nil && self?.model?.putOff[new.paneID] == asked }
        open[pane] = new
        new.start(in: cwd)
        return new
    }

    private func heard(_ news: TerminalSession.News, from session: TerminalSession) {
        guard let model else { return }
        let pane = session.paneID
        switch news {
        case .changed:
            model.sessionUpdated(paneID: pane, autoTitle: session.autoTitle, cwd: session.now.folder)
            model.agentUpdated(paneID: pane, agent: session.now.agent, ref: session.agentRef,
                               agentStillRunning: session.agentStillRunning, tmux: session.now.tmux)
            model.claudeAsksFirst(pane: pane, session.now.claudeAsksFirst)
        case .command: model.running[pane] = session.commandLine
        // `exit` closes its pane, as in Terminal. After an error it stays, to read what it said.
        case .ended(let code):
            if let code, code != 0 { session.view.show("\r\n\u{1B}[2m[Process exited with code \(code)]\u{1B}[0m\r\n") }
            else { model.closePane(pane) }
        case .terminal(let news):
            switch news {
            case .bell: model.rang(pane: pane)
            case .printed: model.markActivity(pane: pane)
            case .focused: model.focusPane(pane)
            case .returned: model.prompted[pane] = Date()
            case .fileLink(let link, let how): model.openFile(link, from: pane, as: how)
            }
        }
    }

    /// A pane takes the place of its tab's own, which closed: its terminal goes with it.
    func rekey(_ pane: UUID, to other: UUID) {
        guard let moved = open.removeValue(forKey: pane) else { return }
        moved.paneID = other
        open[other] = moved
    }

    func terminate(_ pane: UUID) {
        guard let ended = open.removeValue(forKey: pane) else { return }
        ended.terminate()
        ended.view.removeFromSuperview()
    }

    func terminateAll() { Array(open.keys).forEach(terminate) }

    // MARK: - Which pane a process is in

    /// The pane a process runs in: the one whose shell is among its parents.
    func pane(ofProcess pid: pid_t) -> UUID? {
        guard pid > 1 else { return nil }
        // Its parents don't change while it runs, and the browser asks on every redraw.
        // One that ended keeps its pane, until another gets its number.
        let started = MacProcess(pid).started
        if let known = panesByProcess[pid], open[known.pane]?.shellPid == known.shell, started == nil || started == known.started { return known.pane }
        // One outside Shannon (Claude desktop) stays outside: looked up again once a minute, not on every redraw.
        if let missed = outsideProcesses[pid], missed.started == started, Date.now.timeIntervalSince(missed.at) < 60 { return nil }
        guard let pane = findPane(ofProcess: pid), let shell = open[pane]?.shellPid else {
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
        for session in open.values where session.shellPid > 0 {
            var stack = MacProcess(session.shellPid).children.map(\.pid)
            var looked = 0
            while let p = stack.popLast(), looked < 500 {
                looked += 1
                stack += MacProcess(p).children.map(\.pid)
                guard p < pid, pid - p <= gap, p > (best?.pid ?? 0),
                      let start = MacProcess(p).started, now - start < 600 else { continue }
                best = (p, session.paneID)
            }
        }
        return best?.pane
    }

    private func findPane(ofProcess pid: pid_t) -> UUID? {
        let shells = Dictionary(open.values.filter { $0.shellPid > 0 }.map { ($0.shellPid, $0.paneID) }, uniquingKeysWith: { a, _ in a })
        var current = pid
        for _ in 0..<16 where current > 1 {
            if let pane = shells[current] { return pane }
            guard let parent = MacProcess(current).parent?.pid else { break }
            current = parent
        }
        // Its parent ended before it did: the Mac still knows the terminal it was started in.
        return shells[getsid(pid)]
    }

    // MARK: - How they look

    private static let zoomKey = "fontSize"
    /// The size you zoomed to with ⌘+ and ⌘−, for all of them; nil: the look's own.
    private var zoomed: CGFloat? = {
        let saved = UserDefaults.standard.double(forKey: zoomKey)
        return saved > 0 ? saved : nil
    }()

    var fontSize: CGFloat { zoomed ?? look.font.pointSize }

    /// Nil: back to the look's own.
    func setFontSize(_ size: CGFloat?) {
        zoomed = size.map { max(8, min(36, $0)) }
        if let zoomed { UserDefaults.standard.set(Double(zoomed), forKey: Self.zoomKey) } else { UserDefaults.standard.removeObject(forKey: Self.zoomKey) }
        let font = look.font(size: fontSize)
        for one in open.values { one.view.font = font }
        model?.fileEditors.values.forEach { $0.setFont(font) }
        syncReaderZoom()
    }

    /// Chat zooms with the terminal.
    func syncReaderZoom() { ReaderZoom.shared.scale = fontSize / look.font.pointSize }

    /// Light or dark mode changed: the terminals take the new mode's colors.
    func applyMode() {
        for one in open.values {
            look.apply(to: one.view, fontSize: zoomed)
            one.view.needsDisplay = true
        }
    }

    /// A new accent color: the terminals' cursors take it.
    func applyAccent() {
        for one in open.values { one.view.caretColor = Theme.accent }
    }
}
