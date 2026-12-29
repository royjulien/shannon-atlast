import Darwin
import Foundation

/// The program at the other end of a local connection, as the Mac tells it, not as the program does: which chat it's
/// in decides whose sign-ins it browses with.
struct SocketPeer {
    let pid: pid_t
    /// The program that started it: the AI, or a tool that opens a page.
    let parent: pid_t
    let folder: String?

    init?(_ fd: Int32) {
        var pid: pid_t = 0, size = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let infoSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, infoSize) == infoSize else { return nil }
        self.pid = pid
        parent = pid_t(info.pbi_ppid)
        var paths = proc_vnodepathinfo()
        let pathsSize = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        folder = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &paths, pathsSize) != pathsSize ? nil
            : withUnsafePointer(to: &paths.pvi_cdir.vip_path) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
    }
}

/// One line after another, both ways, over a connected socket. What's sent waits on a thread of its own: a program that
/// stops reading holds up nobody else.
@MainActor
final class LineSocket {
    /// Longer than this, a line isn't one of ours; and more than this unread, nobody's reading.
    nonisolated static let longestLine = 32 << 20, mostUnread = 256 << 20

    private let fd: Int32
    private let sending = DispatchQueue(label: "Shannon answers an AI")
    private var source: DispatchSourceRead?
    private var buffer = Data()
    private var unread = 0
    private let line: (Data) -> Void
    private let closed: () -> Void

    init(_ fd: Int32, line: @escaping (Data) -> Void, closed: @escaping () -> Void) {
        self.fd = fd
        self.line = line
        self.closed = closed
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.readAvailable() }
        }
        // Its number is free for another connection only once nothing here can use it any more.
        source.setCancelHandler { [sending] in sending.async { Darwin.close(fd) } }
        source.resume()
        self.source = source
    }

    private func readAvailable() {
        var chunk = [UInt8](repeating: 0, count: 65536)
        let n = read(fd, &chunk, chunk.count)
        guard n > 0 else { return n < 0 && errno == EINTR ? () : close() }
        // Only what's new can hold the end of a line.
        guard let last = chunk[..<n].lastIndex(of: 10) else {
            buffer.append(contentsOf: chunk[..<n])
            return buffer.count > Self.longestLine ? close() : ()
        }
        buffer.append(contentsOf: chunk[...last])
        let lines = buffer.split(separator: 10)
        buffer = Data(chunk[(last + 1)..<n])
        for one in lines where source != nil { line(one) }
    }

    func send(_ data: Data) {
        guard source != nil else { return }
        guard unread + data.count <= Self.mostUnread else { return close() }
        unread += data.count
        sending.async { [fd, weak self] in
            data.withUnsafeBytes { raw in
                var offset = 0
                while offset < raw.count {
                    let n = write(fd, raw.baseAddress! + offset, raw.count - offset)
                    if n < 0, errno == EINTR { continue }
                    if n <= 0 { return }
                    offset += n
                }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.unread -= data.count } }
        }
    }

    func close() {
        guard let source else { return }
        self.source = nil
        shutdown(fd, SHUT_RDWR) // whatever waits to be sent stops waiting
        source.cancel()
        closed()
    }
}
