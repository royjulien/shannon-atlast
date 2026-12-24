import AppKit
import ShannonCore

/// The AIs you use in Shannon, and whether each is ready: installed, and signed in with your subscription
/// or given an API key. Shannon never reads an app's sign-in (only whether it's there); an API key you give
/// is kept in a file only you can read and handed to that app alone, when it starts.
@MainActor @Observable
final class AIAccounts {
    static let shared = AIAccounts()

    enum Status: Equatable {
        case notInstalled
        /// Its app is being asked.
        case checking
        case signedOut
        case subscription
        case apiKey
        var ready: Bool { self == .subscription || self == .apiKey }
    }

    private static let addedKey = "aiProviders.added"
    private static let defaultKey = "aiProviders.default"

    /// The AIs you added, Claude always first.
    private(set) var added: [AIProvider]
    /// What a new session starts with.
    var defaultAI: AIProvider {
        didSet { UserDefaults.standard.set(defaultAI.rawValue, forKey: Self.defaultKey) }
    }
    /// Picked once, by you or in the first steps.
    var hasDefault: Bool { UserDefaults.standard.object(forKey: Self.defaultKey) != nil }
    private(set) var statuses: [AIProvider: Status] = [:]
    private(set) var paths: [AIProvider: String] = [:]

    @ObservationIgnored weak var model: AppModel?

    private init() {
        let saved = (UserDefaults.standard.stringArray(forKey: Self.addedKey) ?? []).compactMap(AIProvider.init(rawValue:))
        added = [.claude] + saved.filter { $0 != .claude }
        defaultAI = UserDefaults.standard.string(forKey: Self.defaultKey).flatMap(AIProvider.init(rawValue:)) ?? .claude
        refresh()
    }

    func status(_ ai: AIProvider) -> Status { ai == .claude ? claude : statuses[ai] ?? .notInstalled }

    /// Chats can start with it. Claude's before Claude Code has said whether you're signed in, too.
    func ready(_ ai: AIProvider) -> Bool { status(ai).ready || (ai == .claude && status(ai) == .checking) }

    /// Claude's is what your Claude account knows, as of now.
    private var claude: Status {
        let account = ClaudeAccount.shared
        if account.status?.signedIn == true { return .subscription }
        if account.state == .notInstalled { return .notInstalled }
        return hasKey(.claude) ? .apiKey : account.status == nil ? .checking : .signedOut
    }

    /// It can use the browser: Claude and ChatGPT are given it, Grok has what Claude Code has, and Gemini can't yet.
    func opensSites(_ ai: AIProvider) -> Bool {
        switch ai { case .claude, .openai: true; case .grok: paths[.claude] != nil; case .google: false }
    }

    func add(_ ai: AIProvider) {
        guard !added.contains(ai) else { return }
        added.append(ai)
        save()
    }

    /// Out of Shannon's lists; its app and sign-in stay as they are.
    func remove(_ ai: AIProvider) {
        guard ai != .claude else { return }
        added.removeAll { $0 == ai }
        if defaultAI == ai { defaultAI = .claude }
        save()
    }

    private func save() { UserDefaults.standard.set(added.map(\.rawValue), forKey: Self.addedKey) }

    /// The models each AI's app says your account has, once you're signed in (never guessed).
    private(set) var models: [AIProvider: [AIModel]] = [:]
    /// What its app answered when asked, by AI: signed in or not; nil until asked.
    private var answers: [AIProvider: Bool] = [:]
    private var asked: [AIProvider: Date] = [:]

    /// Looks again: on opening Settings, after a sign-in, when Shannon comes back to the front. Each app is
    /// asked itself whether you're signed in (and for its models), at most once a minute.
    func refresh(force: Bool = false) {
        let there = Set(AIProvider.allCases.filter { FileManager.default.fileExists(atPath: Self.keyFile($0).path) })
        if there != keys { keys = there }
        for ai in AIProvider.allCases {
            let path = Self.find(ai)
            paths[ai] = path
            if ai == .claude { models[ai] = ai.models(); continue }
            statuses[ai] = status(of: ai, path: path)
            guard let path, force || Date().timeIntervalSince(asked[ai] ?? .distantPast) > 60 else { continue }
            asked[ai] = Date()
            Task {
                let answer = await Task.detached { Self.ask(ai, program: path) }.value
                guard let answer else { return }
                answers[ai] = answer.signedIn
                // Codex's list is its own cache of your account's models: there when it has them.
                models[ai] = answer.signedIn || hasKey(ai) || ai == .openai ? answer.models : []
                statuses[ai] = status(of: ai, path: path)
                model?.startFirstChat()
            }
        }
    }

