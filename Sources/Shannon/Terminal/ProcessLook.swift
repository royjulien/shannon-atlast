import Foundation
import ShannonCore

/// What runs in a tab, as macOS and Claude's session files say. Every tab asks once a second, and on a busy Mac
/// each answer can take long: asked on the main thread, twenty tabs froze Shannon for seconds. So it's looked at
/// here, in the background, and `TerminalSession` takes the answer (`LookGate` keeps their order).
struct ProcessLook: Sendable {
    struct Question: Sendable {
        let shell: MacProcess
        let shellPath: String
        /// The tmux pane its client showed when last heard of.
        let tmuxPane: MacProcess?
        /// A program looked at lately that is no AI: not looked at again yet.
        let notAI: pid_t?
    }

    /// Another AI's process in the group.
    enum OtherAI: Sendable {
        case notLooked, none
        case found(pid_t, AIProvider)
    }

    let question: Question
    /// The folder the shell is in.
    let folder: String?
    /// The foreground process group, when it isn't the shell's own.
    let group: MacProcess?
    /// What to call it.
    let command: String?
    /// "newest-child ◂ leader args…", or "-zsh".
    let commandLine: String
    let inTmux: Bool
    /// The group an AI would be in: under tmux, its pane's.
    let agentGroup: MacProcess?
    let agentCommand: String?
    /// The Claude in it, or its leader when there's none.
    let claude: MacProcess?
    let record: ClaudeSessionRecord?
    let otherAI: OtherAI

    init(_ question: Question) {
        self.question = question
        folder = question.shell.folder
        // From the shell, not from its pty: the tab may have closed since, and that number be another file's.
        group = question.shell.inFront.flatMap { $0 == question.shell ? nil : $0 }
        command = group?.title
        commandLine = Self.describe(leader: group, shell: question.shellPath)
        inTmux = group?.name == "tmux"
        agentGroup = inTmux ? question.tmuxPane.map { $0.inFront ?? $0 } : group
        guard let agentGroup else {
            (agentCommand, claude, record, otherAI) = (nil, nil, nil, .notLooked)
            return
        }
        agentCommand = agentGroup == group ? command : agentGroup.title
        let claude = ClaudeHome.claude(in: agentGroup)
        self.claude = claude
        record = ClaudeHome.record(of: claude)
        otherAI = record != nil || agentGroup.pid == question.notAI ? .notLooked
            : OtherAIWatcher.process(in: agentGroup).map { .found($0, $1) } ?? .none
    }

    private static let queue = DispatchQueue(label: "Shannon looks", qos: .userInitiated)

    static func take(_ question: Question, then: @escaping @MainActor (ProcessLook) -> Void) {
        queue.async {
            let look = ProcessLook(question)
            DispatchQueue.main.async { then(look) }
        }
    }

    private static func describe(leader: MacProcess?, shell: String) -> String {
        guard let leader, let words = leader.arguments?.joined(separator: " ") else { return "-" + (shell as NSString).lastPathComponent }
        let helper = leader.newestHelper?.title.map { $0 + " ◂ " } ?? ""
        return helper + (words.count > 90 ? String(words.prefix(89)) + "…" : words)
    }
}
