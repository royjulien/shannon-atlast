import Foundation
import ShannonCore

/// Follows another AI's session (ChatGPT's Codex, Grok, Antigravity, Gemini) in a tab's foreground, as `ClaudeWatcher`
/// follows Claude's: finds the session file its app writes, keeps a copy in Claude Code's format
/// (`AIMirror`) that Chat reads, and says whether the AI is working, done, or waiting for you.
@MainActor
final class OtherAIWatcher {
    private(set) var pid: pid_t = 0
    private(set) var ai: AIProvider?
    private var started = Date.distantPast
    private var cwd: String?
    private var source: URL?
    /// What was read of it, and how far.
    private var reading = Reading(ai: .grok)
    private var mirrorURL: URL?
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

    /// A program that isn't an AI (a build, a server) is looked at once, not every second.
    var resting: pid_t? { Date().timeIntervalSince(notAI.at) < 10 ? notAI.group : nil }

    /// The snapshot for the foreground group (nil: none to follow), or nil when no other AI runs there. `screen` gives the
    /// terminal's last rows, read only to see if the AI is asking you something.
    func update(_ look: ProcessLook, group: pid_t?, cwd fallbackCwd: String?, screen: () -> [String]) -> AgentSnapshot? {
        guard let group else { reset(); return nil }
        let found: pid_t, which: AIProvider
        switch look.otherAI {
        case .notLooked: return nil
        case .none: reset(); notAI = (group, Date()); return nil
        case .found(let pid, let ai): (found, which) = (pid, ai)
        }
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
            reading = Reading(ai: which)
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
            if let own = Self.ownFile(ai, open: ProcessInspector.openFiles(ofTree: pid), resumed: resumed, current: source), own != source { switchTo(own, made: true) }
        }
        if source != nil { read() }
        if let plan = reading.mirror.plan { PlanWatch.shared.note(which, plan) }
        // Working, as its screen says ("esc to interrupt"), or with a turn its file hasn't closed yet.
        let rows = screen()
        let working = Self.working(rows, ai), ask = ai.flatMap { Self.asking($0, rows) }
        if working { quietSince = nil }
        else if !catchingUp, reading.mirror.turnOpen || reading.mirror.hasPending {
            // Its screen says it's done: a turn its file never closes (Grok, Gemini) ends here, a moment later.
            // One that waits for your answer isn't done.
            let ends = ask == nil && reading.mirror.turnOpen && !reading.mirror.isUnderway(since: started)
            if quietSince == nil { quietSince = Date() }
            if let quiet = quietSince, Date().timeIntervalSince(quiet) > 1.5,
               Date().timeIntervalSince(reading.mirror.lastActivity ?? .distantPast) > 1.5, ends || reading.mirror.hasPending {
                reading.write(ends ? reading.mirror.finishTurn(stopped: ai == .antigravity && AIScreen.antigravityStopped(rows)) : reading.mirror.flush(at: Date()), to: mirrorURL)
            }
        }
        var status: AgentStatus = working || reading.mirror.turnOpen ? .busy : .idle
        var waitingFor: String?
        if let ask { status = .waiting; waitingFor = ask }
        var notices = ai.map { AIScreen.notices(rows, by: $0) } ?? []
        // In the conversation, once there is one; before that, Chat shows them on their own.
        let talking = mirrorURL != nil && reading.prompts > 0
        if talking, !catchingUp {
            if let before = fromBefore, !before.shown { tell([before.notice]) }
            fromBefore = nil
            tell(notices)
        }
        var snap = AgentSnapshot(status: status, title: reading.firstPrompt.map(Self.title), lastPrompt: reading.lastPrompt, sessionID: reading.mirror.sessionID)
        snap.ai = ai
        snap.resumed = resumed != nil || resumedUnnamed
        snap.waitingFor = waitingFor
        snap.startedAt = started
        snap.cwd = reading.mirror.cwd ?? cwd
        snap.workFolder = reading.mirror.cwd
        snap.usage = reading.usage
        if let ai, reading.usage.model == nil { snap.starts = ModelInUse.asked(ai, arguments: arguments) }
        snap.transcriptPath = (mirrorURL ?? kept)?.path
        // Looked for everywhere at once: not found in a few seconds, it isn't there.
        let looking = resumed != nil && source == nil && kept == nil && Date().timeIntervalSince(started) < 8
        snap.readingBack = looking || (catchingUp && reading.prompts == 0)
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
        let new = notices.filter { !reading.told.contains($0.text) }.map { reading.mirror.notice($0) }
        guard !new.isEmpty else { return }
        reading.write(new, to: mirrorURL)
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
        pid = 0; ai = nil; source = nil; mirrorURL = nil; reading = Reading(ai: .grok)
        lastLookup = .distantPast; arguments = []; kept = nil; lastFullSearch = .distantPast
    }

    /// The AI's process in the group: its leader, or a child (Codex and Gemini run under node).
    nonisolated static func process(inGroup pgid: pid_t) -> (pid_t, AIProvider)? {
        for candidate in [pgid] + ProcessInspector.children(of: pgid) {
            let args = ProcessInspector.arguments(of: candidate) ?? []
            if args.first == "antigravity", ProcessInspector.executable(of: candidate).map(AIProvider.isAntigravity) == true {
                return (candidate, .antigravity)
            }
            let line = args.prefix(3).map { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".js", with: "") }.joined(separator: " ")
            if let ai = AIProvider.of(command: line), ai != .claude { return (candidate, ai) }
        }
        return nil
    }

    static func title(_ prompt: String) -> String {
        let message = ChatLink.read(prompt), text = message.sender == nil ? prompt : message.text.prefix(1).uppercased() + message.text.dropFirst()
        let one = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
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
        } else if ai == .antigravity {
            // Its process says which is its own (`ownFile`), from the first message on.
            found = resumed.map(Self.antigravityFile).flatMap { FileManager.default.fileExists(atPath: $0.path) ? ($0, true) : nil }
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
        if let packed = source, packed.path == file.path + PackedFile.suffix, !catchingUp, reading.tail.offset > 0 {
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
            reading = Reading(ai: ai)
        }
        source = file
        provisional = !made
        Self.claimed.insert(file.path)
        var name = (PackedFile.isPacked(file) ? file.deletingPathExtension() : file).deletingPathExtension().lastPathComponent
        var folder = file.deletingLastPathComponent().lastPathComponent
        if ai == .antigravity, let id = PastChatIndex.antigravityID(of: file) {
            // Its file doesn't say which conversation it is: its folder does.
            (folder, name) = ("brain", id)
            reading.mirror.named(session: id)
        }
        try? FileManager.default.createDirectory(at: Self.mirrors, withIntermediateDirectories: true)
        let url = Self.mirrors.appending(path: "\(ai.rawValue)-\(folder)-\(name).jsonl")
        // A new file, not the old one emptied: Chat, which may be showing the old one, sees it was replaced.
        try? FileManager.default.removeItem(at: url)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        mirrorURL = url
        reading.notes = KeptNotes((try? String(contentsOf: Self.notesFile(url), encoding: .utf8)) ?? "")
        read()
    }

    /// The session file among a process's open files, where its app keeps it open.
    /// Codex may have more than one open (a task it started has its own): the one it resumed, else its first.
    static func ownFile(_ ai: AIProvider, open: Set<String>, resumed: String? = nil, current: URL? = nil) -> URL? {
        if ai == .antigravity {
            // It keeps each conversation's database open, its agents' too: the one it's on already, else the one it
            // resumed, else the oldest. What's said is in another file.
            let databases = open.filter { $0.contains("/.gemini/antigravity-cli/conversations/") && $0.hasSuffix(".db") }
            func id(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
            func began(_ path: String) -> Date { (try? FileManager.default.attributesOfItem(atPath: path)[.creationDate] as? Date) ?? .distantFuture }
            if let current, let its = PastChatIndex.antigravityID(of: current), databases.contains(where: { id($0) == its }) { return current }
            let its = databases.first { id($0) == resumed } ?? databases.min { (began($0), $0) < (began($1), $1) }
            return its.map { antigravityFile(id($0)) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        }
        let sessions = open.filter { path in
            let name = (path as NSString).lastPathComponent
            switch ai {
            case .openai: return path.contains("/.codex/sessions/") && name.hasPrefix("rollout-")
            case .grok: return path.contains("/.grok/sessions/") && name == "updates.jsonl"
            case .google: return path.contains("/.gemini/tmp/") && name.hasPrefix("session-")
            case .claude, .antigravity: return false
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

    static func antigravityFile(_ id: String) -> URL { PastChatIndex.antigravityFile(id, home: home) }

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
        case .claude, .antigravity:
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
        let rewritten = ai == .google && source.pathExtension == "json", packed = PackedFile.isPacked(source)
        // Asked of the disk: a URL remembers what it was told.
        let about = try? FileManager.default.attributesOfItem(atPath: source.path)
        let size = (about?[.size] as? NSNumber)?.uint64Value ?? 0
        if rewritten || packed {
            let date = about?[.modificationDate] as? Date
            // A packed one is read once, even if nothing could be.
            guard date != reading.date, rewritten || reading.date == nil else { return }
            reading.date = date
        } else if size <= reading.tail.offset {
            return
        }
        // Hours of a session (tens of MB): read in the background, as the app froze for seconds.
        guard packed || size > (rewritten ? 0 : reading.tail.offset) + Self.backgroundRead else { return reading.readOn(source, into: mirrorURL) }
        catchingUp = true
        let generation = generation, before = reading, mirrorURL = mirrorURL
        // Chat gets a whole session at once: in pieces, it takes each for new messages, and draws them all.
        let whole = rewritten || before.tail.offset > 0 ? nil : FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString)")
        if let whole { FileManager.default.createFile(atPath: whole.path, contents: nil) }
        Task { [weak self] in
            let done = await Task.detached(priority: .userInitiated) {
                var reading = before
                reading.readOn(source, into: whole ?? mirrorURL)
                return reading
            }.value
            guard let self, self.generation == generation else {
                if let whole { try? FileManager.default.removeItem(at: whole) }
                return
            }
            catchingUp = false
            reading = done
            // On another disk (a home folder kept on one), it's copied.
            if let whole, let mirrorURL, rename(whole.path, mirrorURL.path) != 0 {
                try? FileManager.default.removeItem(at: mirrorURL)
                try? FileManager.default.moveItem(at: whole, to: mirrorURL)
            }
        }
    }

    /// More than this new in the file is read in the background.
    static let backgroundRead: UInt64 = 512 * 1024

    /// What was read of a session file, and how far.
    struct Reading: Sendable {
        var mirror: AIMirror
        var tail = LineTail()
        /// When a file that's read whole each time was last changed.
        var date: Date?
        /// Notes from before, going back into the mirror as it's written.
        var notes = KeptNotes()
        var usage = ClaudeUsage()
        var firstPrompt: String?
        var lastPrompt: String?
        var prompts = 0
        /// What its screen said that its file doesn't, in the mirror already: since your last message.
        var told: Set<String> = []

        init(ai: AIProvider) { mirror = AIMirror(ai: ai) }

        /// Reads what's new in `source`, writing it out to the mirror in Claude Code's lines.
        mutating func readOn(_ source: URL, into mirrorURL: URL?) {
            var tail = tail, lines: [String] = [], waiting = 0
            func write(_ more: [String]) {
                lines += more
                waiting += more.reduce(0) { $0 + $1.utf8.count }
                if waiting > 4 << 20 { flush() }
            }
            func flush() {
                self.write(notes.placed(among: lines), to: mirrorURL)
                (lines, waiting) = ([], 0)
            }
            if source.pathExtension == "json" {
                if let data = try? Data(contentsOf: source) { write(mirror.gemini(data)) }
            } else if PackedFile.isPacked(source) {
                do {
                    try PackedFile.read(source) { tail.feed($0) { line, _ in write(mirror.lines(from: line)) } }
                } catch {
                    DebugLog.write("packed chat \(source.lastPathComponent): \(error)")
                }
            } else {
                tail.read(source.path) { line, _ in write(mirror.lines(from: line)) }
            }
            flush()
            self.tail = tail
            // Notes from after its last line.
            self.write(notes.rest(), to: mirrorURL)
        }

        /// Adds lines to the mirror, and takes from them what the sidebar says.
        mutating func write(_ lines: [String], to mirrorURL: URL?) {
            guard !lines.isEmpty, let mirrorURL, let handle = try? FileHandle(forWritingTo: mirrorURL) else { return }
            defer { try? handle.close() }
            handle.seekToEndOfFile()
            handle.write(Data((lines.joined(separator: "\n") + "\n").utf8))
            for line in lines {
                guard let line = TranscriptLine.object(line) else { continue }
                usage.ingest(line)
                if let text = AIMirror.written(in: line).map(Conversation.withoutImageMarkers) {
                    if firstPrompt == nil { firstPrompt = text }
                    lastPrompt = text
                    prompts += 1
                    told = []
                } else if line["subtype"] as? String == "informational", let text = line["content"] as? String {
                    told.insert(text)
                }
            }
        }
    }

    // MARK: Working, and asking you something

    /// The apps all say how to stop them while they work: "esc to interrupt", "esc to cancel".
    static func working(_ rows: [String], _ ai: AIProvider? = nil) -> Bool {
        if ai == .antigravity { return AIScreen.antigravityWorks(rows) }
        return rows.contains { row in
            let line = row.lowercased()
            return line.contains("esc to interrupt") || line.contains("esc to cancel") || line.contains("esc to stop")
        }
    }

    // MARK: Asking you something

    /// What the AI asks on its screen (run this command? edit this file? use this tool?), when it waits for you there.
    static func asking(_ ai: AIProvider, _ rows: [String]) -> String? { ai.question(onScreen: rows) }
}
