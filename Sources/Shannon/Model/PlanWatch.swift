import AppKit
import ShannonCore

/// How much of your Claude and ChatGPT plans is used, for the line under the message field and the details behind
/// the ring. Claude Code is asked with its own `/usage`: a local command, so it sends no message and costs nothing,
/// started without your MCP servers and settings so it's quick, and leaving no chat behind. ChatGPT's app writes it
/// in its chats' files, which `OtherAIWatcher` reads anyway.
@MainActor @Observable
final class PlanWatch {
    static let shared = PlanWatch()
    /// Settings › Chat › Show how much of your plan is used.
    nonisolated static let shownKey = "showsPlanUsage"

    private(set) var usage: [AIProvider: PlanUsage] = [:]
    /// Which plan each AI runs on, asked when you look at it (Settings › AI, or its window).
    private(set) var plans: [AIProvider: AIPlan] = [:]
    @ObservationIgnored private var plansAskedAt: [AIProvider: Date] = [:]
    @ObservationIgnored private var askedAt = Date.distantPast
    @ObservationIgnored private var asking = false
    /// Counts sign-ins: an answer to a question from before one is about another account.
    @ObservationIgnored private var accounts: [AIProvider: Int] = [:]

    /// The newest wins: an old chat's file read again says what was true then.
    func note(_ ai: AIProvider, _ new: PlanUsage) {
        if let old = usage[ai], old.at >= new.at { return }
        usage[ai] = new
    }

    /// Signed out, or signed in as someone else: what's known isn't theirs.
    func forget(_ ai: AIProvider) {
        usage[ai] = nil
        plans[ai] = nil
        plansAskedAt[ai] = nil
        accounts[ai, default: 0] += 1
        if ai == .claude { askedAt = .distantPast }
    }

    /// Called every so often while it's on screen: often enough to be true while Claude works, seldom otherwise.
    func look(working: Bool) {
        if usage[.claude]?.isPast(now: Date()) == true { return refresh(ifOlderThan: 60) }
        if working { refresh(ifOlderThan: 300) } else if isInUse { refresh(ifOlderThan: 900) }
    }

    /// Other apps and other computers use the same plan, so it's worth a look, but not while you're in another app.
    private var isInUse: Bool {
        #if DEBUG
        if BackgroundCopy.on { return true } // never in front
        #endif
        return NSApp.isActive
    }

    func refresh(ifOlderThan seconds: TimeInterval) {
        guard !asking, Date().timeIntervalSince(askedAt) >= seconds, let claude = QuickClaude.path,
              ClaudeAccount.shared.status?.signedIn != false else { return }
        asking = true
        askedAt = Date()
        let account = accounts[.claude]
        DispatchQueue.global(qos: .utility).async {
            let answer = Self.ask(claude)
            DispatchQueue.main.async {
                self.asking = false
                // No answer says nothing about the plan: what was known stays, with its age.
                if let answer, account == self.accounts[.claude] { self.note(.claude, answer) }
            }
        }
    }

    /// What's known stays until there's an answer: without internet, that's the last one.
    func refreshPlan(_ ai: AIProvider, ifOlderThan seconds: TimeInterval = 60) {
        guard AIAccounts.shared.status(ai) == .subscription, Date().timeIntervalSince(plansAskedAt[ai] ?? .distantPast) >= seconds else { return }
        let account = accounts[ai], claude = ClaudeAccount.shared.status, program = AIAccounts.shared.paths[ai]
        plansAskedAt[ai] = Date()
        Task {
            let answer = await Task.detached(priority: .utility) { () -> (plan: AIPlan?, usage: PlanUsage?) in
                if ai == .claude { return (claude.flatMap { AIPlan(claude: $0, state: try? Data(contentsOf: ClaudeHome.state)) }, nil) }
                return program.map { AIAccounts.plan(ai, program: $0) } ?? (nil, nil)
            }.value
            guard account == accounts[ai] else { return }
            if let plan = answer.plan { plans[ai] = plan }
            if let usage = answer.usage { note(ai, usage) }
        }
    }

    nonisolated private static func ask(_ claude: String) -> PlanUsage? {
        Shell.run(claude, ["-p", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "",
                           "--output-format", "stream-json", "--verbose", "/usage"],
                  timeout: 45, in: FileManager.default.temporaryDirectory.path)
            .flatMap { PlanUsage(claudeStream: $0, at: Date()) }
    }
}
