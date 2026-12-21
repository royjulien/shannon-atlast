import Foundation

/// Runs helper tools (tmux, ps). Not tied to the main actor, so tmux can be asked
/// from a background queue while polling.
enum Shell {
    /// stdout of a successful run, nil if it couldn't start, exited non-zero, or took more
    /// than `timeout` seconds (then it's stopped): a stuck tmux server must not freeze the
    /// app, and `tmux has-session` is asked on the main thread.
    @discardableResult
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 5,
                    in directory: String? = nil, environment: [String: String]? = nil) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        if let directory { p.currentDirectoryURL = URL(fileURLWithPath: directory) }
        if let environment { p.environment = environment }
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        // Read while it runs, so a long output can't fill the pipe and stall it.
        final class Box: @unchecked Sendable { var data = Data() }
        let out = Box()
        let read = DispatchGroup()
        read.enter()
        DispatchQueue.global(qos: .utility).async {
            out.data = pipe.fileHandleForReading.readDataToEndOfFile()
            read.leave()
        }
        guard read.wait(timeout: .now() + timeout) == .success else {
            p.terminate()
            return nil
        }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(decoding: out.data, as: UTF8.self)
    }

    /// GUI apps get a minimal PATH; look in the usual places.
    static func which(_ tool: String) -> String? {
        ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
            .map { "\($0)/\(tool)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
