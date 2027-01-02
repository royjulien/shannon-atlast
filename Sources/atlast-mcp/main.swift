// atlast-mcp: the command Claude Code runs. It starts Atlast if needed, then relays
// MCP messages between Claude Code (stdin/stdout) and the app (a Unix socket).
import Foundation

// Inside Shannon, a dev or test instance keeps Atlast in a folder of its own (ATLAST_SUPPORT_DIR).
let socketPath = ProcessInfo.processInfo.environment["ATLAST_SUPPORT_DIR"].map { $0 + "/atlast.sock" }
    ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Atlast/atlast.sock").path

func connectSocket() -> Int32? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(socketPath.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        raw.copyBytes(from: bytes)
        raw[bytes.count] = 0
    }
    let length = socklen_t(MemoryLayout<sockaddr_un>.size)
    let result = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, length) }
    }
    if result == 0 { return fd }
    close(fd)
    return nil
}

func writeAll(_ fd: Int32, _ data: Data) -> Bool {
    data.withUnsafeBytes { raw in
        var offset = 0
        while offset < raw.count {
            let n = write(fd, raw.baseAddress! + offset, raw.count - offset)
            if n <= 0 { return false }
            offset += n
        }
        return true
    }
}

// `atlast-mcp open <url>`: a program in one of Shannon's shells opens a page. Says who asks (the process
// that ran it), so the page can say which chat it's for. Fails if the app can't take it; the caller then
// opens it the usual way.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "open" {
    guard let socketFD = connectSocket() else { exit(1) }
    let ask: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "atlast/open",
                              "params": ["url": CommandLine.arguments[2], "pid": Int(getppid()), "cwd": FileManager.default.currentDirectoryPath]]
    guard let data = try? JSONSerialization.data(withJSONObject: ask), writeAll(socketFD, data + Data([10])) else { exit(1) }
    var limit = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(socketFD, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    var reply = [UInt8](repeating: 0, count: 4096)
    let n = read(socketFD, &reply, reply.count)
    let answer = n > 0 ? (try? JSONSerialization.jsonObject(with: Data(reply[0..<n]))) as? [String: Any] : nil
    exit((answer?["result"] as? [String: Any])?["opened"] as? Bool == true ? 0 : 1)
}

var fd = connectSocket()
if fd == nil {
    // Launch the app this tool ships inside (…/Atlast.app/Contents/MacOS/atlast-mcp), in the background.
    let appURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = appURL.pathExtension == "app" ? ["-g", appURL.path] : ["-g", "-b", "app.atlast.browser"]
    try? open.run()
    open.waitUntilExit()
    for _ in 0..<75 where fd == nil {
        usleep(200_000)
        fd = connectSocket()
    }
}
guard let socketFD = fd else {
    FileHandle.standardError.write(Data("Shannon is not running and could not be started.\n".utf8))
    exit(1)
}

// Tell the app which project this session belongs to.
let hello: [String: Any] = [
    "jsonrpc": "2.0", "method": "atlast/hello",
    "params": ["cwd": FileManager.default.currentDirectoryPath, "pid": Int(getppid())],
]
if let data = try? JSONSerialization.data(withJSONObject: hello) {
    _ = writeAll(socketFD, data + Data([10]))
}

// stdin -> app
Thread.detachNewThread {
    while true {
        let data = FileHandle.standardInput.availableData
        if data.isEmpty || !writeAll(socketFD, data) { break }
    }
    shutdown(socketFD, SHUT_WR)
    exit(0)
}

// app -> stdout
var buffer = [UInt8](repeating: 0, count: 65536)
while true {
    let n = read(socketFD, &buffer, buffer.count)
    if n <= 0 { exit(0) }
    FileHandle.standardOutput.write(Data(buffer[0..<n]))
}
