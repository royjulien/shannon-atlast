import AppKit
import ShannonCore
import SwiftTerm
import SystemConfiguration

/// The shell of one pane, its terminal, and what's known of what runs there. It lives as long as the pane, whichever tab
/// or window shows it.
@MainActor
final class TerminalSession: NSObject {
    /// What others are told of it.
    enum News {
        /// What it says of itself (`now`, its title) is something else.
        case changed
        /// Another command runs in front (`commandLine`).
        case command
        /// Its shell ended by itself, with this code if any.
        case ended(Int32?)
        case terminal(ShannonTerminalView.News)
    }

    /// What a look at it found.
    struct Now: Equatable {
        /// Where its shell is.
        var folder: String?
        /// What runs in front, when it isn't the shell: "vim".
        var program: String?
        /// The AI in front.
        var agent: AgentSnapshot?
        /// The tmux session in front, to get back into it after a restart.
        var tmux: TmuxSessionRef?
        /// Claude runs but hasn't begun its chat: it asks something first (whether to trust the folder, how to resume a
        /// long chat), and only here. Once that has stood there a while: a Claude starting up isn't it.
        var claudeAsksFirst = false
    }

    /// Its pane's: for a tab's own pane, the tab's. It changes when it takes the place of that one (`Terminals.rekey`).
    var paneID: UUID
    let view = ShannonTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
    private(set) var now = Now()
    /// The title its program gave the terminal.
    private(set) var title: String?
    /// What Terminal would show of its processes: "caffeinate ◂ claude --dangerously-skip-permissions", or "-zsh".
    private(set) var commandLine: String?
    private(set) var isRunning = false

    /// Nil once it's being closed: ending it is then no news, and must not close anything else.
    var tell: ((News) -> Void)?
    /// Whether Chat may open the questions ChatGPT folds away while it works: you read this chat there, and
    /// nothing is on its way into the field.
    var mayOpenQuestions: () -> Bool = { false }
    /// Whether you said "Not now" to what it asks before it starts.
    var isPutOff: (String?) -> Bool = { _ in false }

    let claude = ClaudeWatcher()
    /// ChatGPT's Codex, Grok or Gemini, when one of them runs here instead of Claude.
    let otherAI = OtherAIWatcher()
    private let tmux = TmuxClient()
    var notes = ScreenNotes()
    private let shell = LoginShell()
    private var looks: Timer?
    private var gate = LookGate()
    /// Something was said of it: the first look always is, or a tab would keep its placeholder name when its folder is
    /// the one it was given and its shell sets no title.
    private var introduced = false

    init(paneID: UUID, look: TerminalLook, fontSize: CGFloat?) {
        self.paneID = paneID
        super.init()
        view.wantsLayer = true
        look.apply(to: view, fontSize: fontSize)
        view.processDelegate = self
        view.tell = { [weak self] in self?.tell?(.terminal($0)) }
        view.linkFolder = { [weak self] in self.flatMap { $0.agent?.cwd ?? $0.now.folder } }
        view.dropFolder = { [weak self] in self?.sureFolder }
        tmux.changed = { [weak self] in self?.look() }
    }

    // MARK: - What runs here

    var agent: AgentSnapshot? { now.agent }
    var currentDirectory: String? { now.folder }

    /// The AI's folder, or the shell's when nothing runs in it. Inside tmux the shell's is where tmux was started, and
    /// ssh or a Python prompt can be anywhere.
    private var sureFolder: String? {
        if let folder = now.agent?.cwd { return folder }
        return now.tmux != nil || runningCommand != nil ? nil : now.folder
    }

    var shellPid: pid_t { view.process?.shellPid ?? 0 }

    /// What runs in front this very moment, when it isn't the shell.
    var runningCommand: String? {
        guard isRunning, let front = Pty.inFront(view.process.childfd), front.pid != shellPid else { return nil }
        return front.title
    }

    /// What to save of the AI's session, to go on with it after a restart.
    var agentRef: AgentSessionRef? {
        guard let agent = now.agent, let id = agent.sessionID else { return nil }
        var ref = AgentSessionRef(sessionID: id, title: agent.title, arguments: agent.ai == nil ? claude.arguments : [], cwd: agent.cwd)
        if let ai = agent.ai { (ref.ai, ref.launch) = (ai, AIAccounts.shared.command(ai)) }
        return ref
    }

    /// The AI last seen in front. Gone from there it may still run, stopped with ⌃Z or in another window of tmux: then
    /// there's nothing to resume.
    private var lastAI: MacProcess?
    var agentStillRunning: Bool { lastAI.map { kill($0.pid, 0) == 0 } ?? false }
    var claudeProcess: pid_t? { lastAI?.pid }

    /// How ChatGPT, Grok or Gemini was last started here, as a command.
    private(set) var lastAICommand: String?
    /// Says something in ChatGPT's chat once it runs again here.
    func tellNextTime(_ notice: AIScreen.Notice) { otherAI.tellNextTime(notice) }

    // MARK: - Its name

    /// What the tab is called until you name it.
    var autoTitle: String {
        let folder = now.folder.map(LoginShell.folderName) ?? "Terminal"
        if let agent = now.agent { return agent.title ?? "\((agent.ai ?? .claude).name) in \(folder)" }
        let place = switch title.flatMap({ ShellTitle($0, thisMac: Self.thisMac) }) {
        case .elsewhere(let host, let there)?: "\(host): \(LoginShell.folderName(there))"
        case .words(let words)?: words
        case .thisMac?, nil: folder
        }
        return now.program.flatMap { place.contains($0) ? nil : "\($0) in \(place)" } ?? place
    }

