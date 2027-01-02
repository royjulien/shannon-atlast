import Foundation

/// What a chat's file says about the chat itself: its names, what you asked last, its pull request, its folder.
/// Each can come again, and then the later one counts.
public struct ClaudeTranscriptState: Equatable, Sendable, TranscriptReader {
    /// The name you gave it (/rename), Claude's own for it, and the one of the agent it runs as.
    public var customTitle, aiTitle, agentName: String?
    public var lastPrompt: String?
    public var prNumber, prURL: String?
    /// The folder Claude works in by now: it can have gone to another than it was started in (a copy of the project,
    /// a git worktree), which its session file doesn't say.
    public var folder: String?

    public init() {}

    /// The folder the last of these lines was written in; nil when none says. Text that quotes such a line has its
    /// quotes escaped, and isn't one.
    static func folder(in bytes: UnsafeRawBufferPointer) -> String? {
        let key = Array("\"cwd\":\"".utf8)
        var end = bytes.count, tries = 0
        while end > 0, tries < 40 {
            let line = line(around: end - 1, in: bytes), text = UnsafeRawBufferPointer(rebasing: bytes[line])
            if TranscriptLine.find(key, in: text) != nil {
                tries += 1
                // Cut off at either end, it doesn't parse. An agent's own folder isn't the chat's.
                var state = ClaudeTranscriptState()
                if let object = TranscriptLine.object(text) { state.noteFolder(object) }
                if let folder = state.folder { return folder }
            }
            end = line.lowerBound - 1
        }
        return nil
    }

    private mutating func noteFolder(_ line: [String: Any]) {
        if line["isSidechain"] as? Bool != true, let cwd = line["cwd"] as? String, cwd.hasPrefix("/") { folder = cwd }
    }

    private static func line(around at: Int, in bytes: UnsafeRawBufferPointer) -> Range<Int> {
        let newline = UInt8(ascii: "\n")
        return (bytes[..<at].lastIndex(of: newline).map { $0 + 1 } ?? 0)..<(TranscriptLine.find(newline, in: bytes, from: at) ?? bytes.count)
    }

    public static let words = ["\"custom-title\"", "\"ai-title\"", "\"agent-name\"", "\"last-prompt\"", "\"pr-link\""].map { Array($0.utf8) }

    public var hasTitle: Bool { customTitle != nil || aiTitle != nil || agentName != nil }

    /// What the lines of a piece of transcript say, reading only the lines that carry one of the words: they're
    /// found in the raw bytes first. Decoding every line to look took 26 s on a 190 MB transcript whose title was
    /// far back. `cutFirst`: the piece starts mid-line, so its first line is left out.
    public static func reading(_ data: Data, cutFirst: Bool) -> ClaudeTranscriptState {
        data.withUnsafeBytes { bytes in
            var state = ClaudeTranscriptState()
            var lines: [Int: Int] = [:] // start: end
            for word in words {
                var from = 0
                while let hit = TranscriptLine.find(word, in: bytes, from: from) {
                    let line = line(around: hit, in: bytes)
                    if !(cutFirst && line.lowerBound == 0) { lines[line.lowerBound] = line.upperBound }
                    from = line.upperBound + 1
                }
            }
            for (start, end) in lines.sorted(by: { $0.key < $1.key }) { state.ingest(line: UnsafeRawBufferPointer(rebasing: bytes[start..<end])) }
            state.folder = folder(in: bytes)
            return state
        }
    }

    /// What a chat's file says by now, and how long it is. Its titles repeat, but can be hundreds of MB back: they're
    /// looked for near its end, then in all of it.
    public static func latest(in path: String) -> (state: ClaudeTranscriptState, size: UInt64) {
        guard let size = LineTail.size(of: path), let file = FileHandle(forReadingAtPath: path) else { return (ClaudeTranscriptState(), 0) }
        defer { try? file.close() }
        var state = ClaudeTranscriptState()
        for length: UInt64 in [512 * 1024, 8 * 1024 * 1024] {
            let start = size > length ? size - length : 0
            try? file.seek(toOffset: start)
            state = reading((try? file.read(upToCount: Int(size - start))) ?? Data(), cutFirst: start > 0)
            if state.hasTitle || start == 0 { return (state, size) }
        }
        var all = ClaudeTranscriptState(), tail = LineTail()
        tail.read(path, to: size) { line, _ in all.ingest(line: line) }
        tail.readRest { all.ingest(line: $0) }
        all.folder = state.folder ?? all.folder
        return (all, size)
    }

    public mutating func ingest(_ line: [String: Any]) {
        noteFolder(line)
        func said(_ key: String) -> String? {
            let value = line[key] as? String ?? (line[key] as? Int).map { "\($0)" }
            return value.map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(["\""])) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        func keep(_ value: String?, _ field: WritableKeyPath<Self, String?>) { if let value { self[keyPath: field] = value } }
        switch line["type"] as? String {
        case "custom-title": customTitle = said("customTitle") // emptied, it's gone
        case "ai-title": keep(said("aiTitle"), \.aiTitle)
        case "agent-name": keep(said("agentName"), \.agentName)
        case "last-prompt": keep(said("lastPrompt").map(Conversation.withoutImageMarkers), \.lastPrompt)
        case "pr-link":
            keep(said("prUrl"), \.prURL)
            keep(said("prNumber"), \.prNumber)
        default: break
        }
    }

    /// Its names, the best one first.
    var titles: [String] { [customTitle, aiTitle, agentName].compactMap { $0 } }
}
