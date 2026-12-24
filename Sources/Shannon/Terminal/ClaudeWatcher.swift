import Foundation
import ShannonCore

/// Follows the Claude Code session whose process group is in the foreground of
/// a tab's pty. Polled by TerminalSession (≈1s); all reads are small:
/// the session JSON is tiny, and the transcript is tailed from a byte offset.
@MainActor
final class ClaudeWatcher {
    static let claudeDir: URL = {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
    }()

    private(set) var pid: pid_t = 0
    /// argv of the Claude process, captured once per pid (for resuming with the same flags).
    private(set) var arguments: [String] = []
    private var record: ClaudeSessionRecord?
    private var transcriptURL: URL?
    private var transcriptOffset: UInt64 = 0
    private var partialLine = Data()
    private var transcript = ClaudeTranscriptState()
    /// Token totals. Nil until the one-time background scan of the transcript so far
    /// finishes; lines tailed meanwhile wait in `pendingUsageLines`.
    private var usage: ClaudeUsage?
    private var pendingUsageLines: [String] = []
    private var scanGeneration = 0
    /// Its titles are being looked for in the background: nothing is tailed meanwhile.
    private var catchingUp = false
    /// Hints about the window from `~/.claude.json` and Claude's model catalog, per model;
    /// read at most once a minute.
    private var lastUsedWindow: (model: String, window: Int?, catalog: Int?, read: Date)?
    private var lastLookup = Date.distantPast

    /// Returns the snapshot for the foreground process group, or nil when it is not Claude.
    /// `titleNeedsRecord`: the title alone doesn't prove Claude is running (tmux keeps a
    /// pane's title after its program exits).
    func update(foregroundPGID: pid_t?, terminalTitle: String?, titleNeedsRecord: Bool = false) -> AgentSnapshot? {
        guard let pgid = foregroundPGID else { reset(); return nil }
        let claudePID = Self.claudeProcess(inGroup: pgid)
        if claudePID != pid { reset(); pid = claudePID; arguments = ProcessInspector.arguments(of: claudePID) ?? [] }

        record = readRecord(pid: claudePID)
        let osc = titleNeedsRecord && record == nil ? nil : terminalTitle.flatMap(ClaudeTitle.parse)
        guard record != nil || osc != nil else { return nil }

        if let rec = record {
            if transcriptURL == nil || !(transcriptURL!.lastPathComponent.hasPrefix(rec.sessionId)) {
                // Session changed (/clear, /resume) or transcript not created yet (before the first prompt).
                if Date().timeIntervalSince(lastLookup) > 3 || (transcriptURL != nil && !carriesOn) {
                    lastLookup = Date()
                    if let own = Self.transcript(rec.sessionId, cwd: rec.cwd) {
                        ownSeen = true; carriesOn = false
                        attachTranscript(own)
                    } else if !ownSeen, let earlier = resumedTranscript(cwd: rec.cwd) {
                        // Resumed under a new id (--fork-session): its own file comes with your first message;
                        // until then the conversation it carries on is there to read.
                        carriesOn = true
                        if transcriptURL != earlier { attachTranscript(earlier) }
                    } else {
                        carriesOn = false
                        attachTranscript(nil)
                    }
                }
            } else {
                tailTranscript()
            }
        }
        var snap = AgentSnapshot.make(record: record, transcript: transcriptURL == nil ? nil : transcript,
                                  terminalTitle: osc,
                                  // No transcript yet (before the first prompt): nothing to count, not "loading".
                                  usage: transcriptURL == nil ? ClaudeUsage() : usageWithHints(),
                                  arguments: arguments)
        snap?.transcriptPath = transcriptURL?.path
        let resumed = snap?.resumed == true
        snap?.readingBack = transcriptURL == nil && !ownSeen && resumed
            && Date().timeIntervalSince(record?.startDate ?? .distantPast) < 15
        return snap
    }

    /// Claude asking something before its chat starts (trust this folder, resume a long chat from a summary):
    /// it has no session file yet, only its screen. Chat shows the question under the conversation it's about.
    func asking(cwd: String?) -> AgentSnapshot? {
        guard pid > 0 else { return nil }
        if transcriptURL == nil, Date().timeIntervalSince(lastLookup) > 3 {
            lastLookup = Date()
            if let earlier = resumedTranscript(cwd: cwd) { carriesOn = true; attachTranscript(earlier) }
        }
        var snap = AgentSnapshot.make(record: nil, transcript: transcriptURL == nil ? nil : transcript, terminalTitle: (.waiting, ""),
                                      usage: ClaudeUsage(), arguments: arguments)
        snap?.sessionID = AISessionMatch.resumed(.claude, arguments: arguments)
        snap?.cwd = cwd
        snap?.transcriptPath = transcriptURL?.path
        return snap
    }

