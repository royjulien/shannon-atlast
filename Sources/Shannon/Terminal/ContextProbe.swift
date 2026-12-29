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

    func refresh(_ folder: String) {
        if let last = asked[folder], Date().timeIntervalSince(last) < 600 { return }
        guard let claude = QuickClaude.path else { return }
        asked[folder] = Date()
        DispatchQueue.global(qos: .utility).async {
            // Asked this way Claude takes the folder as trusted: only once you said it is. Until then, it's looked up again.
            // Your home folder is yours, and Claude never keeps a yes for it.
            guard folder == NSHomeDirectory() || (try? Data(contentsOf: ClaudeWatcher.claudeJSON)).map({ ClaudeUsage.isTrusted(claudeJSON: $0, folder: folder) }) == true else {
                return DispatchQueue.main.async { self.asked[folder] = nil }
            }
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
}
