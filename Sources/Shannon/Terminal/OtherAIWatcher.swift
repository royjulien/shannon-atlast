import Foundation
import ShannonCore

/// Follows another AI's session (ChatGPT's Codex, Grok, Gemini) in a tab's foreground, as `ClaudeWatcher`
/// follows Claude's: finds the session file its app writes, keeps a copy in Claude Code's format
/// (`AIMirror`) that Chat reads, and says whether the AI is working, done, or waiting for you.
@MainActor
final class OtherAIWatcher {
    private(set) var pid: pid_t = 0
    private(set) var ai: AIProvider?
    private var started = Date.distantPast
    private var cwd: String?
    private var source: URL?
    private var sourceDate: Date?
    private var offset: UInt64 = 0
    private var partial = Data()
    private var mirror = AIMirror(ai: .grok)
    private var mirrorURL: URL?
    private var usage = ClaudeUsage()
    private var firstPrompt: String?
    private var lastPrompt: String?
    private var prompts = 0
    /// What its screen said that its file doesn't, in the mirror already: since your last message.
    private var told: Set<String> = []
    private var lastLookup = Date.distantPast
    private var notAI: (group: pid_t, at: Date) = (0, .distantPast)
    private var quietSince: Date?
    /// A long file being read in the background (a session's first read): nothing else reads it meanwhile.
    private var catchingUp = false
    /// Counts each file followed afresh: a background read for an earlier one is dropped.
    private var generation = 0
    /// Its file was picked for being written to since it started, not for being made since: maybe another's.
    private var provisional = false
    /// The session it was started to resume, by id: its file is that one, never a new one.
    private var resumed: String?
    /// Resumed without an id (`codex resume --last`): its file is found by being written to.
    private var resumedUnnamed = false
    /// The command line it was started with, to start it again the same way.
    private(set) var arguments: [String] = []
    /// Notes from before, going back into the copy as it's read.
    private var notes = KeptNotes()
    /// Something to say in its chat about the run before this one: why its update failed.
    private var fromBefore: (notice: AIScreen.Notice, at: Date, shown: Bool)?
    /// A resumed session whose file isn't there yet: when every folder was last searched for it.
    private var lastFullSearch = Date.distantPast
    /// What Chat shows of it meanwhile: the copy kept from the last time.
    private var kept: URL?
    /// Sessions watchers were started to resume, by watcher: no other watcher follows their files.
    private static var resuming: [ObjectIdentifier: String] = [:]
    /// The AI process each watcher follows: the session file a process has open is its own, and no one else's.
    private static var processes: [ObjectIdentifier: pid_t] = [:]

    static let mirrors = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Caches/Shannon/mirrors")