    /// It has had a conversation file of its own since it started; until then, `transcriptURL` may be the
    /// one it carries on.
    private var ownSeen = false
    private var carriesOn = false

    private func resumedTranscript(cwd: String?) -> URL? {
        AISessionMatch.resumed(.claude, arguments: arguments).flatMap { Self.transcript($0, cwd: cwd) }
    }

    private func reset() {
        pid = 0; arguments = []; record = nil; transcriptURL = nil; transcriptOffset = 0
        partialLine = Data(); transcript = ClaudeTranscriptState()
        usage = nil; pendingUsageLines = []; scanGeneration += 1; lastUsedWindow = nil; catchingUp = false
        ownSeen = false; carriesOn = false; lastLookup = .distantPast
    }

    private func readRecord(pid: pid_t) -> ClaudeSessionRecord? { Self.sessionRecord(pid: pid) }

    /// The Claude process of a foreground group: usually its leader, but a wrapper
    /// (`zsh -c 'claude …; exec bash'`, as tmux panes often run) leads the group with
    /// Claude as its child.
    static func claudeProcess(inGroup pgid: pid_t) -> pid_t {
        let sessions = claudeDir.appendingPathComponent("sessions")
        func hasRecord(_ p: pid_t) -> Bool { FileManager.default.fileExists(atPath: sessions.appendingPathComponent("\(p).json").path) }
        if hasRecord(pgid) { return pgid }
        return ProcessInspector.children(of: pgid).first { getpgid($0) == pgid && hasRecord($0) } ?? pgid
    }

    /// `~/.claude/sessions/<pid>.json`, if that pid is a live Claude Code session.
    static func sessionRecord(pid: pid_t) -> ClaudeSessionRecord? {
        let url = Self.claudeDir.appendingPathComponent("sessions/\(pid).json")
        guard let data = try? Data(contentsOf: url),
              let rec = try? JSONDecoder().decode(ClaudeSessionRecord.self, from: data),
              rec.pid == pid else { return nil }
        return rec
    }

    // MARK: - Transcript

    /// The file of a conversation, by its id.
    private static func transcript(_ sessionID: String, cwd: String?) -> URL? {
        let projects = claudeDir.appendingPathComponent("projects", isDirectory: true)
        let file = "\(sessionID).jsonl"
        let fm = FileManager.default
        // Fast path: Claude's directory naming replaces every non-alphanumeric char with "-".
        if let cwd {
            let encoded = String(cwd.map { $0.isLetter || $0.isNumber ? $0 : "-" })
            let url = projects.appendingPathComponent(encoded).appendingPathComponent(file)
            if fm.fileExists(atPath: url.path) { return url }
        }
        return ((try? fm.contentsOfDirectory(atPath: projects.path)) ?? []).lazy
            .map { projects.appendingPathComponent($0).appendingPathComponent(file) }
            .first { fm.fileExists(atPath: $0.path) }
    }

    private func attachTranscript(_ url: URL?) {
        transcriptURL = nil; transcriptOffset = 0; partialLine = Data(); transcript = ClaudeTranscriptState()
        usage = nil; pendingUsageLines = []; scanGeneration += 1; catchingUp = false
        guard let url else { return }
        transcriptURL = url
        // Titles can be megabytes back in a transcript of hundreds: looked for in the background, and tailing
        // waits until then (the app froze while a long session's tab opened).
        catchingUp = true
        let generation = scanGeneration
        Task.detached(priority: .userInitiated) {
            let (found, size) = Self.titles(in: url)
            await MainActor.run { [weak self] in
                guard let self, generation == self.scanGeneration else { return }
                self.catchingUp = false
                self.transcript = found
                self.transcriptOffset = size
                self.scanUsage(url, upTo: size)
            }
        }
    }

    /// Totals need the whole transcript (it can be tens of MB), so it's read once in
    /// the background; tailing picks up from `offset`.
    private func scanUsage(_ url: URL, upTo offset: UInt64) {
        let generation = scanGeneration
        let processStart = record?.startDate
        Task {
            let scanned = await TranscriptScanner.shared.usage(of: url, upTo: offset, processStart: processStart)
            guard generation == scanGeneration else { return } // session changed meanwhile
            var u = scanned
            pendingUsageLines.forEach { u.ingest(line: $0) } // the message-id set drops repeats
            pendingUsageLines = []
            usage = u
        }
    }

