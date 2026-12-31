import Foundation
import ShannonCore

/// Follows the Claude Code session whose process group is in the foreground of
/// a tab's pty. Told by TerminalSession what runs there (≈1s, see `ProcessLook`); the transcript is
/// tailed from a byte offset.
@MainActor
final class ClaudeWatcher {
    nonisolated static let claudeDir: URL = {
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
    private var tail = LineTail()
    private var transcript = ClaudeTranscriptState()
    /// Token totals. Nil until the one-time background scan of the transcript so far
    /// finishes; lines tailed meanwhile wait in `pendingUsage`.
    private var usage: ClaudeUsage?
    /// What was last said of it: that stands while a new model's window is looked up.
    private var told: ClaudeUsage?
    private var pendingUsage: [[String: Any]] = []
    private var scanGeneration = 0
    /// Its titles are being looked for in the background: nothing is tailed meanwhile.
    private var catchingUp = false
    /// How much the model can hold, as `~/.claude.json` and Claude's model catalog have it: read again once a minute.
    private var window: (model: String, lastUsed: Int?, catalog: Int?, read: Date)?
    private var readingWindow = false
    private var lastLookup = Date.distantPast

    /// Returns the snapshot for the foreground process group (nil: none to follow), or nil when it is not Claude.
    /// `titleNeedsRecord`: the title alone doesn't prove Claude is running (tmux keeps a
    /// pane's title after its program exits).
    func update(_ look: ProcessLook, group: pid_t?, terminalTitle: String?, titleNeedsRecord: Bool) -> AgentSnapshot? {
        guard group != nil else { reset(); return nil }
        if look.claudePID != pid { reset(); pid = look.claudePID; arguments = ProcessInspector.arguments(of: pid) ?? [] }

        record = look.record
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

    /// What it answers with before an answer says so: right after it started, and again after /clear.
    /// `fieldIsUp`: it has drawn its first screen; what that doesn't say comes from how it was started.
    func starts(_ agent: AgentSnapshot, rows: [String], fieldIsUp: Bool) -> ModelInUse? {
        if let model = agent.usage?.model {
            // An answer that doesn't say its effort had the one it started with.
            let same = inUse?.model.map { ClaudeModels.same($0, model) } == true
            inUse = ModelInUse(model: model, effort: agent.usage?.effort ?? (same ? inUse?.effort : nil))
            return inUse
        }
        inUse = ModelInUse.claude(onScreen: rows, before: inUse)
        return inUse?.model != nil || !fieldIsUp ? inUse : ModelChoice.asked(arguments: arguments).map { ModelInUse(model: $0.model, effort: inUse?.effort ?? $0.effort) }
    }
    private var inUse: ModelInUse?

    /// It has had a conversation file of its own since it started; until then, `transcriptURL` may be the
    /// one it carries on.
    private var ownSeen = false
    private var carriesOn = false

    private func resumedTranscript(cwd: String?) -> URL? {
        AISessionMatch.resumed(.claude, arguments: arguments).flatMap { Self.transcript($0, cwd: cwd) }
    }

    private func reset() {
        pid = 0; arguments = []; record = nil; inUse = nil; forgetTranscript(); window = nil
        ownSeen = false; carriesOn = false; lastLookup = .distantPast
    }

    /// The Claude process of a foreground group: usually its leader, but a wrapper
    /// (`zsh -c 'claude …; exec bash'`, as tmux panes often run) leads the group with
    /// Claude as its child.
    nonisolated static func claudeProcess(inGroup pgid: pid_t) -> pid_t {
        func hasRecord(_ p: pid_t) -> Bool { access(recordPath(p), F_OK) == 0 }
        if hasRecord(pgid) { return pgid }
        return ProcessInspector.children(of: pgid).first { getpgid($0) == pgid && hasRecord($0) } ?? pgid
    }

    /// `~/.claude/sessions/<pid>.json`, if that pid is a live Claude Code session.
    nonisolated static func sessionRecord(pid: pid_t) -> ClaudeSessionRecord? {
        guard let data = FileManager.default.contents(atPath: recordPath(pid)),
              let rec = try? JSONDecoder().decode(ClaudeSessionRecord.self, from: data),
              rec.pid == pid else { return nil }
        return rec
    }

    private nonisolated static func recordPath(_ pid: pid_t) -> String { "\(claudeDir.path)/sessions/\(pid).json" }

    // MARK: - Transcript

    /// The file of a conversation, by its id.
    nonisolated static func transcript(_ sessionID: String, cwd: String?) -> URL? {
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

    private func forgetTranscript() {
        transcriptURL = nil; tail = LineTail(); transcript = ClaudeTranscriptState()
        usage = nil; told = nil; pendingUsage = []; scanGeneration += 1; catchingUp = false
    }

    private func attachTranscript(_ url: URL?) {
        forgetTranscript()
        guard let url else { return }
        transcriptURL = url
        // Titles can be megabytes back in a transcript of hundreds: looked for in the background, and tailing
        // waits until then (the app froze while a long session's tab opened).
        catchingUp = true
        let generation = scanGeneration
        Task.detached(priority: .userInitiated) {
            let (found, size) = ClaudeTranscriptState.latest(in: url.path)
            await MainActor.run { [weak self] in
                guard let self, generation == self.scanGeneration else { return }
                self.catchingUp = false
                self.transcript = found
                self.tail = LineTail(at: size)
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
            pendingUsage.forEach { u.ingest($0) } // the message-id set drops repeats
            pendingUsage = []
            usage = u
        }
    }

    private func usageWithHints() -> ClaudeUsage? {
        guard var u = usage else { return nil }
        if u.declaredWindow == nil || u.declaredWindowIsGuess, let model = u.model, let folder = record?.cwd {
            if window?.model != model || window!.read.timeIntervalSinceNow < -60 { readWindow(of: model, in: folder) }
            guard let window, window.model == model else { return told } // still loading
            u.lastUsedWindow = window.lastUsed
            u.catalogWindow = window.catalog
        }
        told = u
        return u
    }

    /// In the background: the files are long, and every open chat reads them (16 at once froze Shannon).
    private func readWindow(of model: String, in folder: String) {
        guard !readingWindow else { return }
        readingWindow = true
        let pid = pid
        Task {
            let (lastUsed, catalog) = await Task.detached(priority: .userInitiated) {
                ((try? Data(contentsOf: Self.claudeJSON)).flatMap { ClaudeUsage.lastUsedWindow(claudeJSON: $0, folder: folder, model: model) },
                 Self.modelCatalog().flatMap { ClaudeUsage.catalogWindow(catalogJSON: $0, model: model) })
            }.value
            readingWindow = false
            if pid == self.pid { window = (model, lastUsed, catalog, .now) }
        }
    }

    /// Claude Code's state file: `$CLAUDE_CONFIG_DIR/.claude.json`, else `~/.claude.json`.
    nonisolated static var claudeJSON: URL {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir).appendingPathComponent(".claude.json")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    }

    /// The models Claude Code offers this account, as it last fetched them (one file per account).
    nonisolated static func modelCatalog() -> Data? {
        let folder = claudeDir.appendingPathComponent("cache/model-catalog", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        return files.filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".badges.json") }
            .max { modified($0) < modified($1) }
            .flatMap { try? Data(contentsOf: $0) }
    }

    private static let words = ClaudeTranscriptState.words + ClaudeUsage.words

    private func tailTranscript() {
        // Gone for a moment (its folder is being moved): it goes on from here when it's back.
        guard !catchingUp, let path = transcriptURL?.path, let size = LineTail.size(of: path) else { return }
        if size < tail.offset { tail = LineTail() } // truncated/rewritten
        tail.read(path, to: min(size, tail.offset + 8 * 1024 * 1024)) { line, _ in
            guard let line = TranscriptLine.object(line, with: Self.words) else { return }
            transcript.ingest(line)
            if usage != nil { usage!.ingest(line) } else { pendingUsage.append(line) }
        }
    }
}

/// Reads transcripts for token totals one at a time, off the main thread, so a
/// launch with many Claude tabs doesn't parse them all at once.
actor TranscriptScanner {
    static let shared = TranscriptScanner()

    func usage(of url: URL, upTo offset: UInt64, processStart: Date? = nil) -> ClaudeUsage {
        var usage = ClaudeUsage(processStart: processStart), tail = LineTail()
        tail.read(url.path, to: offset) { line, _ in usage.ingest(line: line) }
        tail.readRest { usage.ingest(line: $0) }
        return usage
    }
}
