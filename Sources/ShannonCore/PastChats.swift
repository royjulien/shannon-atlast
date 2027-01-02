import CryptoKit
import Foundation
import SQLite3

/// A conversation kept on this Mac by one of the AIs' apps, whether or not a chat shows it now.
public struct PastChat: Identifiable, Hashable, Sendable {
    public var ai: AIProvider
    public var session: String
    public var title: String
    /// Where it was started: its app only finds it from there.
    public var folder: String
    public var last: Date

    public var id: String { ai.rawValue + "/" + session }

    public init(ai: AIProvider, session: String, title: String, folder: String, last: Date) {
        self.ai = ai; self.session = session; self.title = title; self.folder = folder; self.last = last
    }

    /// To open it again. `launch`: the command its app starts with, for the others than Claude.
    public func reference(launch: String?) -> AgentSessionRef {
        var ref = AgentSessionRef(sessionID: session, title: title, arguments: ai == .claude ? ["claude"] : [], cwd: folder)
        if ai != .claude { ref.ai = ai; ref.launch = launch }
        return ref
    }
}

/// Finds them in the folders each app keeps them in. Only the start and the end of a file are read (they can be
/// hundreds of MB), and again only when it changed.
public struct PastChatIndex: Sendable {
    struct Entry: Sendable { var size: UInt64; var modified: Date; var chat: PastChat? }
    private var entries: [String: Entry] = [:]
    static let head = 512 * 1024, tail: UInt64 = 128 * 1024

    public init() {}

    /// Every conversation, the last used first. `home` has `.codex`, `.grok` and `.gemini`; `claude` is Claude Code's
    /// `projects`. `folders`: those you use, as Gemini may only say a folder's fingerprint. `titles`: Claude chats'
    /// names known from elsewhere, by session.
    public mutating func refresh(home: URL, claude: URL, folders: [String] = [], titles: [String: String] = [:]) -> [PastChat] {
        var seen: [String: Entry] = [:]
        let names = Self.codexNames(home)
        func look(_ file: URL, _ read: (URL, Date) -> PastChat?) {
            guard let about = try? FileManager.default.attributesOfItem(atPath: file.path),
                  let size = (about[.size] as? NSNumber)?.uint64Value, size > 0, let modified = about[.modificationDate] as? Date else { return }
            if let known = entries[file.path], known.size == size, known.modified == modified { seen[file.path] = known; return }
            seen[file.path] = Entry(size: size, modified: modified, chat: read(file, modified))
        }
        for file in Self.files(home: home, claude: claude, folders: folders) {
            look(file.url) { url, date in
                if file.ai == .claude { return Self.claude(url, date) }
                var chat = Self.other(file.ai, url, date, folder: file.folder)
                if file.ai == .antigravity, let id = Self.antigravityID(of: url) { chat?.session = id }
                if file.ai == .grok { chat?.session = url.deletingLastPathComponent().lastPathComponent }
                return chat
            }
        }
        entries = seen
        var best: [String: PastChat] = [:]
        for entry in seen.values {
            guard var chat = entry.chat else { continue }
            if chat.ai == .openai, let name = names[chat.session] { chat.title = name }
            if chat.ai == .claude, chat.title.isEmpty { chat.title = titles[chat.session] ?? "" }
            chat.title = Self.short(chat.title)
            guard !chat.title.isEmpty else { continue }
            if let other = best[chat.id], other.last >= chat.last { continue }
            best[chat.id] = chat
        }
        return best.values.sorted { ($0.last, $0.id) > ($1.last, $1.id) }
    }

    // MARK: The files

    /// A conversation's file, and its folder when the file itself doesn't say it.
    struct ChatFile: Sendable { var url: URL; var ai: AIProvider; var folder: String? }

