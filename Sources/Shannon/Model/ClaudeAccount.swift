import AppKit
import AtlastKit
import ShannonCore

/// Your Claude account, as part of Shannon: it knows when the sign-in ends (Claude's lasts about four
/// weeks), offers to renew it before that, signs in with Claude Code's own login in Shannon's browser,
/// and then goes on with the chats that were left unanswered. Nobody types /login.
///
/// The login itself is Claude Code's (`claude auth login`): it keeps the credentials, Shannon never sees them.
@MainActor @Observable
final class ClaudeAccount {
    static let shared = ClaudeAccount()

    enum State: Equatable { case unknown, notInstalled, known(ClaudeAccountStatus) }
    /// What the card over the window says.
    enum Card: Equatable {
        case install, signIn, finish, renew(Date)
        /// Signed in, but these many chats stopped on a sign-in that had ended.
        case resume(Int)
    }

    private(set) var state: State = .unknown
    private(set) var signingIn = false
    private(set) var problem: String?
    private var snoozedUntil = UserDefaults.standard.object(forKey: "claudeRenewSnoozed") as? Date ?? .distantPast

    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var page: URL?
    @ObservationIgnored private var tabsBefore: Set<UUID> = []
    @ObservationIgnored private var stagesBefore: [UUID: WindowStage] = [:]
    @ObservationIgnored private var checkedAt = Date.distantPast
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var status: ClaudeAccountStatus? { if case .known(let status) = state { status } else { nil } }

    /// Opens a page in Shannon's browser; set as BROWSER for everything started here.
    nonisolated static let browserCommand = Bundle.main.bundleURL.appending(path: "Contents/Resources/open-in-atlast").path

    private static var claude: String? {
        #if DEBUG
        if let fake = ProcessInfo.processInfo.environment["SHANNON_CLAUDE"] { return FirstRunCopy.standIns && !FileManager.default.isExecutableFile(atPath: fake) ? nil : fake }
        #endif
        return QuickClaude.path
    }

    var card: Card? {
        if signingIn { return .finish }
        switch state {
        case .unknown: return nil
        case .notInstalled: return .install
        case .known(let status):
            if !status.signedIn { return .signIn }
            let stuck = stuckPanes.count
            if stuck > 0 { return .resume(stuck) }
            if status.endsSoon(), let expires = status.expires, Date() > snoozedUntil { return .renew(expires) }
            return nil
        }
    }

    /// Chats whose last message wasn't answered because the sign-in had ended, since their Claude started.
    private var stuckPanes: [UUID] {
        (model?.agents ?? [:]).filter { _, agent in
            guard agent.status != .busy, let usage = agent.usage, usage.signedOut, let at = usage.lastReplyAt else { return false }
            return agent.startedAt.map { at > $0 } ?? true
        }.map(\.key)
    }

    // MARK: Knowing

    func start(_ model: AppModel) {
        self.model = model
        refresh()
        let center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(ifOlderThan: 300) }
            },
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            },
        ]
        Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { _ in MainActor.assumeIsolated { ClaudeAccount.shared.refresh() } }
    }

    /// Asks Claude Code. A chat that hits "login expired" asks too (`chatSignedOut`).
    func refresh(ifOlderThan seconds: TimeInterval = 0) {
        guard Date().timeIntervalSince(checkedAt) >= seconds else { return }
        checkedAt = Date()
        guard let claude = Self.claude else { state = .notInstalled; return }
        Task {
            let answer = await Task.detached { Self.ask(claude) }.value
            // No answer (an old version, a slow disk) says nothing about the account.
            if answer?.signedIn == false { PlanWatch.shared.forget(.claude) }
            if let answer { state = .known(answer) } else if state == .notInstalled { state = .unknown }
            model?.startFirstChat()
        }
    }

    func chatSignedOut() { refresh(ifOlderThan: 2) }

    nonisolated private static func ask(_ claude: String) -> ClaudeAccountStatus? {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = ["auth", "status"]
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if process.isRunning { process.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ClaudeAccountStatus(json: data) // signed out exits 1, with the same answer
    }

    // MARK: Signing in

    func signIn() {
        guard !signingIn, let claude = Self.claude else { return }
        problem = nil
        page = nil
        tabsBefore = AtlastHost.openTabs
        stagesBefore = model?.stages ?? [:]
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = ["auth", "login", "--claudeai"]
        process.environment = ProcessInfo.processInfo.environment.merging(["BROWSER": Self.browserCommand]) { _, ours in ours }
        process.standardOutput = out
        process.standardError = out
        process.standardInput = FileHandle.nullDevice
        // It prints the page's address too, for "Open the Page Again".
        out.fileHandleForReading.readabilityHandler = { handle in
            let text = String(decoding: handle.availableData, as: UTF8.self)
            if text.isEmpty { handle.readabilityHandler = nil; return }
            guard let url = AISetup.signInPage(in: text) else { return }
            Task { @MainActor in if ClaudeAccount.shared.page == nil { ClaudeAccount.shared.page = url } }
        }
        process.terminationHandler = { ended in
            let worked = ended.terminationReason == .exit && ended.terminationStatus == 0
            Task { @MainActor in ClaudeAccount.shared.signInEnded(worked, process: ended) }
        }
        do { try process.run() } catch { problem = "Claude Code didn’t start. Try again."; return }
        self.process = process
        signingIn = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(600))
            if let self, self.process === process { self.cancel() }
        }
    }

    func openPageAgain() { if let page { WebBrowser.openHere(page) } }

    func cancel() {
        let running = process
        process = nil
        signingIn = false
        running?.terminate()
        backWhereYouWere()
    }

    /// Without the page it opened.
    private func backWhereYouWere() {
        AtlastHost.closeSignInTabs(notIn: tabsBefore)
        for (window, stage) in stagesBefore where model?.window(window) != nil { model?.stages[window] = stage }
    }

    private func signInEnded(_ worked: Bool, process ended: Process) {
        guard process === ended else { return } // cancelled
        process = nil
        signingIn = false
        guard worked else { problem = "That didn’t go through. Try again."; refresh(); return }
        PlanWatch.shared.forget(.claude) // it may be another account
        backWhereYouWere()
        checkedAt = Date()
        guard let claude = Self.claude else { return }
        Task {
            if let answer = await Task.detached(operation: { Self.ask(claude) }).value { state = .known(answer) }
            if status?.signedIn == true { resumeChats(); model?.startFirstChat() }
        }
    }

    /// Open sessions take the new sign-in by themselves; those left unanswered are asked to go on.
    func resumeChats() {
        for pane in stuckPanes { model?.send("continue", toPane: pane, pressReturn: true, focus: false) }
    }

    func renewLater() {
        snoozedUntil = Date().addingTimeInterval(86_400)
        UserDefaults.standard.set(snoozedUntil, forKey: "claudeRenewSnoozed")
    }

    /// Claude Code's own installer, out of sight, as Settings › AI shows it (AISetup).
    func install(in windowID: UUID) { AISetup.shared.install(.claude) }
}
