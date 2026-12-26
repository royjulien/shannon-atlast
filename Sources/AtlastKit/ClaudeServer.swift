import Foundation

/// Listens on a Unix socket that only this user can open. Each connection is one Claude session.
@MainActor
final class ClaudeServer {
    static let socketPath = Atlast.support.appending(path: "atlast.sock").path

    private weak var browser: Browser?
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var connections: [Int32: Connection] = [:]
    /// The socket file as we made it. Another copy of the app that starts replaces it, and leaves nothing
    /// behind when it quits: no Claude could reach us again until a restart.
    private var inode: UInt64?
    private var watch: Timer?

    init(browser: Browser) { self.browser = browser }

    func start() {
        listen()
        watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepListening() }
        }
        watch?.tolerance = 1
        rests = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.restIdleTabs() }
        }
        rests?.tolerance = 10
    }

    private var rests: Timer?

    /// How long a chat is idle before its tabs rest: soon after its turn ends in Shannon, where that's known;
    /// for a Claude elsewhere, which says only when it uses the browser, after a longer quiet.
    static var restAfter: (turnOver: TimeInterval, quiet: TimeInterval) {
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["SHANNON_TAB_REST"].flatMap(Double.init) { return (test, test) }
        #endif
        return (120, 600)
    }

    private func restIdleTabs() {
        guard let browser else { return }
        for session in browser.sessions where !session.resting && !session.tabs.isEmpty && session.isDone {
            let wait = session.caller != nil ? Self.restAfter.turnOver : Self.restAfter.quiet
            guard Date.now.timeIntervalSince(session.lastCall) > wait else { continue }
            session.resting = true
            session.tabs.forEach { Offscreen.rest($0.webView) }
        }
    }

    /// Takes the socket back if it's gone or someone else's. Claudes already connected aren't affected.
    private func keepListening() {
        guard inode == nil || Self.currentInode != inode else { return }
        NSLog("Atlast: the Claude socket was replaced or removed; listening again")
        acceptSource?.cancel()
        acceptSource = nil
        inode = nil
        listen()
    }

    private static var currentInode: UInt64? {
        var info = stat()
        return lstat(socketPath, &info) == 0 ? UInt64(info.st_ino) : nil
    }

    private func listen() {
        let folder = (Self.socketPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        unlink(Self.socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(Self.socketPath.utf8)
        // A socket's path holds 103 bytes: past that, no connector rather than a crash.
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); return }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, length) }
        }
        guard bound == 0, Darwin.listen(fd, 64) == 0 else { close(fd); return }
        chmod(Self.socketPath, 0o600)
        listenFD = fd
        inode = Self.currentInode

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.acceptConnection() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        acceptSource = source
    }

    private func acceptConnection() {
        let fd = accept(listenFD, nil, nil)
        guard fd >= 0, let browser else { return }
        // Refused when the other side is already gone; main.swift covers that.
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let session = browser.startSession()
        let connection = Connection(fd: fd, session: session, browser: browser) { [weak self] in
            self?.connections[fd] = nil
        }
        connections[fd] = connection
    }
}

@MainActor
final class Connection {
    private let fd: Int32
    private let session: Session
    private weak var browser: Browser?
    private let onClose: () -> Void
    private var source: DispatchSourceRead?
    private var buffer = Data()

    init(fd: Int32, session: Session, browser: Browser, onClose: @escaping () -> Void) {
        self.fd = fd
        self.session = session
        self.browser = browser
        self.onClose = onClose
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.readAvailable() }
        }
        source.resume()
        self.source = source
    }

    private func readAvailable() {
        var chunk = [UInt8](repeating: 0, count: 65536)
        let n = read(fd, &chunk, chunk.count)
        guard n > 0 else { disconnect(); return }
        buffer.append(contentsOf: chunk[0..<n])
        while let newline = buffer.firstIndex(of: 10) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                handle(message)
            }
        }
    }

    private func disconnect() {
        source?.cancel()
        source = nil
        close(fd)
        session.end()
        onClose()
    }

    private func handle(_ message: [String: Any]) {
        let id = message["id"]
        let params = message["params"] as? [String: Any] ?? [:]
        switch message["method"] as? String {
        case "atlast/hello":
            if let cwd = params["cwd"] as? String, cwd != "/" {
                session.name = URL(fileURLWithPath: cwd).lastPathComponent
            }
            session.caller = ClaudeCaller(pid: Int32(truncatingIfNeeded: params["pid"] as? Int ?? 0), folder: params["cwd"] as? String)
        case "atlast/open":
            // A program started in a chat opens a page (Resources/open-in-atlast). Answered at once: the
            // asker, still waiting, is how we know which chat it came from.
            let url = (params["url"] as? String).flatMap(URL.init(string:))
            let caller = ClaudeCaller(pid: Int32(truncatingIfNeeded: params["pid"] as? Int ?? 0), folder: params["cwd"] as? String)
            let opened = url.map { AppState.shared.openPage?($0, caller) ?? false } ?? false
            reply(id, ["opened": opened])
        case "initialize":
            if let client = params["clientInfo"] as? [String: Any], let name = client["name"] as? String {
                session.client = name
                if session.name == "Claude session" {
                    session.name = name.lowercased().contains("claude-ai") ? "Claude" : name
                }
            }
            reply(id, [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "atlast", "version": "0.2"],
                "instructions": ClaudeTools.instructions,
            ])
        case "ping":
            reply(id, [String: Any]())
        case "tools/list":
            reply(id, ["tools": ClaudeTools.definitions])
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            Task { [weak self] in
                guard let self, let browser = self.browser else { return }
                let result = await ClaudeTools.call(name, arguments, session: self.session, browser: browser)
                self.reply(id, result)
            }
        default:
            if id != nil {
                send(["jsonrpc": "2.0", "id": id!, "error": ["code": -32601, "message": "Method not found"]])
            }
        }
    }

    private func reply(_ id: Any?, _ result: [String: Any]) {
        guard let id else { return }
        send(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func send(_ object: [String: Any]) {
        // Gone: its number may already belong to something else, a new terminal even.
        guard source != nil, var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(10)
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let n = write(fd, raw.baseAddress! + offset, raw.count - offset)
                if n <= 0 { return }
                offset += n
            }
        }
    }
}