    /// This Mac's names, as it knows them itself: `ProcessInfo.hostName` asks the network, and held the whole app
    /// until it answered.
    private static let thisMac: [String] = {
        var name = [CChar](repeating: 0, count: 256)
        gethostname(&name, name.count - 1)
        return [String(cString: name), SCDynamicStoreCopyLocalHostName(nil) as String?, SCDynamicStoreCopyComputerName(nil, nil) as String?].compactMap { $0 }
    }()

    // MARK: - From start to end

    /// Starts its shell, in `folder` if that's still there.
    func start(in folder: String?) {
        if isRunning { return }
        let folder = folder.flatMap { LoginShell.isFolder($0) ? $0 : nil } ?? LoginShell.home
        now.folder = folder
        view.startProcess(executable: shell.path, environment: shell.environment, execName: shell.loginName, currentDirectory: folder)
        isRunning = true
        looks = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        // The first one in a moment: this can run while SwiftUI is updating its views.
        DispatchQueue.main.async { [weak self] in self?.look() }
    }

    /// Ends its shell and what runs in it.
    func terminate() {
        tell = nil
        looks?.invalidate()
        guard isRunning else { return }
        isRunning = false
        // As closing a terminal's window does. A shell at its prompt ignores the SIGTERM that SwiftTerm sends: it
        // stayed, and the AI in it with it, for as long as Shannon was open.
        let shell = shellPid
        if shell > 1 {
            kill(shell, SIGHUP)
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { waitpid(shell, nil, WNOHANG) }
        }
        view.terminate()
    }

    // MARK: - Looking, once a second

    /// Asks what runs here, in the background (`ProcessLook`); `LookGate` keeps the answers in order.
    private func look() {
        if isRunning, gate.ask() { ask() }
    }

    private func ask() {
        let question = ProcessLook.Question(shell: MacProcess(shellPid), shellPath: shell.path, tmuxPane: tmux.pane.map { MacProcess($0.pid) }, notAI: otherAI.resting)
        ProcessLook.take(question) { [weak self] answer in
            guard let self else { return }
            let again = gate.back()
            // The shell it was about may be gone by now.
            if isRunning, answer.question.shell.pid == shellPid { take(answer) }
            guard again else { return }
            if isRunning { ask() } else { gate = LookGate() }
        }
    }

    private func take(_ look: ProcessLook) {
        // The tmux pane changed while it looked at the one before: the next look is on its way.
        if let pane = tmux.pane, look.question.tmuxPane?.pid != pane.pid { return }
        var new = Now(folder: look.folder ?? now.folder, program: look.command)
        let inside = tmux(in: look)
        new.tmux = inside?.session
        findAI(in: look, title: inside?.title ?? (look.inTmux ? nil : title), &new)
        if look.commandLine != commandLine {
            commandLine = look.commandLine
            tell?(.command)
        }
        guard !introduced || new != now else { return }
        introduced = true
        now = new
        tell?(.changed)
    }

    /// With tmux in front, what counts is in the pane it shows: that one's program and title.
    private func tmux(in look: ProcessLook) -> (session: TmuxSessionRef, title: String)? {
        guard look.inTmux, let client = look.group, let terminal = Pty.name(view.process.childfd) else { tmux.forget(); return nil }
        tmux.follow(client, in: terminal)
        return tmux.pane.map { (TmuxSessionRef(session: $0.session, socketArgs: tmux.server), $0.title) }
    }

    private func findAI(in look: ProcessLook, title: String?, _ new: inout Now) {
        // Not known yet which pane tmux shows.
        let group = look.inTmux && new.tmux == nil ? nil : look.agentGroup
        new.agent = claude.update(look, group: group, title: title.flatMap { ClaudeTitle($0) })
        if new.agent != nil { lastAI = claude.process }
        else {
            new.agent = otherAI.update(look, group: group, cwd: new.folder) { screenRows() }
            if new.agent != nil { (lastAI, lastAICommand) = (MacProcess(otherAI.pid), AISessionMatch.command(otherAI.arguments)) }
        }
        noteField(&new.agent)
        guard new.agent == nil else { return }
        guard group != nil, look.agentCommand == "claude" else { notes.covered = CoveredField(); return }
        let rows = screenRows(), screen = read(rows, by: .claude)
        notes.covered.note(screen.state, rows[screen.rows])
        if screen.state == .question, let asking = claude.asking(cwd: new.folder) { new.agent = asking } // Chat shows what it asks
        // A sign-in can go on moving: after a while it counts all the same.
        else { new.claudeAsksFirst = screen.state == .other && (notes.covered.waits() || notes.covered.shows(for: 30)) }
    }
}

// MARK: - What its terminal says

extension TerminalSession: LocalProcessTerminalViewDelegate {
    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) { MainActor.assumeIsolated { titled(title) } }

    private func titled(_ new: String) {
        let was = title.flatMap { ClaudeTitle($0) }, claude = ClaudeTitle(new)
        title = new
        // Claude's sign turns several times a second, and that's all that changed.
        if claude != nil, claude == was { return }
        // It began to work, or is done: what else is new is worth a look at once.
        if let claude, claude.status != was?.status { look() }
        tell?(.changed)
    }

    /// OSC 7: a shell says where it is each time it's back at its prompt, as a file:// address.
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        MainActor.assumeIsolated {
            let folder = directory.map { URL(string: $0)?.path ?? $0 } ?? ""
            if folder.isEmpty || folder == now.folder { return }
            now.folder = folder
            tell?(.changed)
        }
    }

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        MainActor.assumeIsolated {
            looks?.invalidate()
            isRunning = false
            tell?(.ended(exitCode))
        }
    }
}