    private func usageWithHints() -> ClaudeUsage? {
        guard var u = usage else { return nil }
        if u.declaredWindow == nil || u.declaredWindowIsGuess, let model = u.model, let folder = record?.cwd {
            if lastUsedWindow?.model != model || Date().timeIntervalSince(lastUsedWindow!.read) > 60 {
                let json = try? Data(contentsOf: Self.claudeJSON)
                lastUsedWindow = (model, json.flatMap { ClaudeUsage.lastUsedWindow(claudeJSON: $0, folder: folder, model: model) },
                                  Self.modelCatalog().flatMap { ClaudeUsage.catalogWindow(catalogJSON: $0, model: model) }, Date())
            }
            u.lastUsedWindow = lastUsedWindow?.window
            u.catalogWindow = lastUsedWindow?.catalog
        }
        return u
    }

    /// Claude Code's state file: `$CLAUDE_CONFIG_DIR/.claude.json`, else `~/.claude.json`.
    private static var claudeJSON: URL {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir).appendingPathComponent(".claude.json")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    }

    /// The models Claude Code offers this account, as it last fetched them (one file per account).
    static func modelCatalog() -> Data? {
        let folder = claudeDir.appendingPathComponent("cache/model-catalog", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        return files.filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".badges.json") }
            .max { modified($0) < modified($1) }
            .flatMap { try? Data(contentsOf: $0) }
    }

    private func ingest(_ line: String) {
        transcript.ingest(line: line)
        if usage != nil { usage!.ingest(line: line) } else { pendingUsageLines.append(line) }
    }

    /// Titles repeat through the file, but can be megabytes apart: reads growing windows from the end until
    /// one turns up. Returns what it found and where tailing starts (the end).
    nonisolated static func titles(in url: URL) -> (ClaudeTranscriptState, UInt64) {
        guard let h = try? FileHandle(forReadingFrom: url) else { return (ClaudeTranscriptState(), 0) }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        var window: UInt64 = 512 * 1024
        while true {
            let start = size > window ? size - window : 0
            try? h.seek(toOffset: start)
            let data = (try? h.read(upToCount: Int(size - start))) ?? Data()
            let state = ClaudeTranscriptState.reading(data, cutFirst: start > 0)
            if state.hasTitle || start == 0 { return (state, size) }
            window *= 4
        }
    }

    private func tailTranscript() {
        guard !catchingUp, let url = transcriptURL, let h = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        guard size > transcriptOffset else {
            if size < transcriptOffset { transcriptOffset = 0 } // truncated/rewritten
            return
        }
        try? h.seek(toOffset: transcriptOffset)
        let data = (try? h.read(upToCount: Int(min(size - transcriptOffset, 8 * 1024 * 1024)))) ?? Data()
        transcriptOffset += UInt64(data.count)
        var buffer = partialLine + data
        if let lastNewline = buffer.lastIndex(of: UInt8(ascii: "\n")) {
            partialLine = buffer[(lastNewline + 1)...]
            buffer = buffer[..<lastNewline]
        } else {
            partialLine = buffer
            return
        }
        if let folder = ClaudeTranscriptState.folder(in: buffer, known: transcript.folder) { transcript.folder = folder }
        for line in buffer.split(separator: UInt8(ascii: "\n")) {
            if let s = TranscriptLine.text(line) { ingest(s) }
        }
        if partialLine.count > 16 * 1024 * 1024 { partialLine = Data() } // runaway line; not a title entry
    }
}

/// Reads transcripts for token totals one at a time, off the main thread, so a
/// launch with many Claude tabs doesn't parse them all at once.
actor TranscriptScanner {
    static let shared = TranscriptScanner()

    func usage(of url: URL, upTo offset: UInt64, processStart: Date? = nil) -> ClaudeUsage {
        var usage = ClaudeUsage(processStart: processStart)
        guard let h = try? FileHandle(forReadingFrom: url) else { return usage }
        defer { try? h.close() }
        var remaining = offset
        var carry = Data()
        while remaining > 0 {
            // 4 MB chunks keep memory flat for large transcripts.
            guard let chunk = try? h.read(upToCount: Int(min(remaining, 4 * 1024 * 1024))), !chunk.isEmpty else { break }
            remaining -= UInt64(chunk.count)
            var buffer = carry + chunk
            if remaining > 0, let last = buffer.lastIndex(of: UInt8(ascii: "\n")) {
                carry = buffer[(last + 1)...]
                buffer = buffer[..<last]
            } else {
                carry = Data()
            }
            for line in buffer.split(separator: UInt8(ascii: "\n")) {
                if let s = TranscriptLine.text(line) { usage.ingest(line: s) }
            }
        }
        return usage
    }
}
