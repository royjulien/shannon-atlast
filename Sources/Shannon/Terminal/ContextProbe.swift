import Foundation
import ShannonCore

/// What fills a folder's context before any conversation (memory files, skills, MCP
/// servers' instructions and tools), from `claude -p /context`: a local command, so it
/// costs nothing, and `--no-session-persistence` leaves no session behind. Asked at most
/// every 10 minutes per folder; it takes a few seconds while Claude's MCP servers start.
@MainActor @Observable final class ContextProbe {
    static let shared = ContextProbe()

    private(set) var reports: [String: ContextReport] = [:]
    @ObservationIgnored private var asked: [String: Date] = [:]

    func refresh(_ folder: String, force: Bool = false) {
        if !force, let last = asked[folder], Date().timeIntervalSince(last) < 600 { return }
        asked[folder] = Date()
        guard let claude = Self.claudePath else { return }
        DispatchQueue.global(qos: .utility).async {
            var env = ProcessInfo.processInfo.environment
            // A GUI app's PATH misses where MCP servers' tools (npx, uvx) live.
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            env["PATH"] = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
            let out = Shell.run(claude, ["-p", "--no-session-persistence", "--output-format", "json", "/context"],
                                timeout: 45, in: folder, environment: env)
            let result = out.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }?["result"] as? String
            let report = result.flatMap(ContextReport.parse)
            DispatchQueue.main.async {
                if let report { self.reports[folder] = report }
            }
        }
    }

    /// Claude's installer puts it in ~/.local/bin; Homebrew and npm elsewhere.
    static let claudePath: String? = {
        #if DEBUG
        // A test copy told of a stand-in never starts the real one.
        if let fake = ProcessInfo.processInfo.environment["SHANNON_CLAUDE"] { return fake }
        #endif
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }()
}