    /// The snapshot for the foreground group, or nil when no other AI runs there. `screen` gives the
    /// terminal's last rows, read only to see if the AI is asking you something.
    func update(foregroundPGID: pid_t?, cwd fallbackCwd: String?, screen: () -> [String]) -> AgentSnapshot? {
        guard let pgid = foregroundPGID else { reset(); return nil }
        // A program that isn't an AI (a build, a server) is looked at once, not every second.
        if pgid == notAI.group, Date().timeIntervalSince(notAI.at) < 10 { return nil }
        guard let (found, which) = Self.process(inGroup: pgid) else { reset(); notAI = (pgid, Date()); return nil }
        if found != pid {
            reset()
            pid = found
            ai = which
            started = ProcessInspector.startTime(of: found).map { Date(timeIntervalSince1970: $0) } ?? Date()
            cwd = ProcessInspector.cwd(of: found) ?? fallbackCwd
            arguments = ProcessInspector.arguments(of: found) ?? []
            resumed = AISessionMatch.resumed(which, arguments: arguments)
            resumedUnnamed = AISessionMatch.resumesUnnamed(which, arguments: arguments)
            Self.resuming[ObjectIdentifier(self)] = resumed
            Self.processes[ObjectIdentifier(self)] = found
            mirror = AIMirror(ai: which)
            kept = resumed.flatMap { Self.keptMirror(which, id: $0) }
            if let before = fromBefore, Date().timeIntervalSince(before.at) > 60 { fromBefore = nil }
        }
        if let packed = source, PackedFile.isPacked(packed), case let own = packed.deletingPathExtension(),
           FileManager.default.fileExists(atPath: own.path) {
            switchTo(own, made: true) // you wrote in it: ChatGPT unpacked it to go on
        } else if source == nil || provisional {
            // Until it has a file it made itself, it keeps looking: a resumed session's, picked by being
            // written to, gives way to a new one's.
            if Date().timeIntervalSince(lastLookup) > 2 { lastLookup = Date(); attach() }
        } else if Date().timeIntervalSince(lastLookup) > 5, let ai {
            // Found by its dates: the file its app has open, once it has one, is the word on it.
            lastLookup = Date()
            if let own = Self.ownFile(ai, open: ProcessInspector.openFiles(ofTree: pid), resumed: resumed), own != source { switchTo(own, made: true) }
        }
        if source != nil { read() }
        if let plan = mirror.plan { PlanWatch.shared.note(which, plan) }
        // Working, as its screen says ("esc to interrupt"), or with a turn its file hasn't closed yet.
        let rows = screen()
        let working = Self.working(rows)
        if working { quietSince = nil }
        else if mirror.turnOpen || mirror.hasPending {
            // Its screen says it's done: a turn its file never closes (Grok, Gemini) ends here, a moment later.
            if quietSince == nil { quietSince = Date() }
            if let quiet = quietSince, Date().timeIntervalSince(quiet) > 1.5,
               Date().timeIntervalSince(mirror.lastActivity ?? .distantPast) > 1.5 {
                write(mirror.turnOpen ? mirror.finishTurn() : mirror.flush(at: Date()))
            }
        }
        var status: AgentStatus = working || mirror.turnOpen ? .busy : .idle
        var waitingFor: String?
        if let ai, let ask = Self.asking(ai, rows) { status = .waiting; waitingFor = ask }
        var notices = ai.map { AIScreen.notices(rows, by: $0) } ?? []
        // In the conversation, once there is one; before that, Chat shows them on their own.
        let talking = mirrorURL != nil && prompts > 0
        if talking, !catchingUp {
            if let before = fromBefore, !before.shown { tell([before.notice]) }
            fromBefore = nil
            tell(notices)
        }
        var snap = AgentSnapshot(status: status, title: firstPrompt.map(Self.title), lastPrompt: lastPrompt, sessionID: mirror.sessionID)
        snap.ai = ai
        snap.resumed = resumed != nil || resumedUnnamed
        snap.waitingFor = waitingFor
        snap.startedAt = started
        snap.cwd = mirror.cwd ?? cwd
        snap.workFolder = mirror.cwd
        snap.usage = usage
        snap.transcriptPath = (mirrorURL ?? kept)?.path
        // Looked for everywhere at once: not found in a few seconds, it isn't there.
        let looking = resumed != nil && source == nil && kept == nil && Date().timeIntervalSince(started) < 8
        snap.readingBack = looking || (catchingUp && prompts == 0)
        if !talking {
            if let before = fromBefore, !snap.readingBack { notices.insert(before.notice, at: 0); fromBefore?.shown = true }
            snap.notices = notices
        }
        return snap
    }

    /// Says something in its chat once it runs again (it quit to update, and that failed).
    func tellNextTime(_ notice: AIScreen.Notice) { fromBefore = (notice, Date(), false) }

