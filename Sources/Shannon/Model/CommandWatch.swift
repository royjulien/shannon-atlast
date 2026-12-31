import Foundation
import Observation
import ShannonCore

/// The commands your Claudes left running, as macOS sees them: those a helper started too, which the chat's own
/// conversation doesn't list. It notices the ones that look stuck (`QuietCommands`), and stops one when you say so.
@MainActor @Observable
final class CommandWatch {
    static let shared = CommandWatch()

    /// A command that looks stuck.
    struct Stuck: Equatable, Identifiable {
        let id: QuietCommands.Key
        let name: String
        let shell: ClaudeShell
        var quiet: TimeInterval

        static let question = "This looks stuck. Stop it?"
        var why: String { "“\(name)” has been quiet for \(QuietCommands.words(quiet))." }
    }

    /// By the chat's pane. Only while its Claude is free: at work, it can still see to them itself.
    private(set) var stuck: [UUID: Stuck] = [:]
    /// By pane too: those its conversation doesn't list.
    private(set) var unlisted: [UUID: [ClaudeShell]] = [:]

    private struct Found: Sendable { let key: QuietCommands.Key, output: String?, line: String?, signs: QuietCommands.Signs }
    @ObservationIgnored private var rules = QuietCommands()
    @ObservationIgnored private var found: [UUID: [Found]] = [:]
    /// What a command nobody listed turned out to be, by its number, and how often it was looked for: most are steps of
    /// what an AI does now, and no conversation has them as left running.
    @ObservationIgnored private var known: [String: ClaudeShell] = [:]
    @ObservationIgnored private var tries: [String: Int] = [:]
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var looking = false
    #if DEBUG
    /// A test doesn't wait half an hour: its clock runs this much ahead.
    @ObservationIgnored var ahead: TimeInterval = 0
    var debugFound: String {
        found.flatMap { pane, commands in commands.map { "\(pane.uuidString.prefix(4)) \($0.key.pid) quiet \(Int(quiet($0.key))) talks \($0.signs.talks) sleeps \($0.signs.sleeps) printed \($0.signs.printed) work \($0.signs.work.values.sorted())" } }.joined(separator: "; ")
    }
    #endif

    /// No command started in the chat itself runs longer than this without going to the background.
    private static let longestInFront: TimeInterval = 11 * 60
    /// Stops while the Mac sleeps, as the commands do.
    private var now: TimeInterval {
        #if DEBUG
        ProcessInfo.processInfo.systemUptime + ahead
        #else
        ProcessInfo.processInfo.systemUptime
        #endif
    }

