import Foundation
import ShannonCore

/// Follows the Claude Code in front in a terminal. `TerminalSession` looks about once a second and tells what it found;
/// the rest is in Claude's own files.
@MainActor
final class ClaudeWatcher {
    /// The Claude in front, or whatever else is there.
    private(set) var process: MacProcess?
    /// What it was started with, to start it the same way again.
    private(set) var arguments: [String] = []

    /// The chat it has open, as far as its files say.
    private enum Chat {
        /// Not there: it's made at the first message.
        case none
        /// The one it goes on from. Continued under another id (`--fork-session`), a chat has a file of its own only from
        /// your first message on, and until then this is what there is to read.
        case earlier(ClaudeChatFile)
        case own(ClaudeChatFile)

        var file: ClaudeChatFile? {
            switch self {
            case .none: nil
            case .earlier(let file), .own(let file): file
            }
        }
        var isOwn: Bool { if case .own = self { true } else { false } }
    }

    private var chat = Chat.none
    /// It has had a chat of its own since it started: with none again (after /clear), an earlier one is no longer it.
    private var hadOwn = false
    private var lookedFor = Date.distantPast
    private let memory = MemorySizes()
    private var inUse: ModelInUse?
    private var rowsRead: [String] = []

    private func forget() {
        (process, arguments, chat, hadOwn) = (nil, [], .none, false)
        (lookedFor, inUse, rowsRead) = (.distantPast, nil, [])
        memory.forget()
    }

    /// How the Claude in front is doing; nil when what's there isn't one. `group`: nil when there's nothing to follow.
    func update(_ look: ProcessLook, group: MacProcess?, title: ClaudeTitle?) -> AgentSnapshot? {
        guard group != nil else { forget(); return nil }
        if look.claude != process {
            forget()
            process = look.claude
            arguments = look.claude?.arguments ?? []
        }
        let record = look.record
        // In tmux a title outlives the program that set it: there only the session's file shows that Claude runs.
        let title = look.inTmux && record == nil ? nil : title
        guard record != nil || title != nil else { return nil }
        if let record { followChat(of: record) }

        // Without a chat there's nothing to count, which isn't the same as not counted yet.
        let usage = if let file = chat.file { memory.usage(of: file, in: record?.folder) } else { Optional(ClaudeUsage()) }
        var agent = AgentSnapshot(record: record, transcript: chat.file?.state, terminal: title, usage: usage, arguments: arguments)
        agent?.transcriptPath = chat.file?.url.path
        if chat.file == nil, !hadOwn, agent?.resumed == true {
            agent?.readingBack = Date.now.timeIntervalSince(record?.startedAt ?? .distantPast) < 15
        }
        return agent
    }

    private func followChat(of record: ClaudeSessionRecord) {
        if let file = chat.file, file.url.lastPathComponent.hasPrefix(record.id) {
            (chat, hadOwn) = (.own(file), true)
            return file.readOn()
        }
        // Another chat was opened in it (/clear, /resume): looked for at once. Else its file isn't made yet.
        guard chat.isOwn || mayLook() else { return }
        lookedFor = .now
        if let own = ClaudeHome.chat(record.id, folder: record.folder) {
            (chat, hadOwn) = (.own(ClaudeChatFile(own, claudeStarted: record.startedAt)), true)
        } else {
            goOnFromEarlier(folder: record.folder, started: record.startedAt)
        }
    }

    private func mayLook() -> Bool { Date.now.timeIntervalSince(lookedFor) > 3 }

    private func goOnFromEarlier(folder: String?, started: Date?) {
        guard !hadOwn, let id = AISessionMatch.resumed(.claude, arguments: arguments), let earlier = ClaudeHome.chat(id, folder: folder) else {
            chat = .none
            return
        }
        chat = .earlier(chat.file.flatMap { $0.url == earlier ? $0 : nil } ?? ClaudeChatFile(earlier, claudeStarted: started))
    }

    /// Claude asking something before its chat starts (trust this folder, resume a long chat from a summary):
    /// it has no session file yet, only its screen. Chat shows the question under the conversation it's about.
    func asking(cwd: String?) -> AgentSnapshot? {
        guard process != nil else { return nil }
        if chat.file == nil, mayLook() {
            lookedFor = .now
            goOnFromEarlier(folder: cwd, started: nil)
        }
        var agent = AgentSnapshot(record: nil, transcript: chat.file?.state, terminal: ClaudeTitle(status: .waiting, name: ""),
                                  usage: ClaudeUsage(), arguments: arguments)
        agent?.sessionID = AISessionMatch.resumed(.claude, arguments: arguments)
        agent?.cwd = cwd
        agent?.transcriptPath = chat.file?.url.path
        return agent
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
        // The same screen says the same.
        if rows != rowsRead { (rowsRead, inUse) = (rows, ModelInUse.claude(onScreen: rows, before: inUse)) }
        return inUse?.model != nil || !fieldIsUp ? inUse : ModelChoice.asked(arguments: arguments).map { ModelInUse(model: $0.model, effort: inUse?.effort ?? $0.effort) }
    }
}

