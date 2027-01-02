import Foundation
import ShannonCore

/// `git` and GitHub's `gh`, run for you in a project's folder, off the main thread. Neither ever waits for an
/// answer in a terminal: what needs one fails, and what it said is shown.
enum GitTools {
    typealias Output = Shell.Output

    /// GitHub's own tool, where its installers put it.
    static var gh: String? {
        #if DEBUG
        // A test copy told of a stand-in never talks to GitHub.
        if let fake = ProcessInfo.processInfo.environment["SHANNON_GH"] { return fake == "none" ? nil : fake }
        #endif
        return Shell.path(of: "gh")
    }

    private static let environment: [String: String] = {
        let env = ProcessInfo.processInfo.environment
        var out: [String: String] = ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8", "LC_MESSAGES": "C",
                                     "GH_PROMPT_DISABLED": "1", "NO_COLOR": "1", "GH_NO_UPDATE_NOTIFIER": "1", "GH_HOST": "github.com", "GIT_TERMINAL_PROMPT": "0",
                                     "GIT_EDITOR": "true", "GIT_PAGER": "cat"]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "GH_CONFIG_DIR", "XDG_CONFIG_HOME", "SSH_AUTH_SOCK"] { out[key] = env[key] }
        return out
    }()

    /// Looks, and changes nothing: takes no lock a chat's own git would trip over, and starts no program the
    /// repository's settings name.
    static func look(_ args: [String], in folder: String, input: String? = nil, timeout: TimeInterval = 15) -> String? {
        var quiet = ["-c", "core.fsmonitor=false", "-c", "core.quotepath=off", "-c", "log.showSignature=false"]
        var extra = ["GIT_OPTIONAL_LOCKS": "0", "GIT_LITERAL_PATHSPECS": "1", "GIT_NO_LAZY_FETCH": "1", "GIT_ALLOW_PROTOCOL": "none"]
        // These two read your files the way the project's settings say.
        if args.first == "diff" || args.first == "status" {
            quiet += ["-c", "core.hooksPath=/dev/null"]
            let named = git(GitSettings.question, in: folder, timeout: timeout, extra: extra)
            guard named.ok || named.status == 1 else { return nil } // 1: none
            guard let off = GitSettings.off(named.out) else { return nil }
            if !off.isEmpty { extra["GIT_CONFIG_COUNT"] = String(off.count) }
            for (i, one) in off.enumerated() { (extra["GIT_CONFIG_KEY_\(i)"], extra["GIT_CONFIG_VALUE_\(i)"]) = (one.key, one.value) }
        }
        let done = git(quiet + args, in: folder, input: input, timeout: timeout, extra: extra)
        return done.ok ? done.out : nil
    }

    static func line(_ args: [String], in folder: String) -> String? {
        look(args, in: folder).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Changes the project. Another git at work in the folder (the chat's) holds its lock for a moment: it waits for it.
    /// `index`: a list of files to commit of its own, in place of the project's.
    static func change(_ args: [String], in folder: String, input: String? = nil, timeout: TimeInterval = 60, path: String? = nil, index: String? = nil) -> Output {
        var extra: [String: String] = [:]
        extra["PATH"] = path
        extra["GIT_INDEX_FILE"] = index
        var tries = 0
        while true {
            let done = git(args, in: folder, input: input, timeout: timeout, extra: extra)
            tries += 1
            guard !done.ok, done.said.contains(".lock': File exists"), tries < 6 else { return done }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// The same, for what goes to GitHub (`fetch`, `push`): your own way in first, then the sign-in `gh` has.
    static func online(_ args: [String], in folder: String, timeout: TimeInterval = 60, path: String? = nil) -> Output {
        let helper = gh.map { ["-c", "credential.https://github.com.helper=!'\($0)' auth git-credential"] } ?? []
        return change(helper + args, in: folder, timeout: timeout, path: path)
    }

    private static func git(_ args: [String], in folder: String, input: String? = nil, timeout: TimeInterval, extra: [String: String]) -> Output {
        guard let git = Shell.path(of: "git") else { return Output() }
        return run(git, ["-C", folder] + args, in: folder, input: input, timeout: timeout, extra: extra)
    }

    static func github(_ args: [String], in folder: String? = nil, input: String? = nil, timeout: TimeInterval = 20) -> Output {
        guard let gh else { return Output() }
        return run(gh, args, in: folder, input: input, timeout: timeout)
    }

    private static func run(_ tool: String, _ args: [String], in folder: String?, input: String? = nil, timeout: TimeInterval, extra: [String: String] = [:]) -> Output {
        Shell.output(of: tool, args, in: folder, environment: environment.merging(extra) { $1 }, input: input, timeout: timeout)
    }

    /// The PATH your terminal has, for a project's own hooks: they start node, python or a linter from wherever
    /// you installed it. Asked of your shell once, the first time a project with hooks needs it.
    static let shellPath: String? = {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let mark = "__shannon_path__"
        let done = run(shell, ["-ilc", "printf '\\n\(mark)%s\\n' \"$PATH\""], in: NSHomeDirectory(), timeout: 8,
                       extra: ["SHELL": shell, "TERM": "dumb"])
        return done.out.split(separator: "\n").last { $0.hasPrefix(mark) }.map { String($0.dropFirst(mark.count)) }.flatMap { $0.isEmpty ? nil : $0 }
    }()
}