    /// When a picker needs them and none are known yet: Codex's own list, read now; others asked again.
    func loadModels(_ ai: AIProvider) {
        guard models[ai]?.isEmpty ?? true else { return }
        if ai == .openai {
            let found = AIProvider.codexModels()
            if !found.isEmpty { models[ai] = found; return }
        }
        refresh(force: true)
    }

    private func status(of ai: AIProvider, path: String?) -> Status {
        guard path != nil else { return .notInstalled }
        if answers[ai] == true { return .subscription }
        if hasKey(ai) { return .apiKey }
        return answers[ai] == nil ? .checking : .signedOut
    }

    /// Asks the app: `grok models` says "You are not authenticated." when you aren't, and lists the models
    /// your account has; `codex login status` exits 0 only when signed in. Nothing is read from their
    /// sign-in files. Any browser they'd open goes nowhere, and they can't wait for input.
    nonisolated static func ask(_ ai: AIProvider, program: String) -> (signedIn: Bool, models: [AIModel])? {
        switch ai {
        case .grok:
            guard let (out, _) = run(program, ["models"]) else { return nil }
            let signedIn = !out.localizedCaseInsensitiveContains("not authenticated")
            return (signedIn, AIProvider.grokModels(listed: out, cache: try? Data(contentsOf: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".grok/models_cache.json"))))
        case .openai:
            guard let (out, status) = run(program, ["login", "status"]) else { return nil }
            // "Logged in using ChatGPT" or "API key configured", exit 0; "Not logged in", exit 1.
            return (status == 0, AIProvider.codexModels())
        case .google:
            let signedIn = AIProvider.geminiSignedIn(home: OtherAIWatcher.home)
            guard signedIn, let (out, status) = run(program, ["--list-models", "-o", "json"]), status == 0 else { return (signedIn, []) }
            return (signedIn, AIProvider.geminiModels(listed: out))
        case .claude:
            return nil
        }
    }

    /// Runs an app's own command for at most 20 s, its output and exit status.
    nonisolated private static func run(_ program: String, _ arguments: [String]) -> (String, Int32)? {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["BROWSER"] = "/usr/bin/true"
        env["NO_COLOR"] = "1"
        env["PATH"] = ([URL(fileURLWithPath: program).deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin"] + (env["PATH"].map { [$0] } ?? [])).joined(separator: ":")
        process.environment = env
        process.standardOutput = out
        process.standardError = out
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if process.isRunning { process.terminate() } }
        // Read on the side: a helper it leaves behind can keep the pipe open long after it's done.
        let read = Output()
        DispatchQueue.global().async { read.set(out.fileHandleForReading.readDataToEndOfFile()) }
        process.waitUntilExit()
        _ = read.done.wait(timeout: .now() + 1)
        return (String(decoding: read.data, as: UTF8.self), process.terminationStatus)
    }

    private final class Output: @unchecked Sendable {
        private let lock = NSLock()
        private var bytes = Data()
        let done = DispatchSemaphore(value: 0)
        var data: Data { lock.withLock { bytes } }
        func set(_ data: Data) { lock.withLock { bytes = data }; done.signal() }
    }

    /// The app's program: on the PATH a terminal has, or where its installer puts it.
    nonisolated static func find(_ ai: AIProvider) -> String? {
        #if DEBUG
        // A test copy finds only the stand-ins in its stand-in home, never your own AIs.
        if let test = ProcessInfo.processInfo.environment["SHANNON_AI_HOME"] {
            return ai.programs.map { "\(test)/bin/\($0)" }.first(where: FileManager.default.isExecutableFile)
        }
        #endif
        let env = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var folders = ai.knownFolders + env + [AISetup.bin.path]
        let nvm = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".nvm/versions/node").path
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvm) {
            folders += versions.sorted().reversed().map { "\(nvm)/\($0)/bin" }
        }
        for folder in folders {
            for program in ai.programs {
                let path = "\(folder)/\(program)"
                if FileManager.default.isExecutableFile(atPath: path) { return path }
            }
        }
        return nil
    }

    // MARK: API keys

    private static var support: URL {
        #if DEBUG
        // Never your own keys in a copy being tested.
        if let test = ProcessInfo.processInfo.environment["SHANNON_SUPPORT_DIR"] { return URL(fileURLWithPath: test) }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Shannon")
    }
    private static func keyFile(_ ai: AIProvider) -> URL { support.appending(path: "keys/\(ai.rawValue).env") }

    /// The AIs you gave one for. Kept here too, so what's on screen follows when one comes or goes.
    private var keys: Set<AIProvider> = []
    func hasKey(_ ai: AIProvider) -> Bool { keys.contains(ai) }

    /// Kept for that app alone, readable only by you.
    func setKey(_ key: String, for ai: AIProvider) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let file = Self.keyFile(ai)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let line = "export \(ai.apiKeyVariable)='\(trimmed.replacingOccurrences(of: "'", with: ""))'\n"
        FileManager.default.createFile(atPath: file.path, contents: Data(line.utf8), attributes: [.posixPermissions: 0o600])
        add(ai)
        refresh(force: true)
        model?.startFirstChat()
    }

    func removeKey(_ ai: AIProvider) {
        try? FileManager.default.removeItem(at: Self.keyFile(ai))
        refresh()
    }

    /// Starts the app with its key in its environment, and nothing else's: a small script that reads the
    /// key file and runs the command. Nothing is typed with the key in it.
    private static func runner() -> String {
        let url = support.appending(path: "ai-run")
        #if DEBUG
        let keys = support.appending(path: "keys").path
        #else
        let keys = "$HOME/Library/Application Support/Shannon/keys"
        #endif
        let script = """
        #!/bin/sh
        # Shannon: runs an AI's app with the API key you gave Shannon for it.
        key="\(keys)/$1.env"
        shift
        [ -f "$key" ] && . "$key"
        exec "$@"

        """
        if (try? String(contentsOf: url, encoding: .utf8)) != script {
            try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o755])
        }
        return url.path
    }

    // MARK: Starting

    /// The command a new session of this AI starts with, its key handed over when that's how it signs in.
    func command(_ ai: AIProvider, model: String? = nil, effort: String? = nil) -> String {
        // Its program by where it is: one Shannon installed isn't on the terminal's PATH, nor is the Node
        // Gemini runs on, so that folder goes first on it.
        let program = paths[ai] ?? Self.find(ai)
        var start = ai.startCommand(program: ai == .claude ? nil : program, model: model, effort: effort)
        if let program, program.hasPrefix(AISetup.bin.path) {
            start = "PATH=" + AIProvider.shellWord(AISetup.bin.path) + ":\"$PATH\" " + start
        }
        // Codex takes the browser (Shannon's tools for pages) for this run only; Grok finds it where Claude
        // Code has it.
        if ai == .openai {
            let shim = Bundle.main.bundleURL.appending(path: "Contents/MacOS/atlast-mcp").path
            start += " -c " + AIProvider.shellWord("mcp_servers.atlast.command=\"\(shim)\"")
        }
        guard status(ai) == .apiKey else { return start }
        return "'\(Self.runner())' \(ai.rawValue) " + start
    }

    // MARK: Installing and signing in, out of sight (AISetup)

    func install(_ ai: AIProvider, in windowID: UUID) { AISetup.shared.install(ai) }
    func signIn(_ ai: AIProvider, in windowID: UUID) { AISetup.shared.signIn(ai) }
    func signOut(_ ai: AIProvider, in windowID: UUID) { AISetup.shared.signOut(ai) }
}
