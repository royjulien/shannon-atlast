import Foundation

/// Runs other programs (tmux, ps, git, claude). Not tied to the main actor, so they can be
/// asked from a background queue while polling.
enum Shell {
    struct Output: Sendable {
        /// Nil when it couldn't start or took too long.
        var status: Int32?
        var out = ""
        /// What it said on the side: progress, and why it failed.
        var said = ""
        var ok: Bool { status == 0 }
    }

    /// Runs a program to its end, with nothing or `input` to read. Past `timeout` seconds it's stopped: with
    /// `lateCounts`, what it printed by then and how it ended are still its answer.
    static func output(of path: String, _ args: [String], in folder: String? = nil, environment: [String: String]? = nil,
                       input: String? = nil, timeout: TimeInterval, lateCounts: Bool = false) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        if let folder { process.currentDirectoryURL = URL(fileURLWithPath: folder) }
        if let environment { process.environment = environment }
        let out = Pipe(), err = Pipe(), inlet = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = input == nil ? FileHandle.nullDevice : inlet
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch { return Output(said: error.localizedDescription) }
        // Both read while it runs, so neither fills up and stalls it.
        let printed = Reading(out), said = Reading(err)
        if let input {
            DispatchQueue.global(qos: .userInitiated).async {
                // It may be gone already: writing to it then must not take the app down (SIGPIPE).
                _ = fcntl(inlet.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                try? inlet.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                try? inlet.fileHandleForWriting.close()
            }
        }
        if ended.wait(timeout: .now() + timeout) != .success {
            process.terminate()
            guard lateCounts else { return Output(said: "It took too long.") }
            ended.wait()
        }
        // A program it started and left behind can hold its output open: what's there by now is enough.
        let enough = DispatchTime.now() + 2
        return Output(status: process.terminationStatus, out: printed.text(by: enough), said: said.text(by: enough))
    }

    /// Talks to a program that answers while it's listened to: says `words`, and has what it wrote once `enough` says so,
    /// it ended, or `timeout` seconds went by. Then it's stopped.
    static func converse(_ path: String, _ args: [String], environment: [String: String]? = nil, saying words: String,
                         timeout: TimeInterval, until enough: (String) -> Bool) -> String {
        let process = Process(), inlet = Pipe(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        if let environment { process.environment = environment }
        (process.standardInput, process.standardOutput, process.standardError) = (inlet, out, FileHandle.nullDevice)
        do { try process.run() } catch { return "" }
        let end = inlet.fileHandleForWriting, from = out.fileHandleForReading.fileDescriptor
        _ = fcntl(end.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? end.write(contentsOf: Data(words.utf8))
        var said = Data()
        let late = Date(timeIntervalSinceNow: timeout)
        var room = [UInt8](repeating: 0, count: 16_384)
        while case let left = late.timeIntervalSinceNow, left > 0 {
            var wait = pollfd(fd: from, events: Int16(POLLIN), revents: 0)
            guard poll(&wait, 1, Int32(left * 1000) + 1) > 0, case let count = read(from, &room, room.count), count > 0 else { break }
            said.append(contentsOf: room[..<count])
            if enough(String(decoding: said, as: UTF8.self)) { break }
        }
        try? end.close()
        process.terminate()
        return String(decoding: said, as: UTF8.self)
    }

    /// All that comes out of a pipe, read on the side.
    private final class Reading: @unchecked Sendable {
        private var data = Data()
        private let done = DispatchSemaphore(value: 0)

        init(_ pipe: Pipe) {
            DispatchQueue.global(qos: .userInitiated).async {
                self.data = pipe.fileHandleForReading.readDataToEndOfFile()
                self.done.signal()
            }
        }

        func text(by time: DispatchTime) -> String { done.wait(timeout: time) == .success ? String(decoding: data, as: UTF8.self) : "" }
    }

    /// stdout of a successful run, nil if it couldn't start, exited non-zero, or took more
    /// than `timeout` seconds (then it's stopped): a stuck tmux server must not freeze the
    /// app, and `tmux has-session` is asked on the main thread.
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 5,
                    in directory: String? = nil, environment: [String: String]? = nil, input: String? = nil) -> String? {
        let done = output(of: path, args, in: directory, environment: environment, input: input, timeout: timeout)
        return done.ok ? done.out : nil
    }

    /// Where a program is. An app opened from the Dock isn't told of Homebrew's folders, so they're looked in first.
    static func path(of program: String) -> String? {
        for folder in ["/opt/homebrew", "/usr/local", "/usr", ""] {
            let file = folder + "/bin/" + program
            if access(file, X_OK) == 0 { return file }
        }
        return nil
    }
}
