import AppKit
import AtlastKit
import CryptoKit
import ShannonCore

/// Installing an AI's app, signing in to it and out of it, out of sight: Settings › AI shows how far along
/// it is, and what to do next. No terminal. Apps Shannon installs itself go in its own folder, so nothing
/// needs your password: Codex as the program OpenAI publishes, Gemini through Node (brought along when the
/// Mac has none), Antigravity as the program Google publishes, Grok and Claude Code with their makers' own installers.
@MainActor @Observable
final class AISetup {
    static let shared = AISetup()

    struct Job: Equatable {
        enum Kind { case installing, signingIn, signingOut }
        var kind: Kind
        /// What's happening, in a few words.
        var step: String
        /// How much is done, when it can be told (a download); nil spins.
        var fraction: Double?
        /// What went wrong, said plainly; the job stays until you try again or close it.
        var failure: String?
        /// The sign-in page, to open again if it didn't open.
        var page: URL?
    }

    private(set) var jobs: [AIProvider: Job] = [:]
    @ObservationIgnored private var tasks: [AIProvider: Task<Void, Never>] = [:]
    @ObservationIgnored private var processes: [AIProvider: Process] = [:]
    /// Everything each app printed, for Copy Details.
    @ObservationIgnored private(set) var logs: [AIProvider: String] = [:]

    /// Where Shannon puts the apps it installs: `bin` holds their programs.
    nonisolated static var folder: URL {
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["SHANNON_AI_INSTALL"] { return URL(fileURLWithPath: test) }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Shannon/ai")
    }
    nonisolated static var bin: URL { folder.appending(path: "bin") }

    func job(_ ai: AIProvider) -> Job? { jobs[ai] }

    /// The AI whose sign-in page is open. Claude's sign-in is its account's (ClaudeAccount).
    var signingIn: AIProvider? { AIProvider.allCases.first { jobs[$0].map { $0.kind == .signingIn && $0.failure == nil && $0.page != nil } ?? false } }

    // MARK: Installing

    func install(_ ai: AIProvider) {
        guard jobs[ai] == nil || jobs[ai]?.failure != nil else { return }
        logs[ai] = ""
        jobs[ai] = Job(kind: .installing, step: "Getting ready…")
        tasks[ai] = Task {
            do {
                try FileManager.default.createDirectory(at: Self.bin, withIntermediateDirectories: true)
                #if DEBUG
                if FirstRunCopy.standIns { try await pretend(ai) } else { try await bring(ai) }
                #else
                try await bring(ai)
                #endif
                guard !Task.isCancelled else { return }
                step(ai, "Checking…")
                AIAccounts.shared.add(ai)
                AIAccounts.shared.refresh(force: true)
                if ai == .claude { ClaudeAccount.shared.refresh() }
                guard AIAccounts.find(ai) != nil else { throw Problem("\(ai.appName) was installed but isn’t where Shannon looks for it.") }
                jobs[ai] = nil
            } catch is CancellationError {
                jobs[ai] = nil
            } catch {
                guard !Task.isCancelled else { jobs[ai] = nil; return }
                jobs[ai]?.failure = (error as? Problem)?.message ?? "Couldn’t install \(ai.appName): \(error.localizedDescription)"
            }
            tasks[ai] = nil
        }
    }

    /// What it's at now, not yet known how far along.
    private func step(_ ai: AIProvider, _ words: String) {
        jobs[ai]?.step = words
        jobs[ai]?.fraction = nil
    }

    private func bring(_ ai: AIProvider) async throws {
        switch ai {
        case .openai: try await installCodex()
        case .antigravity: try await installAntigravity()
        case .google: try await installGemini()
        case .grok: try await runInstaller(ai, "curl -fsSL https://x.ai/cli/install.sh | bash")
        case .claude: try await runInstaller(ai, "curl -fsSL https://claude.ai/install.sh | bash")
        }
    }

    #if DEBUG
    /// In the copy that tries the first steps: as long as a quick download, and nothing comes in.
    private func pretend(_ ai: AIProvider) async throws {
        step(ai, "Downloading \(ai.appName)…")
        for n in 1...40 { try await Task.sleep(for: .milliseconds(90)); jobs[ai]?.fraction = Double(n) / 40 }
        step(ai, "Installing \(ai.appName)…")
        try await Task.sleep(for: .seconds(1))
        FirstRunCopy.install(ai.programs[0])
    }
    #endif