    func start(_ model: AppModel) {
        self.model = model
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated { CommandWatch.shared.look() }
        }
    }

    func look() {
        guard let model, !looking else { return }
        let claudes = model.agents.compactMap { pane, agent in
            agent.ai == nil ? model.sessions.existing(pane).flatMap { $0.claudeProcess.map { (pane, $0) } } : nil
        }
        guard !claudes.isEmpty || !found.isEmpty else { return }
        looking = true
        Task {
            // Off the main thread: with many chats it's hundreds of questions to macOS.
            found = await Task.detached(priority: .utility) {
                Dictionary(claudes.map { pane, claude in (pane, ProcessInspector.claudeShells(claude).compactMap(Self.read)) }) { a, _ in a }.filter { !$0.value.isEmpty }
            }.value
            looking = false
            rules.look(Dictionary(found.values.joined().map { ($0.key, $0.signs) }) { a, _ in a }, at: now)
            await name()
            tell()
        }
    }

    private nonisolated static func read(_ pid: pid_t) -> Found? {
        guard let started = ProcessInspector.startTime(of: pid) else { return nil }
        let output = ProcessInspector.standardOutput(of: pid)
        let printed = output.flatMap { try? FileManager.default.attributesOfItem(atPath: $0)[.size] as? UInt64 } ?? 0
        let family = ProcessInspector.family(of: pid)
        return Found(key: .init(pid: pid, started: started), output: output, line: ProcessInspector.arguments(of: pid).flatMap(CommandLineWords.command),
                     signs: .init(work: Dictionary(family.map { ($0, ProcessInspector.work(of: $0)) }) { a, _ in a }, printed: printed,
                                  talks: family.contains(where: ProcessInspector.talks), sleeps: family.contains { ProcessInspector.name(of: $0) == "sleep" }))
    }

    private nonisolated static func number(_ output: String?) -> String? {
        output.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }.flatMap { $0.isEmpty || $0 == "null" ? nil : $0 }
    }

    /// The names of those the chats don't list, out of their helpers' conversations.
    private func name() async {
        guard let model else { return }
        for (pane, commands) in found {
            guard let agent = model.agents[pane], let path = agent.transcriptPath else { continue }
            let listed = Set((agent.usage?.shells ?? []).compactMap(\.taskID))
            for command in commands {
                guard let number = Self.number(command.output), !listed.contains(number), known[number] == nil, tries[number, default: 0] < 3,
                      Date().timeIntervalSince1970 - command.key.started > 60 else { continue }
                tries[number, default: 0] += 1
                known[number] = await Task.detached(priority: .utility) { Self.helpers(of: path).lazy.compactMap { CommandLineWords.shell(number, in: $0) }.first }.value
            }
        }
        let there = Set(found.values.joined().compactMap { Self.number($0.output) })
        known = known.filter { there.contains($0.key) }
        tries = tries.filter { there.contains($0.key) }
    }

    /// The conversations of a chat's helpers, the latest first.
    private nonisolated static func helpers(of transcript: String) -> [Data] {
        let folder = URL(fileURLWithPath: transcript).deletingPathExtension().appendingPathComponent("subagents")
        let files = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "jsonl" }
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return files.map { ($0, date($0)) }.sorted { $0.1 > $1.1 }.prefix(40).compactMap { try? Data(contentsOf: $0.0, options: .mappedIfSafe) }
    }

    /// The command, as the chat knows it, or as its helper does; nil while it's only a step of what the AI does now.
    private func shell(_ command: Found, of agent: AgentSnapshot) -> ClaudeShell? {
        let number = Self.number(command.output)
        if let number, let listed = agent.usage?.shells.first(where: { $0.taskID == number }) { return listed }
        if let number, let found = known[number] { return found }
        guard Date().timeIntervalSince1970 - command.key.started > Self.longestInFront else { return nil }
        let line = command.line ?? "A command"
        var shell = ClaudeShell(id: "\(command.key.pid)", description: line, command: line, startedAt: Date(timeIntervalSince1970: command.key.started))
        shell.outputFile = command.output
        shell.taskID = number
        return shell
    }

    private func tell() {
        guard let model else { return }
        var stuck: [UUID: Stuck] = [:], unlisted: [UUID: [ClaudeShell]] = [:]
        for (pane, commands) in found {
            guard let agent = model.agents[pane] else { continue }
            let watched = Set((agent.usage?.tasks ?? []).compactMap(\.taskID)), listed = Set((agent.usage?.shells ?? []).map(\.id))
            for command in commands {
                guard let shell = shell(command, of: agent) else { continue }
                if !listed.contains(shell.id) { unlisted[pane, default: []].append(shell) }
                // A monitor is quiet until something happens: that's what it's for.
                guard agent.status == .idle, stuck[pane] == nil, looksStuck(command.key), !watched.contains(shell.taskID ?? "") else { continue }
                stuck[pane] = Stuck(id: command.key, name: shell.description.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces), shell: shell, quiet: quiet(command.key))
            }
        }
        if unlisted != self.unlisted { self.unlisted = unlisted }
        guard stuck != self.stuck else { return }
        let new = stuck.filter { self.stuck[$0.key]?.id != $0.value.id }
        self.stuck = stuck
        for (pane, command) in new {
            DebugLog.write("command \(command.id.pid) of \(pane.uuidString.prefix(4)) looks stuck")
            model.tellStuck(pane, command)
        }
    }

    private func quiet(_ key: QuietCommands.Key) -> TimeInterval { rules.quiet(key, at: now) }
    private func looksStuck(_ key: QuietCommands.Key) -> Bool { rules.looksStuck(key, at: now) }

    /// All a Claude left running is servers, or looks stuck: nothing the Mac should stay awake for (KeepAwake).
    func isSettled(_ claude: pid_t) -> Bool {
        let shells = ProcessInspector.claudeShells(claude)
        return !shells.isEmpty && shells.allSatisfy { pid in
            ProcessInspector.listens(pid) || ProcessInspector.startTime(of: pid).map { looksStuck(.init(pid: pid, started: $0)) } == true
        }
    }

    // MARK: What you say

    func keepWaiting(for command: Stuck) {
        rules.keepWaiting(command.id)
        tell()
        KeepAwake.shared.look()
    }

    func stop(_ command: Stuck) { Task { await stop(command.id) } }

    /// One in a chat's list, by the file it prints to.
    func stop(_ shell: ClaudeShell) {
        guard let model else { return }
        let claudes = model.agents.keys.compactMap { model.sessions.existing($0)?.claudeProcess }
        Task {
            let key = await Task.detached { () -> QuietCommands.Key? in
                for claude in claudes {
                    for pid in ProcessInspector.claudeShells(claude) {
                        guard let started = ProcessInspector.startTime(of: pid) else { continue }
                        let output = ProcessInspector.standardOutput(of: pid)
                        if shell.id == "\(pid)" || (shell.taskID != nil && Self.number(output) == shell.taskID) { return .init(pid: pid, started: started) }
                    }
                }
                return nil
            }.value
            if let key { await stop(key) } else { DebugLog.write("stop: no process for \(shell.taskID ?? shell.id)") }
        }
    }

    /// All of it at once. With one part gone, the shell would go on with the next step of the command, on nothing.
    private func stop(_ key: QuietCommands.Key) async {
        // The very same process, still one of Claude's shells: macOS uses its numbers again.
        guard ProcessInspector.startTime(of: key.pid) == key.started, ProcessInspector.isClaudeShell(key.pid), getpgid(key.pid) == key.pid else { return }
        let family = ProcessInspector.family(of: key.pid).compactMap { pid in ProcessInspector.startTime(of: pid).map { (pid, $0) } }
        // Its own group, and those a part of it started.
        let groups = Set(family.map { getpgid($0.0) }).filter { group in family.contains { $0.0 == group } }
        DebugLog.write("stopping command \(key.pid), groups \(groups.sorted())")
        // The shell's own first: nothing of it is left to start the next step.
        for group in [key.pid] + groups.filter({ $0 != key.pid }) { killpg(group, SIGTERM) }
        try? await Task.sleep(for: .seconds(3))
        for (pid, started) in family where ProcessInspector.startTime(of: pid) == started { kill(pid, SIGKILL) }
        look()
    }
}
