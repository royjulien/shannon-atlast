import AppKit
import ShannonCore

/// macOS's own Terminal: the tabs open in it, to bring them over. macOS asks you the first time whether Shannon may
/// control it.
@MainActor
enum TerminalApp {
    struct Trouble: LocalizedError {
        let errorDescription: String?
    }

    /// What's open in it now.
    static func tabs() throws -> [TerminalAppTab] {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").isEmpty else {
            throw Trouble(errorDescription: "Terminal.app is not running.")
        }
        // A line for each: its window's id, which tab of it, its tty, and its title. What's between them is named outside
        // of `tell`: in there, `tab` is one of Terminal's.
        let answer = try run("""
            set gap to tab
            set found to {}
            tell application "Terminal"
                repeat with aWindow in windows
                    repeat with place from 1 to count of tabs of aWindow
                        set one to tab place of aWindow
                        set end of found to ((id of aWindow) as text) & gap & place & gap & (tty of one) & gap & (custom title of one)
                    end repeat
                end repeat
            end tell
            set AppleScript's text item delimiters to linefeed
            return found as text
            """)
        let clients = tmuxClients()
        return (answer ?? "").split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, let window = Int(parts[0]), let index = Int(parts[1]), let (shell, front) = shell(in: parts[2]) else { return nil }
            let title = parts[3].isEmpty ? nil : parts[3]
            let (content, folder) = look(shell, front, title: title, tmux: clients[parts[2]])
            return TerminalAppTab(tty: parts[2], window: window, index: index, folder: folder ?? shell.folder, title: title, content: content)
        }
    }

    /// What runs in front of a shell, and the folder that's in when it says so itself.
    private static func look(_ shell: MacProcess, _ front: MacProcess?, title: String?, tmux: String?) -> (TerminalAppTab.Content, folder: String?) {
        guard let front, front.pid != getpgid(shell.pid) else { return (.shell(running: nil), nil) }
        let words = front.arguments ?? []
        if let claude = ClaudeHome.record(of: front) {
            let chat = AgentSessionRef(sessionID: claude.id, title: title.flatMap { ClaudeTitle($0) }?.name, arguments: words)
            return (.claude(chat, pid: front.pid, working: claude.status == .busy), claude.folder)
        }
        if let tmux, words.first == "tmux" { return (.tmux(session: tmux), nil) }
        return (.shell(running: words.joined(separator: " ")), nil)
    }

    /// The shell of a tab, and what's in front there. Terminal starts `login`, which starts it with a dash before its
    /// name. With a command of your own instead of a shell, `login` is all there is to go by: it's the system's, and only
    /// `ps` may say what's in front of it.
    private static func shell(in tty: String) -> (MacProcess, front: MacProcess?)? {
        let list = Shell.run("/bin/ps", ["-o", "pid=,tpgid=,comm=", "-t", URL(filePath: tty).lastPathComponent]) ?? ""
        let all = list.split(separator: "\n").compactMap { line -> (pid: pid_t, front: pid_t, isLogin: Bool)? in
            let parts = line.split(separator: " ", maxSplits: 2)
            guard parts.count == 3, let pid = pid_t(parts[0]), let front = pid_t(parts[1]) else { return nil }
            return (pid, front, parts[2].drop { $0 == " " }.hasPrefix("-"))
        }
        return (all.first(where: \.isLogin) ?? all.first).map { (MacProcess($0.pid), $0.front > 0 ? MacProcess($0.front) : nil) }
    }

    /// The tmux session each terminal shows, by tty.
    private static func tmuxClients() -> [String: String] {
        guard let tmux = Shell.path(of: "tmux") else { return [:] }
        let list = Shell.run(tmux, ["list-clients", "-F", "#{client_tty} #{session_name}"]) ?? ""
        let pairs = list.split(separator: "\n").map { $0.split(separator: " ", maxSplits: 1).map(String.init) }
        return Dictionary(pairs.filter { $0.count == 2 }.map { ($0[0], $0[1]) }) { $1 }
    }

    /// Types a line in a tab, with Return.
    static func type(_ line: String, in tab: TerminalAppTab) {
        let quoted = "\"" + line.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
        do { try run("tell application \"Terminal\" to do script \(quoted) in tab \(tab.index) of window id \(tab.window)") }
        catch { NSLog("Shannon: Terminal didn't take a line: \(error)") }
    }

    @discardableResult
    private static func run(_ script: String) throws -> String? {
        var trouble: NSDictionary?
        let answer = NSAppleScript(source: script)?.executeAndReturnError(&trouble)
        if let trouble {
            throw Trouble(errorDescription: "Could not read Terminal.app's tabs: \(trouble[NSAppleScript.errorMessage] as? String ?? "unknown error")")
        }
        return answer?.stringValue
    }
}

// MARK: - Bringing them over

extension TerminalApp {
    /// Opens tabs in a window of Shannon, in a group for each folder, and has what runs in them go on there: a Claude is
    /// ended in Terminal and resumed here; a tmux session is opened here and let go there; a shell starts in the same
    /// folder once you go to it. What went wrong is told, a line each.
    static func bring(_ tabs: [TerminalAppTab], to window: UUID, _ model: AppModel) async -> [String] {
        let groups = TerminalAppTab.byFolder(tabs).map { folder in
            (name: folder.name, pairs: folder.tabs.map { old -> (old: TerminalAppTab, new: TerminalTab) in
                let chat: AgentSessionRef? = if case .claude(let chat, _, _) = old.content { chat } else { nil }
                return (old, TerminalTab(name: old.name, autoTitle: old.folderName, cwd: old.folder, agentSession: chat))
            })
        }
        model.update(window) { $0.add(groups: groups.map { ($0.name, $0.pairs.map(\.new)) }) }
        // All at once: a Claude can take seconds to end.
        let moves = groups.flatMap(\.pairs).map { pair in Task { await move(pair.old, to: pair.new, model) } }
        var troubles: [String] = []
        for move in moves { if let trouble = await move.value { troubles.append(trouble) } }
        return troubles
    }

    /// Nil when it went well.
    private static func move(_ old: TerminalAppTab, to new: TerminalTab, _ model: AppModel) async -> String? {
        switch old.content {
        case .shell: return nil
        case .tmux(let session):
            model.sessions.session(for: new.id, cwd: new.cwd).view.send(txt: TmuxSessionRef(session: session).attach + "\r")
            try? await Task.sleep(for: .seconds(1.5)) // for it to be open here first
            let left = Shell.path(of: "tmux").flatMap { Shell.run($0, ["detach-client", "-t", old.tty]) }
            return left == nil ? "tmux \(session): could not detach Terminal.app's client" : nil
        case .claude(let chat, let pid, _):
            type("/exit", in: old)
            guard await ended(pid, within: .seconds(20)) else {
                return "Claude “\(chat.title ?? old.folderName)” did not exit in Terminal.app; use Resume once it has"
            }
            model.resumeAgent(new.id)
            return nil
        }
    }

    private static func ended(_ pid: pid_t, within time: Duration) async -> Bool {
        let end = ContinuousClock.now + time
        while kill(pid, 0) == 0 {
            if .now > end { return false }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return true
    }
}