    /// Where each app keeps its conversations.
    static func files(home: URL, claude: URL, folders: [String]) -> [ChatFile] {
        var files = children(claude).flatMap(children).filter { $0.pathExtension == "jsonl" }.map { ChatFile(url: $0, ai: .claude) }
        files += ["sessions", "archived_sessions"].flatMap { under(home.appending(path: ".codex/" + $0)) }.filter { file in
            let name = file.lastPathComponent
            return name.hasPrefix("rollout-") && (name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl" + PackedFile.suffix))
        }.map { ChatFile(url: $0, ai: .openai) }
        for group in children(home.appending(path: ".grok/sessions")) {
            let folder = group.lastPathComponent.removingPercentEncoding
            files += children(group).map { ChatFile(url: $0.appending(path: "updates.jsonl"), ai: .grok, folder: folder) }
        }
        files += antigravityFolders(home).map { ChatFile(url: antigravityFile($0.key, home: home), ai: .antigravity, folder: $0.value) }
        let prints = Dictionary(folders.map { (fingerprint($0), $0) }, uniquingKeysWith: { a, _ in a })
        for project in children(home.appending(path: ".gemini/tmp")) {
            let said = try? String(contentsOf: project.appending(path: ".project_root"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let folder = said ?? prints[project.lastPathComponent] else { continue }
            files += children(project.appending(path: "chats")).filter { $0.lastPathComponent.hasPrefix("session-") }.map { ChatFile(url: $0, ai: .google, folder: folder) }
        }
        return files
    }

    // MARK: Antigravity's

    private static let antigravityHome = ".gemini/antigravity-cli"

    /// Where it writes down what's said in a conversation.
    public static func antigravityFile(_ id: String, home: URL) -> URL { home.appending(path: "\(antigravityHome)/brain/\(id)/.system_generated/logs/transcript_full.jsonl") }

    /// The conversation such a file is of: its folder's name.
    public static func antigravityID(of file: URL) -> String? {
        let parts = file.pathComponents
        guard file.lastPathComponent == "transcript_full.jsonl", parts.count >= 5, parts[parts.count - 5] == "brain" else { return nil }
        return parts[parts.count - 4]
    }

    /// Each conversation's folder, which only its list of them says. Not those of its agents.
    static func antigravityFolders(_ home: URL) -> [String: String] {
        var db: OpaquePointer?, statement: OpaquePointer?, found: [String: String] = [:]
        let path = home.appending(path: "\(antigravityHome)/conversation_summaries.db").path
        guard FileManager.default.fileExists(atPath: path) else { return [:] }
        defer { sqlite3_finalize(statement); sqlite3_close(db) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [:] }
        sqlite3_busy_timeout(db, 300)
        let sql = "SELECT conversation_id, workspace_uris FROM conversation_summaries WHERE coalesce(parent_conversation_id, '') = ''"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [:] }
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = sqlite3_column_text(statement, 0).map({ String(cString: $0) }), let uris = sqlite3_column_text(statement, 1).map({ String(cString: $0) }),
                  let folder = antigravityFolder(uris) else { continue }
            found[id] = folder
        }
        return found
    }

    /// The first of its folders, however they're listed: `["file:///work/shop"]`.
    static func antigravityFolder(_ uris: String) -> String? {
        guard let m = uris.firstMatch(of: /file:\/\/(\/[^"\n,\]]*)/) else { return nil }
        let path = String(m.1)
        return path.removingPercentEncoding ?? path
    }

    // MARK: One file

    /// Nil for one nobody would look for: a helper's, one a program started, one where nothing was said.
    static func claude(_ file: URL, _ modified: Date) -> PastChat? {
        var folder: String?, said: String?, named: String?, given: String?, helper = false
        func read(_ line: [String: Any]) {
            switch line["type"] as? String {
            case "custom-title": given = line["customTitle"] as? String ?? given
            case "ai-title": named = line["aiTitle"] as? String ?? named
            case "user":
                if folder == nil { folder = line["cwd"] as? String }
                if (line["entrypoint"] as? String)?.hasPrefix("sdk") == true || line["isSidechain"] as? Bool == true { helper = true }
                guard said == nil, line["isMeta"] as? Bool != true, line["toolUseResult"] == nil else { return }
                let content = (line["message"] as? [String: Any])?["content"]
                let text = content as? String ?? (content as? [[String: Any]])?.lazy.compactMap { $0["text"] as? String }.first ?? ""
                // `<command-name>` and the like: Claude Code's own words, not yours.
                if !text.isEmpty, !text.hasPrefix("<") { said = text }
            default: break
            }
        }
        lines(startOf: file).forEach(read)
        lines(endOf: file).forEach(read)
        guard !helper, let folder, said != nil || given != nil || named != nil else { return nil }
        return PastChat(ai: .claude, session: file.deletingPathExtension().lastPathComponent, title: given ?? named ?? said ?? "", folder: folder, last: modified)
    }

    static func other(_ ai: AIProvider, _ file: URL, _ modified: Date, folder: String?) -> PastChat? {
        var mirror = AIMirror(ai: ai), said: String?
        func take(_ lines: [String]) {
            for line in lines where said == nil {
                guard let text = TranscriptLine.object(line).flatMap(AIMirror.written), !text.isEmpty else { continue }
                said = ChatLink.read(Conversation.withoutImageMarkers(text)).text
            }
        }
        if file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file) else { return nil }
            take(mirror.gemini(data))
        } else {
            for line in rawLines(startOf: file) where said == nil {
                if ai == .openai, mirror.sessionID == nil, let first = TranscriptLine.object(String(decoding: line, as: UTF8.self)),
                   let about = first["payload"] as? [String: Any], about["source"] is [String: Any] { return nil } // a helper another chat started
                take(line.withUnsafeBytes { mirror.lines(from: $0) })
            }
        }
        guard let session = mirror.sessionID ?? (ai == .antigravity ? antigravityID(of: file) : nil) ?? (ai == .grok ? file.deletingLastPathComponent().lastPathComponent : nil),
              let folder = folder ?? mirror.cwd, let said else { return nil }
        return PastChat(ai: ai, session: session, title: said, folder: folder, last: modified)
    }

    /// The names ChatGPT gave its chats: the last one said for each.
    static func codexNames(_ home: URL) -> [String: String] {
        guard let text = try? String(contentsOf: home.appending(path: ".codex/session_index.jsonl"), encoding: .utf8) else { return [:] }
        var names: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let line = TranscriptLine.object(String(line)), let id = line["id"] as? String, let name = line["thread_name"] as? String, !name.isEmpty else { continue }
            names[id] = name
        }
        return names
    }

    // MARK: Reading

    static func short(_ title: String) -> String {
        let line = title.split(whereSeparator: \.isWhitespace).prefix(40).joined(separator: " ")
        return line.count > 80 ? line.prefix(80).trimmingCharacters(in: .whitespaces) + "…" : line
    }

    static func fingerprint(_ folder: String) -> String { SHA256.hash(data: Data(folder.utf8)).map { String(format: "%02x", $0) }.joined() }

    static func children(_ folder: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }
    private static func under(_ folder: URL) -> [URL] { FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [] }

    private struct Enough: Error {}

    /// The whole lines in its first part.
    private static func rawLines(startOf file: URL) -> [Data] {
        var data = Data()
        if PackedFile.isPacked(file) {
            try? PackedFile.read(file) { piece in if data.count < head { data.append(piece) } else { throw Enough() } }
        } else if let handle = try? FileHandle(forReadingFrom: file) {
            data = (try? handle.read(upToCount: head)) ?? Data()
            try? handle.close()
        }
        var parts = data.split(separator: 10, omittingEmptySubsequences: true).map { Data($0) }
        if data.count >= head, data.last != 10 { parts = parts.dropLast() }
        return parts
    }

    private static func lines(startOf file: URL) -> [[String: Any]] { rawLines(startOf: file).compactMap { TranscriptLine.object(String(decoding: $0, as: UTF8.self)) } }

    /// The names in its last part: Claude Code says them again as it goes.
    private static func lines(endOf file: URL) -> [[String: Any]] {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd(), end > UInt64(head) else { return [] }
        try? handle.seek(toOffset: end - tail)
        let text = String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
        return text.split(separator: "\n").dropFirst().filter { $0.contains("-title\"") && $0.utf8.count < 4096 }.compactMap { TranscriptLine.object(String($0)) }
    }
}