    /// Codex, as the single program OpenAI publishes for Macs: no Node needed.
    private func installCodex() async throws {
        #if arch(arm64)
        let arch = "aarch64"
        #else
        let arch = "x86_64"
        #endif
        let url = URL(string: "https://github.com/openai/codex/releases/latest/download/codex-\(arch)-apple-darwin.tar.gz")!
        step(.openai, "Downloading Codex…")
        let archive = try await download(url, for: .openai)
        step(.openai, "Installing Codex…")
        let unpacked = FileManager.default.temporaryDirectory.appending(path: "shannon-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: unpacked); try? FileManager.default.removeItem(at: archive) }
        try await run("/usr/bin/tar", ["-xzf", archive.path, "-C", unpacked.path], for: .openai)
        let files = try FileManager.default.contentsOfDirectory(atPath: unpacked.path)
        guard let program = files.first(where: { $0.hasPrefix("codex") }) else { throw Problem("The Codex download didn’t have Codex in it. Try again later.") }
        let target = Self.bin.appending(path: "codex")
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: unpacked.appending(path: program), to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
    }

    /// Antigravity, as the single program Google publishes, checked against the sum Google gives for it. Its installer script does the
    /// same, and then also changes your shell's settings: it's only run if the list of downloads it reads moved.
    private func installAntigravity() async throws {
        let ai = AIProvider.antigravity, target = Self.bin.appending(path: "agy")
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "amd64"
        #endif
        step(ai, "Downloading Antigravity…")
        struct Release: Decodable { let url: URL; let sha512: String }
        let list = URL(string: "https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/darwin_\(arch).json")!
        let offline = Problem("Couldn’t download Antigravity. Check your connection and try again.")
        let found: (Data, URLResponse)
        do { found = try await URLSession.shared.data(from: list) } catch is URLError { try Task.checkCancellation(); throw offline }
        guard let release = try? JSONDecoder().decode(Release.self, from: found.0), release.url.scheme == "https" else {
            return try await runInstaller(ai, "curl -fsSL https://antigravity.google/cli/install.sh | bash -s -- --dir " + ShellWord.quoted(Self.bin.path))
        }
        let archive: URL
        do { archive = try await download(release.url, for: ai) } catch { try Task.checkCancellation(); logs[ai, default: ""] += "\(error)\n"; throw offline }
        defer { try? FileManager.default.removeItem(at: archive) }
        step(ai, "Installing Antigravity…")
        let sum = try await Task.detached { SHA512.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined() }.value
        guard sum == release.sha512.lowercased() else { throw Problem("The Antigravity download came in damaged. Try again.") }
        let unpacked = FileManager.default.temporaryDirectory.appending(path: "shannon-antigravity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: unpacked) }
        try await run("/usr/bin/tar", ["-xzf", archive.path, "-C", unpacked.path, "antigravity"], for: ai)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: unpacked.appending(path: "antigravity"), to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
    }

    /// Gemini runs on Node: the Mac's own when it has one, else Node brought into Shannon's folder.
    private func installGemini() async throws {
        let npm = try await npmProgram()
        step(.google, "Installing Gemini…")
        let node = URL(fileURLWithPath: npm).deletingLastPathComponent().path
        try await run(npm, ["install", "-g", "--prefix", Self.folder.path, "--no-fund", "--no-audit", "@google/gemini-cli"],
                      for: .google, path: [Self.bin.path, node])
    }

    private func npmProgram() async throws -> String {
        #if DEBUG
        let mine = ProcessInfo.processInfo.environment["SHANNON_AI_NO_NPM"] == nil
        #else
        let mine = true
        #endif
        if mine, let npm = Self.findTool("npm") { return npm }
        // Node's own build for Macs, its long-term release.
        step(.google, "Getting ready…")
        let (data, _) = try await URLSession.shared.data(from: URL(string: "https://nodejs.org/dist/index.json")!)
        let releases = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        guard let version = releases.first(where: { ($0["lts"] as? String) != nil })?["version"] as? String else {
            throw Problem("Couldn’t download Gemini. Check your connection and try again.")
        }
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x64"
        #endif
        let name = "node-\(version)-darwin-\(arch)"
        step(.google, "Downloading Gemini…")
        let archive = try await download(URL(string: "https://nodejs.org/dist/\(version)/\(name).tar.gz")!, for: .google)
        defer { try? FileManager.default.removeItem(at: archive) }
        step(.google, "Installing Gemini…")
        let home = Self.folder.appending(path: "node")
        try? FileManager.default.removeItem(at: home)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try await run("/usr/bin/tar", ["-xzf", archive.path, "-C", home.path, "--strip-components", "1"], for: .google)
        for tool in ["node", "npm", "npx"] {
            let link = Self.bin.appending(path: tool)
            try? FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: home.appending(path: "bin/\(tool)"))
        }
        return Self.bin.appending(path: "npm").path
    }

    /// A maker's own installer script (Grok, Claude Code), as its instructions say to run it.
    private func runInstaller(_ ai: AIProvider, _ command: String) async throws {
        step(ai, "Installing \(ai.appName)…")
        try await run("/bin/bash", ["-c", command], for: ai)
    }

    /// A tool on the Mac (npm), where a terminal would find it.
    nonisolated static func findTool(_ name: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var folders = [bin.path, "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.volta/bin", "\(home)/.local/bin"]
        folders += (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return (folders + nodeFolders).map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Where nvm keeps the programs of each Node it has.
    nonisolated static var nodeFolders: [String] {
        let nvm = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".nvm/versions/node").path
        return ((try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(nvm)/\($0)/bin" }
    }

    // MARK: Signing in and out

    /// Its own sign-in, out of sight: the page opens in your browser (Shannon, when it's the Mac's browser),
    /// and the row says to finish there. Claude's opens in Shannon's browser as always.
    func signIn(_ ai: AIProvider) {
        if ai == .claude { ClaudeAccount.shared.signIn(); return }
        // Gemini signs in only inside its own window, and Google moved personal plans to another app:
        // in Shannon it takes an API key.
        guard ai != .google else { return }
        guard let program = AIAccounts.find(ai) else { return install(ai) }
        AIAccounts.shared.add(ai)
        logs[ai] = ""
        jobs[ai] = Job(kind: .signingIn, step: "Opening \(ai.maker)’s sign-in page…")
        // Without the page it opened, once its job is done or you gave up.
        let backWhereYouWere = AIAccounts.shared.model?.wayBack() ?? {}
        leftSettings = false
        tasks[ai] = Task {
            do {
                // Antigravity opens its page with `open`, which goes to the Mac's browser: it finds one of Shannon's first.
                try await run(program, ["login"], for: ai, path: ai == .antigravity ? Self.opener().map { [$0] } ?? [] : [], signingIn: true)
                step(ai, "Checking…")
                backWhereYouWere()
                // It may be another account now.
                PlanWatch.shared.forget(ai)
                PlanWatch.shared.refreshPlan(ai)
                AIAccounts.shared.refresh(force: true)
                jobs[ai] = nil
                // Settings made room for the page: there again, where its row says it's ready.
                if leftSettings, let model = AIAccounts.shared.model { SettingsPanel.shared.show(tab: "ai", model: model) }
            } catch is CancellationError {
                jobs[ai] = nil
                backWhereYouWere()
            } catch {
                guard !Task.isCancelled else { jobs[ai] = nil; return backWhereYouWere() }
                jobs[ai]?.failure = "Sign-in didn’t finish. Try again, or use an API key."
            }
            tasks[ai] = nil
        }
    }

    /// A folder with an `open` in it that gives web pages to Shannon, and the rest to the Mac's own.
    private static func opener() -> String? {
        let folder = Self.folder.appending(path: "open"), file = folder.appending(path: "open")
        let script = """
        #!/bin/sh
        # Shannon: a page an AI's app opens to sign you in opens in Shannon's own browser.
        case "$1" in http://*|https://*) exec \(ShellWord.quoted(ClaudeAccount.browserCommand)) "$1";; esac
        exec /usr/bin/open "$@"

        """
        if (try? String(contentsOf: file, encoding: .utf8)) != script {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard FileManager.default.createFile(atPath: file.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o755]) else { return nil }
        }
        return folder.path
    }

    func signOut(_ ai: AIProvider) {
        guard let program = AIAccounts.find(ai), let logout = ai.logoutCommand?.split(separator: " ").dropFirst().map(String.init) else { return }
        logs[ai] = ""
        jobs[ai] = Job(kind: .signingOut, step: "Signing out…")
        tasks[ai] = Task {
            try? await run(program, logout, for: ai)
            AIAccounts.shared.refresh(force: true)
            jobs[ai] = nil
            tasks[ai] = nil
        }
    }

    /// Settings closed for a sign-in's page.
    private var leftSettings = false

    func cancel(_ ai: AIProvider) {
        tasks[ai]?.cancel()
        processes[ai]?.terminate()
        jobs[ai] = nil
    }

    /// Closes a failure.
    func dismiss(_ ai: AIProvider) { if jobs[ai]?.failure != nil { jobs[ai] = nil } }

    func copyDetails(_ ai: AIProvider) {
        NSPasteboard.copy(logs[ai] ?? "")
    }

    /// The page to sign in on, out of what an app prints.
    nonisolated static func signInPage(in text: String) -> URL? {
        let words = text.split(whereSeparator: \.isWhitespace)
        #if DEBUG
        if FirstRunCopy.standIns { return words.first { $0.hasSuffix("/stand-in") }.flatMap { URL(string: String($0)) } }
        #endif
        return words.first { $0.hasPrefix("https://") }.flatMap { URL(string: String($0)) }
    }

    // MARK: Running and downloading

    private struct Problem: Error { let message: String; init(_ m: String) { message = m } }

    /// Runs a program to its end, its output kept for Copy Details. A sign-in's page address is picked
    /// out of what it prints.
    private func run(_ program: String, _ arguments: [String], for ai: AIProvider, path extra: [String] = [],
                     signingIn: Bool = false) async throws {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        let folders = extra + [Self.bin.path, URL(fileURLWithPath: program).deletingLastPathComponent().path,
                               "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        env["PATH"] = (folders + (env["PATH"].map { [$0] } ?? [])).joined(separator: ":")
        env["NO_COLOR"] = "1"
        env["CI"] = signingIn ? nil : "1" // installers don't stop to ask
        env["BROWSER"] = ClaudeAccount.browserCommand
        process.environment = env
        process.standardOutput = out
        process.standardError = out
        process.standardInput = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            let text = String(decoding: data, as: UTF8.self)
            let page = Self.signInPage(in: text)
            Task { @MainActor in
                let setup = AISetup.shared
                setup.logs[ai, default: ""] += text
                if signingIn, let page, setup.jobs[ai]?.page == nil {
                    setup.jobs[ai]?.page = page
                    // Its page opens in Shannon, under Settings.
                    if ai == .antigravity, SettingsPanel.shared.openWindowID != nil { setup.leftSettings = true; SettingsPanel.shared.close() }
                    setup.jobs[ai]?.step = "Finish signing in on \(ai.maker)’s page, then come back."
                }
            }
        }
        processes[ai] = process
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { ended in
                    if ended.terminationReason == .exit, ended.terminationStatus == 0 { done.resume() }
                    else { done.resume(throwing: Problem("Exited with status \(ended.terminationStatus).")) }
                }
                do { try process.run() } catch { process.terminationHandler = nil; done.resume(throwing: error) }
            }
        } onCancel: {
            process.terminate()
        }
        processes[ai] = nil
        try Task.checkCancellation()
    }

    /// Downloads to a temporary file, telling the row how far along it is.
    private func download(_ url: URL, for ai: AIProvider) async throws -> URL {
        let downloader = Downloader { fraction in
            Task { @MainActor in AISetup.shared.jobs[ai]?.fraction = fraction }
        }
        return try await withTaskCancellationHandler {
            try await downloader.fetch(url)
        } onCancel: {
            downloader.cancel()
        }
    }
}

/// One download, with how much of it has come.
private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let report: @Sendable (Double) -> Void
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var done: CheckedContinuation<URL, Error>?
    private let lock = NSLock()

    init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }

    func fetch(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock { done = continuation }
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            self.session = session
            task = session.downloadTask(with: url)
            task?.resume()
        }
    }

    func cancel() { task?.cancel() }

    private func finish(_ result: Result<URL, Error>) {
        let continuation = lock.withLock { () -> CheckedContinuation<URL, Error>? in defer { done = nil }; return done }
        continuation?.resume(with: result)
        session?.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                    totalBytesWritten written: Int64, totalBytesExpectedToWrite total: Int64) {
        guard total > 0 else { return }
        report(Double(written) / Double(total))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, status >= 400 {
            return finish(.failure(NSError(domain: "Shannon", code: status, userInfo: [NSLocalizedDescriptionKey: "the download failed (\(status))"])))
        }
        // The file is gone once this returns: kept elsewhere first.
        let kept = FileManager.default.temporaryDirectory.appending(path: "shannon-\(UUID().uuidString)-\(downloadTask.originalRequest?.url?.lastPathComponent ?? "download")")
        do { try FileManager.default.moveItem(at: location, to: kept); finish(.success(kept)) } catch { finish(.failure(error)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }
}
