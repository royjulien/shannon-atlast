import Foundation
import ShannonCore

/// What runs in a tab, as macOS and Claude's session files say. Every tab asks once a second, and on a busy Mac
/// each answer can take long: asked on the main thread, twenty tabs froze Shannon for seconds. So it's looked at
/// here, in the background, and `TerminalSession` takes the answer (`LookGate` keeps their order).
struct ProcessLook: Sendable {
    struct Question: Sendable {
        let shell: pid_t
        let shellPath: String
        /// The tmux pane its client showed when last heard of.
        let tmuxPane: pid_t?
        /// A program looked at lately that is no AI: not looked at again yet.
        let notAI: pid_t?
    }

    /// Another AI's process in the group.
    enum OtherAI: Sendable {
        case notLooked, none
        case found(pid_t, AIProvider)
    }

    let question: Question
    let cwd: String?
    /// The foreground process group, when it isn't the shell's own.
    let group: pid_t?
    /// What to call it.
    let command: String?
    /// "newest-child ◂ leader args…", or "-zsh".
    let commandLine: String
    let inTmux: Bool
    /// The group an AI would be in: under tmux, its pane's.
    let agentGroup: pid_t?
    let agentCommand: String?
    let claudePID: pid_t
    let record: ClaudeSessionRecord?
    let otherAI: OtherAI

    init(_ question: Question) {
        self.question = question
        cwd = ProcessInspector.cwd(of: question.shell)
        // From the shell, not from its pty: the tab may have closed since, and that number be another file's.
        group = ProcessInspector.terminalForegroundGroup(of: question.shell).flatMap { $0 == question.shell ? nil : $0 }
        command = group.flatMap(ProcessInspector.commandName)
        commandLine = Self.describe(leader: group, shell: question.shellPath)
        inTmux = group.flatMap(ProcessInspector.name) == "tmux"
        agentGroup = inTmux ? question.tmuxPane.map { ProcessInspector.terminalForegroundGroup(of: $0) ?? $0 } : group
        guard let agentGroup else {
            (agentCommand, claudePID, record, otherAI) = (nil, 0, nil, .notLooked)
            return
        }
        agentCommand = agentGroup == group ? command : ProcessInspector.commandName(of: agentGroup)
        claudePID = ClaudeWatcher.claudeProcess(inGroup: agentGroup)
        record = ClaudeWatcher.sessionRecord(pid: claudePID)
        otherAI = record != nil || agentGroup == question.notAI ? .notLooked
            : OtherAIWatcher.process(inGroup: agentGroup).map { .found($0, $1) } ?? .none
    }

    private static let queue = DispatchQueue(label: "Shannon looks", qos: .userInitiated)

    static func take(_ question: Question, then: @escaping @MainActor (ProcessLook) -> Void) {
        queue.async {
            let look = ProcessLook(question)
            DispatchQueue.main.async { then(look) }
        }
    }

    private static func describe(leader: pid_t?, shell: String) -> String {
        guard let leader, let args = ProcessInspector.arguments(of: leader) else {
            return "-" + (shell as NSString).lastPathComponent
        }
        var line = args.joined(separator: " ")
        if line.count > 90 { line = String(line.prefix(89)) + "…" }
        if let child = ProcessInspector.newestChild(ofLeader: leader), let name = ProcessInspector.commandName(of: child) {
            return "\(name) ◂ \(line)"
        }
        return line
    }
}