    /// Writes what its app said on the screen (an error, a warning) into the mirror, once for each message of
    /// yours, and keeps it for the next time the mirror is written.
    private func tell(_ notices: [AIScreen.Notice]) {
        let new = notices.filter { !told.contains($0.text) }.map { mirror.notice($0) }
        guard !new.isEmpty else { return }
        write(new)
        // Not beside a file that may be another session's.
        guard !provisional, let url = mirrorURL.map(Self.notesFile) else { return }
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        handle.seekToEndOfFile()
        handle.write(Data((new.joined(separator: "\n") + "\n").utf8))
    }

    /// Where a mirror's notes are kept.
    private static func notesFile(_ mirror: URL) -> URL { mirror.deletingPathExtension().appendingPathExtension("notes") }

    /// The copy of a session kept from the last time it ran here, if any.
    private static func keptMirror(_ ai: AIProvider, id: String) -> URL? {
        guard id.count >= 8 else { return nil }
        let all = (try? FileManager.default.contentsOfDirectory(at: mirrors, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return all.filter { url in
            url.pathExtension == "jsonl" && url.lastPathComponent.hasPrefix(ai.rawValue + "-") && url.lastPathComponent.contains(id)
                && ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) > 0
        }.max { date($0) < date($1) }
    }

    /// Session files a watcher follows: two sessions of one AI in one folder each keep to their own file.
    private static var claimed: Set<String> = []
    /// New sessions still without a file of their own, by watcher: a file begun after one of them started
    /// is that one's, not an earlier session's.
    private static var waiting: [ObjectIdentifier: (ai: AIProvider, cwd: String?, start: Date)] = [:]

    /// A closed tab gives up its file and its place in the queue.
    isolated deinit { reset() }

    private func reset() {
        if let source { Self.claimed.remove(source.path) }
        Self.waiting[ObjectIdentifier(self)] = nil
        Self.resuming[ObjectIdentifier(self)] = nil
        Self.processes[ObjectIdentifier(self)] = nil
        provisional = false; resumed = nil; resumedUnnamed = false
        generation += 1; catchingUp = false
        pid = 0; ai = nil; source = nil; sourceDate = nil; offset = 0; partial = Data(); mirrorURL = nil
        usage = ClaudeUsage(); firstPrompt = nil; lastPrompt = nil; prompts = 0; lastLookup = .distantPast
        arguments = []; told = []; notes = KeptNotes(); kept = nil; lastFullSearch = .distantPast
    }

    /// The AI's process in the group: its leader, or a child (Codex and Gemini run under node).
    static func process(inGroup pgid: pid_t) -> (pid_t, AIProvider)? {
        for candidate in [pgid] + ProcessInspector.children(of: pgid) {
            let args = ProcessInspector.arguments(of: candidate) ?? []
            let line = args.prefix(3).map { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".js", with: "") }.joined(separator: " ")
            if let ai = AIProvider.of(command: line), ai != .claude { return (candidate, ai) }
        }
        return nil
    }

    static func title(_ prompt: String) -> String {
        let one = prompt.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return one.count > 60 ? String(one.prefix(60)) + "…" : one
    }

    // MARK: Finding the session file

    private func attach() {
        guard let ai else { return }
        let me = ObjectIdentifier(self)
        if resumed == nil { Self.waiting[me] = (ai, cwd, started) }
        let rivals = Self.waiting.filter { $0.key != me && $0.value.ai == ai && $0.value.cwd == cwd }.map(\.value.start)
        let othersResumed = Set(Self.resuming.filter { $0.key != me }.values)
        // What the apps have open settles it: its own open file is its own; one another's has open is never.
        let open = ProcessInspector.openFiles(ofTree: pid)
        let othersOpen = Self.processes.filter { $0.key != me }.values.reduce(into: Set<String>()) { $0.formUnion(ProcessInspector.openFiles(ofTree: $1)) }
        let found: (URL, made: Bool)?
        if let own = Self.ownFile(ai, open: open, resumed: resumed) {
            found = (own, true)
        } else if ai == .openai, let resumed, let own = codexFile(id: resumed) {
            found = (own, true)
        } else {
            found = Self.sessionFile(ai, since: started, cwd: cwd, resumed: resumed, rivals: rivals,
                                     followWritten: resumedUnnamed, othersResumed: othersResumed, taken: Self.claimed.union(othersOpen))
        }
        guard let (file, made) = found, file != source else { return }
        switchTo(file, made: made)
    }

