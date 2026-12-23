import Foundation

/// `git` and GitHub's `gh`, run for you in a project's folder, off the main thread. Neither ever waits for an
/// answer in a terminal: what needs one fails, and what it said is shown.
enum GitTools {
    struct Output: Sendable {
        /// Nil when it couldn't start or took too long.
        var status: Int32?
        var out = ""
        /// What it said on the side: progress, and why it failed.
        var said = ""
        var ok: Bool { status == 0 }
    }

    /// GitHub's own tool, where its installers put it.
    static var gh: String? {
        #if DEBUG
        // A test copy told of a stand-in never talks to GitHub.
        if let fake = ProcessInfo.processInfo.environment["SHANNON_GH"] { return fake == "none" ? nil : fake }
        #endif
        return Shell.which("gh")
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
        let quiet = ["-c", "core.fsmonitor=false", "-c", "core.quotepath=off"]
        let done = git(quiet + args, in: folder, input: input, timeout: timeout, extra: ["GIT_OPTIONAL_LOCKS": "0", "GIT_LITERAL_PATHSPECS": "1"])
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
        guard let git = Shell.which("git") else { return Output() }
        return run(git, ["-C", folder] + args, in: folder, input: input, timeout: timeout, extra: extra)
    }

    static func github(_ args: [String], in folder: String? = nil, input: String? = nil, timeout: TimeInterval = 20) -> Output {
        guard let gh else { return Output() }
        return run(gh, args, in: folder, input: input, timeout: timeout, extra: [:])
    }

    private static func run(_ tool: String, _ args: [String], in folder: String?, input: String?, timeout: TimeInterval, extra: [String: String]) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        if let folder { process.currentDirectoryURL = URL(fileURLWithPath: folder) }
        process.environment = environment.merging(extra) { $1 }
        let out = Pipe(), err = Pipe(), inlet = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = input == nil ? FileHandle.nullDevice : inlet
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch { return Output(said: error.localizedDescription) }
        // Both read while it runs, so neither fills up and stalls it.
        final class Box: @unchecked Sendable { var data = Data() }
        let box = (out: Box(), err: Box())
        let reads = DispatchGroup()
        for (pipe, box) in [(out, box.out), (err, box.err)] {
            reads.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                box.data = pipe.fileHandleForReading.readDataToEndOfFile()
                reads.leave()
            }
        }
        if let input {
            DispatchQueue.global(qos: .userInitiated).async {
                // It may be gone already: writing to it then must not take the app down (SIGPIPE).
                _ = fcntl(inlet.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                try? inlet.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                try? inlet.fileHandleForWriting.close()
            }
        }
        guard ended.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            return Output(said: "It took too long.")
        }
        // A program it started and left behind can hold its output open: what's there by now is enough.
        _ = reads.wait(timeout: .now() + 2)
        return Output(status: process.terminationStatus, out: String(decoding: box.out.data, as: UTF8.self), said: String(decoding: box.err.data, as: UTF8.self))
    }

    /// The PATH your terminal has, for a project's own hooks: they start node, python or a linter from wherever
    /// you installed it. Asked of your shell once, the first time a project with hooks needs it.
    static let shellPath: String? = {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let mark = "__shannon_path__"
        let done = run(shell, ["-ilc", "printf '\\n\(mark)%s\\n' \"$PATH\""], in: NSHomeDirectory(), input: nil, timeout: 8,
                       extra: ["SHELL": shell, "TERM": "dumb"])
        return done.out.split(separator: "\n").last { $0.hasPrefix(mark) }.map { String($0.dropFirst(mark.count)) }.flatMap { $0.isEmpty ? nil : $0 }
    }()
}
