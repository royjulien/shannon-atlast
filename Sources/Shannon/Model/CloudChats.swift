import Foundation
import ShannonCore
import SwiftTerm
import UniformTypeIdentifiers

/// Chats that run on their AI's own computers (`CloudChat`). Nothing of them is in a terminal: each message goes
/// through the AI's own app, and what it prints is kept in the chat's file (`CloudLog`), which Chat reads through
/// a copy in Claude Code's format, as it does any other AI's.
///
/// ChatGPT's app stays with a message until it's answered, writing to that file by itself: quit Shannon and it
/// goes on, and the answer is there when Shannon is back. Claude's app only hands the message over.
@MainActor @Observable
final class CloudChats {
    static let shared = CloudChats()
    @ObservationIgnored weak var model: AppModel?

    private struct Live {
        var log: CloudLog
        var offset: UInt64 = 0
        var tail = Data()
        /// Messages for once it has answered (ChatGPT takes one at a time).
        var queue: [Message] = []
        var pid: pid_t = 0
        var stopped = false
        var following = false
    }
    struct Message: Equatable { var text: String; var images: [URL] = [] }

    private var live: [UUID: Live] = [:]
    /// What the cloud has of each folder's project.
    private(set) var copies: [String: CloudChat.Copy] = [:]

    // MARK: What a chat can do

    /// This AI has a cloud, and you're signed in to it with your subscription: an API key doesn't open it.
    func offers(_ ai: AIProvider) -> Bool { CloudChat.ais.contains(ai) && AIAccounts.shared.status(ai) == .subscription }

    func isNew(_ chat: CloudChat) -> Bool { live[chat.id].map { $0.log.firstPrompt == nil && !$0.log.running } ?? true }
    func session(_ chat: CloudChat) -> String? { live[chat.id]?.log.session }
    func note(_ chat: CloudChat) -> String? { live[chat.id]?.log.note }
    /// Why the last message didn't go.
    func trouble(_ chat: CloudChat) -> String? { live[chat.id]?.log.unsent?.reason }
    /// What it last did was an answer, here in the chat.
    func answers(_ chat: CloudChat) -> Bool { chat.ai != .claude && trouble(chat) == nil && live[chat.id]?.stopped != true }
    func waiting(_ chat: CloudChat) -> [String] { live[chat.id]?.queue.map(\.text) ?? [] }

    /// Its page, where it has one.
    func page(_ chat: CloudChat) -> URL? {
        guard chat.ai == .claude, let id = session(chat) else { return nil }
        return URL(string: "https://claude.ai/code/\(id)")
    }

    /// Why these files can't go with a message; nil when they can.
    func refuses(_ files: [URL], _ chat: CloudChat) -> String? {
        guard !files.isEmpty else { return nil }
        if chat.ai == .claude { return "Files on this Mac can’t go to Claude’s cloud from here. Add them on its page." }
        return files.allSatisfy { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true } ? nil : "Only images can go to \(chat.ai.name)’s cloud."
    }

    /// Looks at what GitHub has of a folder's project.
    func look(at folder: String) async {
        let copy = await Task.detached { () -> CloudChat.Copy in
            func git(_ args: String...) -> String? { GitTools.look(args, in: folder) }
            guard let remote = git("remote", "get-url", "origin") else { return .none }
            return .of(remote: remote, status: git("status", "--porcelain"), unpushed: git("log", "--oneline", "-1", "HEAD", "--not", "--remotes"))
        }.value
        if copies[folder] != copy { copies[folder] = copy }
    }

    // MARK: Its files

    private static let folder = LayoutStore.default().url.deletingLastPathComponent().appending(path: "cloud")
    private static func file(_ chat: CloudChat, _ kind: String) -> URL { folder.appending(path: "\(chat.id.uuidString).\(kind)") }
    /// What was sent and what came back, in the app's own words.
    private static func events(_ chat: CloudChat) -> URL { file(chat, "events") }
    /// The same as Chat reads it: made again from the events each time Shannon opens.
    private static func transcript(_ chat: CloudChat) -> URL { file(chat, "jsonl") }