    /// The file of a Codex session, by its id: in the folder of the day it began, however long ago. (Only
    /// today's and yesterday's were looked in, so an older chat came back empty until its first new answer.)
    private func codexFile(id: String) -> URL? {
        let codex = Self.home.appending(path: ".codex")
        let fm = FileManager.default
        func named(_ files: [URL]) -> URL? {
            let its = files.filter { $0.lastPathComponent.contains(id) }
            return its.first { $0.pathExtension == "jsonl" } ?? its.first { $0.lastPathComponent.hasSuffix(".jsonl" + PackedFile.suffix) }
        }
        for folder in AISessionMatch.codexFolders(id: id) {
            let files = (try? fm.contentsOfDirectory(at: codex.appending(path: "sessions/" + folder), includingPropertiesForKeys: nil)) ?? []
            if let file = named(files) { return file }
        }
        // Filed elsewhere, or an id that doesn't say when: everywhere, now and then.
        guard Date().timeIntervalSince(lastFullSearch) > 30 else { return nil }
        lastFullSearch = Date()
        for folder in ["sessions", "archived_sessions"] {
            let all = fm.enumerator(at: codex.appending(path: folder), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
            if let file = named(all) { return file }
        }
        return nil
    }

    /// Your home folder; a test copy's is a stand-in, so a test never writes in your own AIs' folders.
    nonisolated static var home: URL {
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["SHANNON_AI_HOME"] { return URL(fileURLWithPath: test) }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser
    }

    private func switchTo(_ file: URL, made: Bool) {
        guard let ai else { return }
        if made { Self.waiting[ObjectIdentifier(self)] = nil }
        if let packed = source, packed.path == file.path + PackedFile.suffix, !catchingUp, offset > 0 {
            // The same file, unpacked: gone on with from where it was.
            Self.claimed.remove(packed.path)
            Self.claimed.insert(file.path)
            source = file
            return read()
        }
        generation += 1; catchingUp = false
        if let source {
            // A file of its own turned up: start over from it.
            Self.claimed.remove(source.path)
            offset = 0; partial = Data(); usage = ClaudeUsage(); firstPrompt = nil; lastPrompt = nil; prompts = 0; told = []
            mirror = AIMirror(ai: ai)
        }
        source = file
        provisional = !made
        Self.claimed.insert(file.path)
        let name = (PackedFile.isPacked(file) ? file.deletingPathExtension() : file).deletingPathExtension().lastPathComponent
        let folder = file.deletingLastPathComponent().lastPathComponent
        try? FileManager.default.createDirectory(at: Self.mirrors, withIntermediateDirectories: true)
        let url = Self.mirrors.appending(path: "\(ai.rawValue)-\(folder)-\(name).jsonl")
        // A new file, not the old one emptied: Chat, which may be showing the old one, sees it was replaced.
        try? FileManager.default.removeItem(at: url)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        mirrorURL = url
        notes = KeptNotes((try? String(contentsOf: Self.notesFile(url), encoding: .utf8)) ?? "")
        read()
    }

    /// The session file among a process's open files, where its app keeps it open.
    /// Codex may have more than one open (a task it started has its own): the one it resumed, else its first.
    static func ownFile(_ ai: AIProvider, open: Set<String>, resumed: String? = nil) -> URL? {
        let sessions = open.filter { path in
            let name = (path as NSString).lastPathComponent
            switch ai {
            case .openai: return path.contains("/.codex/sessions/") && name.hasPrefix("rollout-")
            case .grok: return path.contains("/.grok/sessions/") && name == "updates.jsonl"
            case .google: return path.contains("/.gemini/tmp/") && name.hasPrefix("session-")
            case .claude: return false
            }
        }
        if let resumed, let path = sessions.first(where: { $0.contains(resumed) }) { return URL(fileURLWithPath: path) }
        let first = sessions.min { a, b in
            let (x, y) = (AISessionMatch.codexStarted(fileName: (a as NSString).lastPathComponent) ?? .distantFuture,
                          AISessionMatch.codexStarted(fileName: (b as NSString).lastPathComponent) ?? .distantFuture)
            return x != y ? x < y : a < b
        }
        return first.map { URL(fileURLWithPath: $0) }
    }

    /// The session file of the process started at `start` (see `AISessionMatch.pick`). Never one in `taken`,
    /// another tab's: with two sessions in one folder, one took the other's file, and its chat showed the
    /// other conversation, with its model and effort.
    static func sessionFile(_ ai: AIProvider, since start: Date, cwd: String?, resumed: String? = nil, rivals: [Date] = [],
                            followWritten: Bool = false, othersResumed: Set<String> = [], taken: Set<String> = []) -> (URL, made: Bool)? {
        let fm = FileManager.default
        var candidates: [URL] = []
        switch ai {
        case .openai:
            // ~/.codex/sessions/YYYY/MM/DD/rollout-….jsonl: today's and yesterday's folders.
            let base = Self.home.appending(path: ".codex/sessions")
            for day in [Date(), Date().addingTimeInterval(-86_400)] {
                let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
                let folder = base.appending(path: String(format: "%04d/%02d/%02d", c.year!, c.month!, c.day!))
                candidates += ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                    .filter { $0.lastPathComponent.hasPrefix("rollout-") && $0.pathExtension == "jsonl" }
            }
        case .grok:
            // ~/.grok/sessions/<folder, URL-encoded>/<session id>/updates.jsonl
            let base = Self.home.appending(path: ".grok/sessions")
            for group in (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [] {
                for session in (try? fm.contentsOfDirectory(at: group, includingPropertiesForKeys: nil)) ?? [] {
                    candidates.append(session.appending(path: "updates.jsonl"))
                }
            }
        case .google:
            // ~/.gemini/tmp/<project hash>/chats/session-….json
            let base = Self.home.appending(path: ".gemini/tmp")
            for project in (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [] {
                candidates += ((try? fm.contentsOfDirectory(at: project.appending(path: "chats"), includingPropertiesForKeys: nil)) ?? [])
                    .filter { $0.lastPathComponent.hasPrefix("session-") && ["jsonl", "json"].contains($0.pathExtension) }
            }
        case .claude:
            return nil
        }
        let since = start.addingTimeInterval(-5)
        let found = candidates.compactMap { url -> AISessionMatch.Candidate? in
            guard !taken.contains(url.path),
                  let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey]),
                  let written = values.contentModificationDate else { return nil }
            // A resumed session's file may not have been written since; any other must have been.
            let named = resumed.map { url.path.contains($0) } ?? false
            guard named || written >= since else { return nil }
            let made = (ai == .openai ? AISessionMatch.codexStarted(fileName: url.lastPathComponent) : nil) ?? values.creationDate ?? written
            return AISessionMatch.Candidate(path: url.path, made: made, written: written, mine: Self.belongs(url, ai: ai, to: cwd))
        }
        return AISessionMatch.pick(found, start: start, resumed: resumed, rivals: rivals, strictResume: ai != .google,
                                   followWritten: followWritten, othersResumed: othersResumed)
            .map { (URL(fileURLWithPath: $0.path), $0.made) }
    }

    /// Whether a session file is about this folder, where its file says so.
    static func belongs(_ url: URL, ai: AIProvider, to cwd: String?) -> Bool {
        guard let cwd else { return true }
        switch ai {
        case .grok:
            let group = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            return group.removingPercentEncoding == cwd || group.contains(cwd.replacingOccurrences(of: "/", with: "%2F"))
        case .openai:
            guard let handle = try? FileHandle(forReadingFrom: url), let head = try? handle.read(upToCount: 64 * 1024) else { return false }
            try? handle.close()
            let first = String(decoding: head, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
            return first.contains("\"cwd\":\"\(cwd)\"") || first.contains("\"cwd\": \"\(cwd)\"")
        default:
            return true
        }
    }

    // MARK: Reading it

    private func read() {
        guard let source, let ai, !catchingUp else { return }
        // Older Gemini CLIs rewrote one JSON file; it now appends JSONL like the others.
        if ai == .google, source.pathExtension == "json" { readWhole(source); return }
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(UInt64.init) ?? 0
        // A packed one is read once, whole: nothing is added to it.
        let packed = PackedFile.isPacked(source)
        if packed, offset > 0 { return }
        if packed || size > offset + Self.backgroundRead, let mirrorURL {
            // Hours of a session (tens of MB): read in the background, as the app froze for seconds.
            catchingUp = true
            let generation = generation
            let state = Progress(mirror: mirror, offset: offset, partial: partial, digest: digest, notes: notes)
            Task.detached(priority: .userInitiated) {
                let done = Self.readOn(state, from: source, into: mirrorURL)
                await MainActor.run { [weak self] in
                    guard let self, self.generation == generation else { return }
                    self.catchingUp = false
                    (self.mirror, self.offset, self.partial, self.digest, self.notes) = (done.mirror, done.offset, done.partial, done.digest, done.notes)
                }
            }
            return
        }
        let done = Self.readOn(Progress(mirror: mirror, offset: offset, partial: partial, digest: digest, notes: notes), from: source, into: mirrorURL)
        (mirror, offset, partial, digest, notes) = (done.mirror, done.offset, done.partial, done.digest, done.notes)
    }

    /// More than this new in the file is read in the background.
    static let backgroundRead: UInt64 = 512 * 1024

    /// Where reading a session file is at: its mirror, how far in, a line not finished yet, and what was
    /// taken from it.
    struct Progress: Sendable {
        var mirror: AIMirror
        var offset: UInt64
        var partial: Data
        var digest: Digest
        /// Notes from before, not back in the mirror yet.
        var notes: KeptNotes
    }

    /// What the mirror's lines said: the tokens used, your first and last messages, the notes under the last.
    struct Digest: Sendable {
        var usage = ClaudeUsage()
        var firstPrompt: String?
        var lastPrompt: String?
        var prompts = 0
        var told: Set<String> = []
    }

    private var digest: Digest {
        get { Digest(usage: usage, firstPrompt: firstPrompt, lastPrompt: lastPrompt, prompts: prompts, told: told) }
        set { usage = newValue.usage; firstPrompt = newValue.firstPrompt; lastPrompt = newValue.lastPrompt; prompts = newValue.prompts; told = newValue.told }
    }

    /// Reads what's new in `source`, writing it out to the mirror in Claude Code's lines.
    nonisolated static func readOn(_ start: Progress, from source: URL, into mirrorURL: URL?) -> Progress {
        var p = readNew(start, from: source, into: mirrorURL)
        // Notes from after its last line.
        append(p.notes.rest(), to: mirrorURL, digest: &p.digest)
        return p
    }

    nonisolated private static func readNew(_ start: Progress, from source: URL, into mirrorURL: URL?) -> Progress {
        var p = start
        if PackedFile.isPacked(source) {
            var piece = Data()
            func take() { p = readOn(p, piece, into: mirrorURL); piece = Data() }
            do {
                try PackedFile.read(source) { piece.append($0); if piece.count > 8 << 20 { take() } }
            } catch {
                DebugLog.write("packed chat \(source.lastPathComponent): \(error)")
            }
            take()
            // Read, even if nothing could be: not again every second.
            p.offset = max(p.offset, 1)
            return p
        }
        guard let handle = try? FileHandle(forReadingFrom: source) else { return p }
        defer { try? handle.close() }
        try? handle.seek(toOffset: p.offset)
        guard let data = try? handle.readToEnd() else { return p }
        return readOn(p, data, into: mirrorURL)
    }

    /// The same for the next piece of it.
    nonisolated private static func readOn(_ start: Progress, _ data: Data, into mirrorURL: URL?) -> Progress {
        var p = start
        guard !data.isEmpty else { return p }
        p.offset += UInt64(data.count)
        let buffer = p.partial + data
        var lines: [String] = []
        // Line by line in place: copying what was left after each line took seconds on a long session.
        var at = buffer.startIndex
        while let newline = buffer[at...].firstIndex(of: 0x0A) {
            lines += p.mirror.lines(from: String(decoding: buffer[at..<newline], as: UTF8.self))
            at = buffer.index(after: newline)
        }
        p.partial = Data(buffer[at...])
        append(p.notes.placed(among: lines), to: mirrorURL, digest: &p.digest)
        return p
    }

    /// Gemini rewrites its file as it goes: read again when it changed; only new messages are added.
    private func readWhole(_ url: URL) {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let date = values?.contentModificationDate
        guard date != sourceDate else { return }
        sourceDate = date
        // A long one is read and parsed in the background, as each change rewrites all of it.
        guard (values?.fileSize ?? 0) > Int(Self.backgroundRead), let mirrorURL else {
            if let data = try? Data(contentsOf: url) { write(mirror.gemini(data)) }
            return
        }
        catchingUp = true
        let generation = generation
        let state = Progress(mirror: mirror, offset: offset, partial: partial, digest: digest, notes: notes)
        Task.detached(priority: .userInitiated) {
            var p = state
            if let data = try? Data(contentsOf: url) { Self.append(p.mirror.gemini(data), to: mirrorURL, digest: &p.digest) }
            await MainActor.run { [weak self] in
                guard let self, self.generation == generation else { return }
                self.catchingUp = false
                (self.mirror, self.digest) = (p.mirror, p.digest)
            }
        }
    }

    private func write(_ lines: [String]) {
        var d = digest
        Self.append(lines, to: mirrorURL, digest: &d)
        digest = d
    }

    nonisolated static func append(_ lines: [String], to mirrorURL: URL?, digest: inout Digest) {
        guard !lines.isEmpty, let mirrorURL, let handle = try? FileHandle(forWritingTo: mirrorURL) else { return }
        defer { try? handle.close() }
        handle.seekToEndOfFile()
        handle.write(Data((lines.joined(separator: "\n") + "\n").utf8))
        for line in lines {
            digest.usage.ingest(line: line)
            if line.contains("\"type\":\"user\""), !line.contains("tool_result"),
               let data = line.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let text = (obj["message"] as? [String: Any])?["content"] as? String {
                if digest.firstPrompt == nil { digest.firstPrompt = text }
                digest.lastPrompt = text
                digest.prompts += 1
                digest.told = []
            } else if line.utf8.count < 8192, line.contains("\"informational\""),
                      let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      obj["subtype"] as? String == "informational", let text = obj["content"] as? String {
                digest.told.insert(text)
            }
        }
    }

    // MARK: Working, and asking you something

    /// The apps all say how to stop them while they work: "esc to interrupt", "esc to cancel".
    static func working(_ rows: [String]) -> Bool {
        rows.contains { row in
            let line = row.lowercased()
            return line.contains("esc to interrupt") || line.contains("esc to cancel") || line.contains("esc to stop")
        }
    }

    // MARK: Asking you something

    /// What the AI asks on its screen (run this command? edit this file? use this tool?), when it waits for you there.
    static func asking(_ ai: AIProvider, _ rows: [String]) -> String? { ai.question(onScreen: rows) }
}
