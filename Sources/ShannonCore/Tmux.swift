import Foundation

/// A tmux session a terminal is in, and which tmux server has it. Saved, to get back into it.
public struct TmuxSessionRef: Codable, Hashable, Sendable {
    public var session: String
    /// How its server is named on a command line, `["-L", "work"]`; none for the usual one.
    public var socketArgs: [String]

    public init(session: String, socketArgs: [String] = []) {
        self.session = session
        self.socketArgs = socketArgs
    }

    /// Reads the server from the command a client was started with. Only tmux's own options say it: those after the
    /// command (`new -L x`) are the command's.
    public static func server(in arguments: [String]) -> [String] {
        var server: [String] = [], words = arguments.dropFirst()
        while let word = words.popFirst(), word.hasPrefix("-") {
            // Letters can go together, and a value right behind its letter: `-2uL work`, `-Lwork`.
            guard let letter = word.dropFirst().firstIndex(where: "cfLST".contains) else { continue }
            let rest = String(word[word.index(after: letter)...])
            guard let value = rest.isEmpty ? words.popFirst() : rest else { break }
            if "LS".contains(word[letter]) { server += ["-\(word[letter])", value] }
        }
        return server
    }

    private func command(_ words: String...) -> String { ShellWord.line(["tmux"] + socketArgs + words) }

    /// Goes back into it, while its server runs.
    public var attach: String { command("attach", "-t", session) }

    /// Makes it again and goes into it. `start` is typed in its shell, which is still there once that ends.
    public func recreate(in folder: String?, running start: String?) -> String {
        let place = folder.flatMap { $0.isEmpty ? nil : " -c " + ShellWord.quoted($0) } ?? ""
        let typed = start.map { [command("send-keys", "-t", session, $0, "Enter")] } ?? []
        return ([command("new-session", "-d", "-s", session) + place] + typed + [attach]).joined(separator: " && ")
    }
}

/// What a tmux client shows: tmux says, asked with `list-clients -F` and `format`.
public struct TmuxPane: Equatable, Sendable {
    public var session: String
    /// What the pane was started with, a shell most often.
    public var pid: Int32
    /// Given by the program in it.
    public var title: String

    /// One line per client. The title is last: it can have tabs of its own. (`display-message -c` wouldn't do: it tells
    /// about the client used last, whichever it's asked about.)
    public static let format = ["client_tty", "pane_pid", "session_name", "pane_title"].map { "#{\($0)}" }.joined(separator: "\t")

    public init(session: String, pid: Int32, title: String) {
        (self.session, self.pid, self.title) = (session, pid, title)
    }

    /// The answer's line for the client in the terminal `tty`; nil when it has none, or one that makes no sense.
    public init?(answer: String, tty: String) {
        guard let line = answer.split(separator: "\n").first(where: { $0.hasPrefix(tty + "\t") }) else { return nil }
        let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 2, let pid = Int32(parts[1]), pid > 0, !parts[2].isEmpty else { return nil }
        self.init(session: parts[2], pid: pid, title: parts.count > 3 ? parts[3] : "")
    }
}

/// How a terminal gets back to what it had before Shannon was quit.
public struct TabRecovery: Equatable, Sendable {
    public enum Tmux: Equatable, Sendable {
        /// Still running, and so is whatever was in it.
        case running(TmuxSessionRef)
        /// Gone with its server (the Mac was restarted): made again, and the chat resumed inside.
        case gone(TmuxSessionRef)
    }

    public let agent: AgentSessionRef?
    /// Nil: the chat was in the terminal itself.
    public let tmux: Tmux?

    /// Nil when it had neither a chat nor tmux. `isRunning` asks tmux.
    public init?(agent: AgentSessionRef?, tmux: TmuxSessionRef?, isRunning: (TmuxSessionRef) -> Bool) {
        if agent == nil, tmux == nil { return nil }
        self.agent = agent
        self.tmux = tmux.map { isRunning($0) ? .running($0) : .gone($0) }
    }

    /// The line to type in its shell, which is in `folder`. A chat's own folder goes first: Claude only finds a
    /// conversation from there.
    public func command(in folder: String?) -> String {
        switch tmux {
        case .running(let ref): ref.attach
        case .gone(let ref): ref.recreate(in: agent?.cwd ?? folder, running: agent?.resumeCommand)
        case nil: agent?.resumeCommand ?? ""
        }
    }

    /// It stopped by itself, or was ended: yours to pick up, never started again as Shannon opens.
    public var isEnded: Bool { tmux == nil && agent?.ended == true }
}