    private static func append(_ lines: [String], to url: URL) {
        guard !lines.isEmpty else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        // Opened to append: ChatGPT's app writes to the same file.
        let fd = open(url.path, O_WRONLY | O_APPEND)
        guard fd >= 0 else { return }
        try? FileHandle(fileDescriptor: fd, closeOnDealloc: true).write(contentsOf: Data((lines.joined(separator: "\n") + "\n").utf8))
    }

    // MARK: Opening

    /// As Shannon opens: the conversation as it was, and what came since.
    func bringBack(_ chat: CloudChat, in pane: UUID) {
        guard live[chat.id] == nil else { return publish(chat) }
        try? FileManager.default.removeItem(at: Self.transcript(chat))
        var it = Live(log: CloudLog(ai: chat.ai))
        read(&it, chat, again: true)
        live[chat.id] = it
        if it.log.running {
            // Still being answered: that's news when it's done.
            model?.askedAtStart.insert(pane)
            if it.pid > 0, Self.isOurs(it.pid) { follow(chat) }
            else { finish(chat, reason: "Shannon was closed before it was sent.") }
        }
        publish(chat)
    }

    private static func isOurs(_ pid: pid_t) -> Bool { ProcessInspector.arguments(of: pid)?.contains("--cloud") == true }

    // MARK: Sending

    func send(_ text: String, images: [URL] = [], in chat: CloudChat) {
        if live[chat.id] == nil { live[chat.id] = Live(log: CloudLog(ai: chat.ai)) }
        guard live[chat.id]?.log.running == false else { live[chat.id]?.queue.append(Message(text: text, images: images)); return }
        write([CloudLog.sent(text, at: Date())], chat)
        live[chat.id]?.stopped = false
        live[chat.id]?.pid = 0
        guard let program = AIAccounts.find(chat.ai) else { return finish(chat, reason: "\(chat.ai.appName) isn’t on this Mac any more.") }
        let folder = model?.cloudFolder(chat) ?? NSHomeDirectory()
        guard FileManager.default.fileExists(atPath: folder) else { return finish(chat, reason: "The project’s folder isn’t there any more.") }
        let session = session(chat)
        let arguments = CloudChat.arguments(chat.ai, message: text, images: images.map(\.path), session: session)
        if chat.ai == .openai { return answer(chat, program, arguments, in: folder) }
        let environment = Self.environment(for: program)
        Task {
            let line = await Task.detached { () -> (taken: CloudChat.Started?, reason: String) in
                guard let session else { return Self.start(program, arguments, in: folder, environment) }
                let done = Shell.output(of: program, arguments, in: folder, environment: environment, timeout: 120)
                let said = (try? JSONSerialization.jsonObject(with: Data(done.out.utf8))) as? [String: Any]
                if done.ok, said?["ok"] as? Bool != false { return (.init(session: session), "") }
                return (nil, said?["error"] as? String ?? CloudChat.reason(.claude, printed: done.said + "\n" + done.out))
            }.value
            if let taken = line.taken { write([CloudLog.taken(taken, at: Date())], chat) }
            finish(chat, reason: line.taken == nil ? line.reason : nil)
            if session == nil, line.taken != nil { model?.showCloudPage(chat, asked: false) }
        }
    }