/// One chat's file, read once and then along as Claude writes in it. It can have hundreds of megabytes: everything
/// already in it is read in the background, and what comes meanwhile waits.
@MainActor
final class ClaudeChatFile {
    let url: URL
    private(set) var state = ClaudeTranscriptState()
    /// Nil until all of it was counted.
    private(set) var usage: ClaudeUsage?
    /// The same, with how much its model holds, as last said: it stands while another model is looked up.
    fileprivate var said: ClaudeUsage?

    /// Where reading along goes on; nil while its names are being looked for.
    private var tail: LineTail?
    private var uncounted: [[String: Any]] = []

    private static let words = ClaudeTranscriptState.words + ClaudeUsage.words
    /// At most, in one go on the main thread.
    private static let bite: UInt64 = 8 << 20

    init(_ url: URL, claudeStarted: Date?) {
        self.url = url
        Task { [weak self] in
            // Its name first, which is quick to find near the end; then the count, for which all of it is read.
            let (state, size) = await Task.detached(priority: .userInitiated) { ClaudeTranscriptState.latest(in: url.path) }.value
            guard let self else { return }
            (self.state, tail) = (state, LineTail(at: size))
            var usage = await ChatCounter.shared.count(url, to: size, claudeStarted: claudeStarted)
            // One that came both ways counts once: an answer has an id.
            for line in uncounted { usage.ingest(line) }
            (self.usage, uncounted) = (usage, [])
        }
    }

    func readOn() {
        // Gone for a moment (its folder is being moved): it goes on from here when it's back.
        guard var tail, let size = LineTail.size(of: url.path) else { return }
        if size < tail.offset { tail = LineTail() } // written anew
        tail.read(url.path, to: min(size, tail.offset + Self.bite)) { line, _ in
            guard let line = TranscriptLine.object(line, with: Self.words) else { return }
            state.ingest(line)
            if usage == nil { uncounted.append(line) } else { usage?.ingest(line) }
        }
        self.tail = tail
    }
}

/// Counts what chats used, one after the other: many can open at once as Shannon does.
private actor ChatCounter {
    static let shared = ChatCounter()

    func count(_ url: URL, to end: UInt64, claudeStarted: Date?) -> ClaudeUsage {
        var usage = ClaudeUsage(processStart: claudeStarted), tail = LineTail()
        tail.read(url.path, to: end) { line, _ in usage.ingest(line: line) }
        tail.readRest { usage.ingest(line: $0) }
        return usage
    }
}

/// How much a chat's model can hold, by Claude's own files, for a chat that doesn't say. Read again once a minute.
@MainActor
private final class MemorySizes {
    private var known: (model: String, last: Int?, catalog: Int?, at: Date)?
    private var reading = false
    /// Counts the Claudes: what was read for one before isn't for this one.
    private var round = 0

    func forget() {
        known = nil
        round += 1
    }

    /// What a chat used, with that in it; nil while either isn't known.
    func usage(of chat: ClaudeChatFile, in folder: String?) -> ClaudeUsage? {
        guard var usage = chat.usage else { return nil }
        if usage.declaredWindow == nil || usage.declaredWindowIsGuess, let model = usage.model, let folder {
            if known.map({ $0.model != model || $0.at.timeIntervalSinceNow < -60 }) ?? true { read(model, in: folder) }
            guard let known, known.model == model else { return chat.said }
            (usage.lastUsedWindow, usage.catalogWindow) = (known.last, known.catalog)
        }
        chat.said = usage
        return usage
    }

    /// In the background: the files are long, and every open chat reads them (16 at once froze Shannon).
    private func read(_ model: String, in folder: String) {
        if reading { return }
        reading = true
        let asked = round
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                (last: (try? Data(contentsOf: ClaudeHome.state)).flatMap { ClaudeFiles.window(of: model, lastUsedIn: folder, claudeJSON: $0) },
                 catalog: ClaudeHome.modelCatalog().flatMap { ClaudeFiles.window(of: model, inCatalog: $0) })
            }.value
            reading = false
            if asked == round { known = (model, found.last, found.catalog, .now) }
        }
    }
}
