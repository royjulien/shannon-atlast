import Foundation
import ShannonCore

/// Where Claude Code keeps its files: `~/.claude`, or the folder `CLAUDE_CONFIG_DIR` names.
enum ClaudeHome {
    private static let named = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : URL(filePath: $0, directoryHint: .isDirectory) }

    static let folder = named ?? .homeDirectory.appending(path: ".claude", directoryHint: .isDirectory)
    /// What it knows of your projects. Beside its folder, or in it when that's another one.
    static let state = (named ?? .homeDirectory).appending(path: ".claude.json")

    // MARK: The Claudes that run

    private static func file(of claude: MacProcess) -> URL { folder.appending(path: "sessions/\(claude.pid).json") }

    /// What a running Claude says of itself; nil when it isn't one. A file left by another, whose number this process
    /// has now, says another number in it.
    static func record(of claude: MacProcess) -> ClaudeSessionRecord? {
        let record = (try? Data(contentsOf: file(of: claude))).flatMap { try? JSONDecoder().decode(ClaudeSessionRecord.self, from: $0) }
        return record?.pid == claude.pid ? record : nil
    }

    /// The Claude in a group: the one that leads it, or one it started, as in `zsh -c 'claude; exec bash'`, which is how
    /// a tmux pane often does. The leader when there's none.
    static func claude(in leader: MacProcess) -> MacProcess {
        func isClaude(_ one: MacProcess) -> Bool { access(file(of: one).path, F_OK) == 0 }
        if isClaude(leader) { return leader }
        return leader.children.first { getpgid($0.pid) == leader.pid && isClaude($0) } ?? leader
    }

    // MARK: Its chats

    /// The file of a chat, by its id. Each folder Claude worked in has one for its chats, named like it with a dash for
    /// all but letters and digits; when it isn't in that one, any of them can have it.
    static func chat(_ id: String, folder worked: String?) -> URL? {
        let projects = folder.appending(path: "projects", directoryHint: .isDirectory)
        func chat(in name: String) -> URL? {
            let file = projects.appending(path: name).appending(path: id + ".jsonl")
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
        if let worked, let found = chat(in: String(worked.map { $0.isLetter || $0.isNumber ? $0 : "-" })) { return found }
        let all = (try? FileManager.default.contentsOfDirectory(atPath: projects.path)) ?? []
        return all.lazy.compactMap(chat).first
    }

    // MARK: Its models

    /// The models Claude Code offers this account, as it last fetched them (one file per account).
    static func modelCatalog() -> Data? {
        func changed(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let files = try? FileManager.default.contentsOfDirectory(at: folder.appending(path: "cache/model-catalog"), includingPropertiesForKeys: [.contentModificationDateKey])
        return files?.filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".badges.json") }
            .max { changed($0) < changed($1) }
            .flatMap { try? Data(contentsOf: $0) }
    }
}