    /// ChatGPT's app, writing the answer to the chat's file as it comes.
    private func answer(_ chat: CloudChat, _ program: String, _ arguments: [String], in folder: String) {
        let process = Process(), said = Self.file(chat, "err")
        FileManager.default.createFile(atPath: said.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let out = open(Self.events(chat).path, O_WRONLY | O_APPEND)
        guard out >= 0, let errors = try? FileHandle(forWritingTo: said) else { return finish(chat, reason: "Shannon can’t write in its own folder.") }
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        process.environment = Self.environment(for: program)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle(fileDescriptor: out, closeOnDealloc: true)
        process.standardError = errors
        do { try process.run() } catch { return finish(chat, reason: error.localizedDescription) }
        live[chat.id]?.pid = process.processIdentifier
        Self.append([#"{"shannon":"pid","pid":\#(process.processIdentifier)}"#], to: Self.events(chat))
        follow(chat)
    }

    /// Reads the answer as it's written, until the app is gone.
    private func follow(_ chat: CloudChat) {
        guard live[chat.id]?.following == false else { return }
        live[chat.id]?.following = true
        Task {
            while let pid = live[chat.id]?.pid, pid > 0, Self.isOurs(pid) {
                take(chat)
                try? await Task.sleep(for: .milliseconds(400))
            }
            live[chat.id]?.following = false
            let said = (try? String(contentsOf: Self.file(chat, "err"), encoding: .utf8)) ?? ""
            finish(chat, reason: CloudChat.reason(chat.ai, printed: said))
        }
    }

    /// The app is done with the message, one way or the other; the next one goes.
    private func finish(_ chat: CloudChat, reason: String?) {
        guard live[chat.id]?.log.running == true else { return }
        write([CloudLog.ended(reason, stopped: live[chat.id]?.stopped == true, at: Date())], chat)
        live[chat.id]?.pid = 0
        guard let it = live[chat.id] else { return }
        if let unsent = it.log.unsent {
            // Those behind it would go out of order.
            live[chat.id]?.queue = []
            model?.cloudDidNotTake([unsent.text] + it.queue.map(\.text), chat)
        } else if let next = it.queue.first {
            live[chat.id]?.queue.removeFirst()
            send(next.text, images: next.images, in: chat)
        }
    }

    /// Esc: ChatGPT's app stops the answer there too. Claude's has nothing to stop, only a message on its way.
    func stop(_ chat: CloudChat) {
        guard chat.ai == .openai, let pid = live[chat.id]?.pid, pid > 0, Self.isOurs(pid) else { return }
        live[chat.id]?.stopped = true
        kill(pid, SIGINT)
        Task {
            try? await Task.sleep(for: .seconds(10))
            if live[chat.id]?.pid == pid, Self.isOurs(pid) { kill(pid, SIGTERM) }
        }
    }

    // MARK: Reading

    private func write(_ lines: [String], _ chat: CloudChat) {
        Self.append(lines, to: Self.events(chat))
        take(chat)
    }

    private func take(_ chat: CloudChat) {
        guard var it = live[chat.id] else { return }
        guard read(&it, chat, again: false) else { return }
        live[chat.id] = it
        publish(chat)
    }

    /// Takes in what the events file has more of. False: nothing.
    @discardableResult
    private func read(_ it: inout Live, _ chat: CloudChat, again: Bool) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: Self.events(chat)) else { return false }
        defer { try? file.close() }
        try? file.seek(toOffset: it.offset)
        guard let more = try? file.readToEnd(), !more.isEmpty else { return false }
        it.offset += UInt64(more.count)
        it.tail.append(more)
        guard let end = it.tail.lastIndex(of: 10) else { return false } // half a line: once it's whole
        var lines: [String] = []
        let new = it.tail[..<end].split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
        // The app's lines have no date. Read again, they're from when it ended, the next of Shannon's that says.
        var dates: [Date?] = []
        if again {
            var next: Date?
            for line in new.reversed() { next = CloudLog.date(of: line) ?? next; dates.append(next) }
            dates.reverse()
        }
        for (i, line) in new.enumerated() {
            if line.hasPrefix(#"{"shannon":"pid""#) { it.pid = line.firstMatch(of: #/"pid":(\d+)/#).flatMap { pid_t($0.output.1) } ?? 0 }
            lines += it.log.lines(from: line, now: again ? dates[i] : Date())
        }
        it.tail = Data(it.tail[(end + 1)...])
        Self.append(lines, to: Self.transcript(chat))
        return true
    }

    func publish(_ chat: CloudChat) {
        guard let model, let pane = model.pane(ofCloud: chat) else { return }
        let log = live[chat.id]?.log
        var agent = AgentSnapshot(status: log?.running == true ? .busy : .idle, title: log?.title ?? log?.firstPrompt.map(Self.name),
                                  lastPrompt: log?.lastPrompt, sessionID: log?.session)
        agent.ai = chat.ai == .claude ? nil : chat.ai
        agent.cwd = model.cloudFolder(chat)
        if log?.firstPrompt != nil { agent.transcriptPath = Self.transcript(chat).path }
        model.cloudUpdated(pane, agent)
    }

    /// Named after its first message.
    private static func name(_ prompt: String) -> String {
        let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? prompt
        return line.count > 60 ? line.prefix(59).trimmingCharacters(in: .whitespaces) + "…" : line
    }

    // MARK: Running Claude's app

    private static func environment(for program: String) -> [String: String] {
        // Not what a chat Shannon itself was started from left there.
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") || $0.key == "CLAUDE_CONFIG_DIR" }
        env["TERM"] = "xterm-256color"
        env["BROWSER"] = "/usr/bin/true"
        env["PATH"] = ([URL(fileURLWithPath: program).deletingLastPathComponent().path] + AISetup.nodeFolders + ["/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        return env
    }

    /// `claude --cloud "…"`: it only runs in a real terminal, so it gets one nobody sees.
    nonisolated private static func start(_ program: String, _ arguments: [String], in folder: String, _ environment: [String: String]) -> (taken: CloudChat.Started?, reason: String) {
        var size = winsize(ws_row: 50, ws_col: 200, ws_xpixel: 0, ws_ypixel: 0)
        // Off the main thread signals are held back, and what's started here would hold them back too: it couldn't be stopped.
        var none = sigset_t(), before = sigset_t()
        sigemptyset(&none)
        pthread_sigmask(SIG_SETMASK, &none, &before)
        let started = PseudoTerminalHelpers.fork(andExec: program, args: [program] + arguments, env: environment.map { "\($0.key)=\($0.value)" },
                                                         currentDirectory: folder, desiredWindowSize: &size)
        pthread_sigmask(SIG_SETMASK, &before, nil)
        guard let (pid, fd) = started else { return (nil, "It couldn’t start.") }
        var printed = Data(), trust = false, late = false
        let until = Date().addingTimeInterval(120)
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            if Date() > until { late = true; break }
            var watched = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&watched, 1, 500) > 0 else { continue }
            let count = Darwin.read(fd, &buffer, buffer.count)
            guard count > 0 else { break } // it's gone
            printed.append(contentsOf: buffer[..<count])
            // It asks what kind of terminal this is, and waits a moment for the answer.
            if String(decoding: buffer[..<count], as: UTF8.self).contains("\u{1B}[c") { _ = Array("\u{1B}[?62;22c".utf8).withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) } }
            if CloudChat.asksTrust(String(decoding: printed, as: UTF8.self)) { trust = true; break }
        }
        if trust || late { kill(pid, SIGTERM) }
        close(fd)
        var status: Int32 = 0
        // It has the time to end by itself, and no more.
        for _ in 0..<50 where waitpid(pid, &status, WNOHANG) == 0 { usleep(100_000) }
        if kill(pid, 0) == 0 { kill(pid, SIGKILL); waitpid(pid, &status, 0) }
        let text = String(decoding: printed, as: UTF8.self)
        if let started = CloudChat.started(text) { return (started, "") }
        if trust { return (nil, "Claude wants to know first whether you trust this project’s folder. Start a chat here on this Mac, answer it, then send this again.") }
        return (nil, late ? "Claude’s cloud didn’t answer in time." : CloudChat.reason(.claude, printed: text))
    }
}
