import Foundation

/// A chat to go back to: which one, and how its AI was started. Saved with the pane it's in.
public struct AgentSessionRef: Codable, Hashable, Sendable {
    public var sessionID: String
    public var title: String?
    /// The words of the command Claude was started with, the program first.
    public var arguments: [String]
    /// Where it was started: Claude finds its conversations by folder, and in tmux the terminal's can be another.
    public var cwd: String?

    /// Claude started but nothing was said yet: Claude Code keeps no conversation until the first message, so
    /// there's none to resume, and coming back starts Claude afresh, with the same flags. Not saved.
    public var empty = false

    /// Another AI's session (nil: Claude's), and the command its app starts with (with its key, if any).
    public var ai: AIProvider?
    public var launch: String?

    /// It stopped while Shannon was open: you ended it, or it couldn't go on (signed out, no connection). Offered
    /// where it was, and never started again by itself.
    public var ended: Bool?

    private enum CodingKeys: String, CodingKey { case sessionID, title, arguments, cwd, ai, launch, ended }

    /// ChatGPT, Grok or Gemini, open but with nothing said yet: it has no conversation, nor an id for one.
    public static func unsaid(_ ai: AIProvider, launch: String?, cwd: String?) -> AgentSessionRef {
        var ref = AgentSessionRef(sessionID: "", title: nil, arguments: [], cwd: cwd)
        ref.ai = ai
        ref.launch = launch
        return ref
    }

    /// No conversation to go back to: it starts anew.
    public var startsAfresh: Bool { empty || sessionID.isEmpty }
    public init(sessionID: String, title: String?, arguments: [String], cwd: String? = nil) {
        (self.sessionID, self.title) = (sessionID, title)
        (self.arguments, self.cwd) = (arguments, cwd)
    }

    /// Whether Claude Code kept this conversation: `<config>/projects/<folder>/<id>.jsonl`, in whichever folder.
    public func hasTranscript(in projects: URL) -> Bool {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        return folders.contains { fm.fileExists(atPath: $0.appendingPathComponent(sessionID + ".jsonl").path) }
    }

    /// The command that goes on with it. For Claude, with the options it had, less those that say which conversation
    /// to open (this one is) and less a first message, which would be asked again.
    public var resumeCommand: String {
        if let ai, ai != .claude { return resumeCommand(of: ai) }
        var words = arguments[...], kept: [String] = [], before = ""
        // Claude's own launcher starts it by its version's name, `2.1.281`.
        let program = words.popFirst() ?? "claude"
        let isClaude = program.split(separator: "/").last == "claude" || program.first?.isNumber == true
        while let word = words.popFirst() {
            let parts = word.split(separator: "=", maxSplits: 1).map(String.init), option = parts.first ?? word
            if ["--continue", "-c", "--fork-session"].contains(word) { continue }
            if ["--resume", "-r", "--session-id", "--from-pr"].contains(option) {
                // Its value goes too: the next word, unless it's in this one or was left out.
                if !word.contains("="), words.first?.hasPrefix("-") == false { words.removeFirst() }
                continue
            }
            // A word that's no option is the value of a long one right before it, or else a message.
            if word.hasPrefix("-") || (before.hasPrefix("--") && !before.contains("=")) { kept.append(word) }
            before = word
        }
        return ShellWord.line([isClaude ? "claude" : program] + kept + (startsAfresh ? [] : ["--resume", sessionID]))
    }

    private func resumeCommand(of ai: AIProvider) -> String {
        let start = launch ?? ai.programs[0]
        if startsAfresh { return start }
        let option = switch ai {
        case .openai: "resume"
        case .grok: "-r"
        case .antigravity: "--conversation"
        default: "--resume"
        }
        return "\(start) \(option) \(ShellWord.quoted(sessionID))"
    }
}
