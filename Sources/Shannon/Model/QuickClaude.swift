import Foundation
import ShannonCore

/// One short question to Haiku through your own `claude`, on its own: no tools, no session kept, none of your
/// settings. Off the main thread.
enum QuickClaude {
    /// The `claude` command line tool, where its installers put it.
    static let path: String? = {
        #if DEBUG
        // A test copy told of a stand-in never starts the real one.
        if let fake = ProcessInfo.processInfo.environment["SHANNON_CLAUDE"] { return fake }
        #endif
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin/claude", home + "/.claude/local/claude", home + "/.npm-global/bin/claude",
                home + "/.bun/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    /// The answer, in the shape `schema` asks for; `input` is what it's about, given on standard input.
    static func ask(_ question: String, schema: String, input: String? = nil) -> [String: Any]? {
        guard let path else { return nil }
        guard let answer = Shell.run(path, ["-p", "--model", "haiku", "--no-session-persistence", "--tools", "",
                                            "--strict-mcp-config", "--setting-sources", "", "--output-format", "json",
                                            "--json-schema", schema, question],
                                     timeout: .infinity, in: FileManager.default.temporaryDirectory.path, input: input),
              let root = try? JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any],
              (root["is_error"] as? Bool) != true else { return nil }
        return root["structured_output"] as? [String: Any]
    }
}
