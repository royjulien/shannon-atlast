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

    /// It can use the browser: Claude, Codex and Antigravity are given it, Grok has what Claude Code has, and Gemini can't.
    func opensSites(_ ai: AIProvider) -> Bool {
        switch ai { case .claude, .openai, .antigravity: true; case .grok: paths[.claude] != nil; case .google: false }
    }

    /// The AIs to pick from. Google's plans moved from Gemini CLI to Antigravity, so Gemini is only there for who uses it: with a
    /// key, a company license it works with, or its app here and picked before.
    var offered: [AIProvider] { AIProvider.allCases.filter { $0 != .google || usesGemini } }
    private var usesGemini: Bool { hasKey(.google) || (added.contains(.google) && paths[.google] != nil) || (answers[.google] == true && models[.google]?.isEmpty == false) }

    func add(_ ai: AIProvider) {
        guard !added.contains(ai) else { return }
        added.append(ai)
        save()
        if ai == .antigravity, let path = paths[ai] { Task.detached { Self.giveBrowser(antigravity: path) } }
    }

    /// Out of Shannon's lists; its app and sign-in stay as they are.
    func remove(_ ai: AIProvider) {
        guard ai != .claude else { return }
        added.removeAll { $0 == ai }
        if defaultAI == ai { defaultAI = .claude }
        save()
        if ai == .antigravity, let path = paths[ai] { Task.detached { Self.takeBrowser(antigravity: path) } }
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
        if there != keys {
            keys = there
            // Chats from before start with the script too.
            if !there.isEmpty { _ = Self.runner() }
        }
        for ai in AIProvider.allCases {
            let path = Self.find(ai)
            paths[ai] = path
            if ai == .claude { models[ai] = ai.models(); continue }
            statuses[ai] = status(of: ai, path: path)
            guard let path, force || Date().timeIntervalSince(asked[ai] ?? .distantPast) > 60 else { continue }
            asked[ai] = Date()
            let key = hasKey(ai) ? Self.runner() : nil, mine = added.contains(ai)
            Task {
                let answer = await Task.detached {
                    if ai == .antigravity, mine { Self.giveBrowser(antigravity: path) }
                    return Self.ask(ai, program: path, key: key)
                }.value
                guard let answer else { return }
                if let before = answers[ai], before != answer.signedIn { PlanWatch.shared.forget(ai) } // signed out, or in as someone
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
    /// `key`: the script that hands it the key you gave Shannon for it, when you did.
    nonisolated static func ask(_ ai: AIProvider, program: String, key: String? = nil) -> (signedIn: Bool, models: [AIModel])? {
        switch ai {
        case .antigravity:
            guard let (_, status) = run(program, ["login", "--status"]) else { return nil }
            // Its list is your account's, or the key's.
            let listed = status == 0 ? run(program, ["models"]) : key.flatMap { run($0, [ai.rawValue, program] + AIProvider.antigravityWithKey + ["models"]) }
            return (status == 0, listed.map { $0.1 == 0 ? AIProvider.antigravityModels(listed: $0.0) : [] } ?? [])
        case .grok:
            guard let (out, _) = run(program, ["models"]) else { return nil }
            let signedIn = !out.localizedCaseInsensitiveContains("not authenticated")
            return (signedIn, AIProvider.grokModels(listed: out, cache: try? Data(contentsOf: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".grok/models_cache.json"))))
        case .openai:
            guard let (_, status) = run(program, ["login", "status"]) else { return nil }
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

    /// Asks the app which plan you're on, and how much of it is used where it says. Antigravity's doesn't name it.
    nonisolated static func plan(_ ai: AIProvider, program: String) -> (plan: AIPlan?, usage: PlanUsage?) {
        switch ai {
        case .openai:
            // It answers as long as it's being listened to: hung up on, it may leave before it has.
            let said = Shell.converse(program, ["app-server"], environment: environment(program), saying: AIPlan.codexQuestion, timeout: 20) { AIPlan.codexAnswer(in: $0) != nil }
            return (AIPlan(codex: said), nil)
        case .grok:
            guard let json = Shell.output(of: program, ["usage", "--json"], environment: environment(program), timeout: 20).out.data(using: .utf8) else { return (nil, nil) }
            return (AIPlan(grok: json), PlanUsage(grok: json, at: Date()))
        case .claude, .antigravity, .google: return (nil, nil)
        }
    }

    /// Runs an app's own command for at most 20 s, its output and exit status.
    nonisolated private static func run(_ program: String, _ arguments: [String], home: URL? = nil) -> (String, Int32)? {
        let done = Shell.output(of: program, arguments, environment: environment(program, home: home), timeout: 20, lateCounts: true)
        return done.status.map { (done.said + "\n" + done.out, $0) }
    }

    nonisolated private static func environment(_ program: String, home: URL? = nil) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        if let home { env["HOME"] = home.path }
        env["BROWSER"] = "/usr/bin/true"
        env["NO_COLOR"] = "1"
        env["PATH"] = ([URL(fileURLWithPath: program).deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin"] + (env["PATH"].map { [$0] } ?? [])).joined(separator: ":")
        return env
    }

    // MARK: The browser, for Antigravity

    /// It reads its connectors from one file, and takes none for a single run: Shannon's browser is added there with its own command,
    /// once, and again when Shannon moved. One you turned off there stays off.
    nonisolated private static func giveBrowser(antigravity program: String) {
        guard let home = antigravityHome else { return }
        let shim = Bundle.main.bundleURL.appending(path: "Contents/MacOS/atlast-mcp").path, now = antigravityBrowser(home)
        guard now.path != shim, !now.off else { return }
        _ = run(program, ["mcp", "add", "atlast", shim], home: home)
    }

    nonisolated private static func takeBrowser(antigravity program: String) {
        guard let home = antigravityHome, antigravityBrowser(home).path != nil else { return }
        _ = run(program, ["mcp", "remove", "atlast"], home: home)
    }

    /// Where its settings are; nil in a copy being tested with your own AIs: yours are the real Shannon's to change.
    nonisolated private static var antigravityHome: URL? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["SHANNON_AI_HOME"].map { URL(fileURLWithPath: $0) }
        #else
        return FileManager.default.homeDirectoryForCurrentUser
        #endif
    }

    nonisolated private static func antigravityBrowser(_ home: URL) -> (path: String?, off: Bool) {
        let all = (try? Data(contentsOf: home.appending(path: ".gemini/config/mcp_config.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let ours = (all?["mcpServers"] as? [String: Any])?["atlast"] as? [String: Any]
        return (ours?["command"] as? String, ours?["disabled"] as? Bool == true)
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
        let folders = ai.knownFolders + env + [AISetup.bin.path] + AISetup.nodeFolders
        return folders.flatMap { folder in ai.programs.map { "\(folder)/\($0)" } }.first(where: FileManager.default.isExecutableFile)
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
        // The key is what you want from here on, not the account it was signed in with, or wasn't.
        if ai == .google {
            AIProvider.geminiUsesItsKey(home: OtherAIWatcher.home, now: true)
            answers[ai] = AIProvider.geminiSignedIn(home: OtherAIWatcher.home)
        }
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
        let script = AIProvider.keyRunner(keys: keys)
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
            start = "PATH=" + ShellWord.quoted(AISetup.bin.path) + ":\"$PATH\" " + start
        }
        // Codex takes the browser (Shannon's tools for pages) for this run only; Grok finds it where Claude
        // Code has it.
        if ai == .openai {
            let shim = Bundle.main.bundleURL.appending(path: "Contents/MacOS/atlast-mcp").path
            start += " -c " + ShellWord.quoted("mcp_servers.atlast.command=\"\(shim)\"")
        }
        guard status(ai) == .apiKey else { return start }
        // For this run only: its own settings keep saying you use your account.
        if ai == .antigravity { start += " " + AIProvider.antigravityWithKey.map(ShellWord.quoted).joined(separator: " ") }
        if ai == .google { AIProvider.geminiUsesItsKey(home: OtherAIWatcher.home) }
        return "'\(Self.runner())' \(ai.rawValue) " + start
    }

    // MARK: Installing and signing in, out of sight (AISetup)

    func install(_ ai: AIProvider, in windowID: UUID) { AISetup.shared.install(ai) }
    func signIn(_ ai: AIProvider, in windowID: UUID) { AISetup.shared.signIn(ai) }
    func signOut(_ ai: AIProvider, in windowID: UUID) { AISetup.shared.signOut(ai) }
}
