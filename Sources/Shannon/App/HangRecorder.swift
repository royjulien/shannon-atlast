import Foundation

/// Records what the app was doing when it stops answering. A background thread asks the
/// main thread for a reply every second; after 4 seconds without one, it runs `sample` on
/// the app (5 seconds, every thread's stack) into `~/Library/Logs/Shannon/`, once per hang.
/// macOS doesn't sample hangs of apps outside the App Store, and a force-quit leaves no
/// crash report, so without this a freeze leaves nothing to go on.
final class HangRecorder: @unchecked Sendable {
    static let shared = HangRecorder()
    static var folder: URL {
        if let test = ProcessInfo.processInfo.environment["SHANNON_SUPPORT_DIR"] { // a test instance
            return URL(fileURLWithPath: test).appendingPathComponent("Logs", isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Shannon", isDirectory: true)
    }
    private let lock = NSLock()
    /// In uptime, which stops while the Mac sleeps: an app asleep isn't hung.
    private var lastReply = ProcessInfo.processInfo.systemUptime
    private var started = false

    func start() {
        lock.lock(); defer { lock.unlock() }
        guard !started else { return }
        started = true
        let thread = Thread { [self] in watch() }
        thread.name = "Shannon hang recorder"
        thread.qualityOfService = .utility
        thread.start()
    }

    private func watch() {
        // A hang is sampled at 4 s, and again at 30 s if it's still going: the same place
        // both times means a loop that won't end, not just slow work.
        var recorded: [TimeInterval] = []
        while true {
            DispatchQueue.main.async { [self] in
                lock.lock(); lastReply = ProcessInfo.processInfo.systemUptime; lock.unlock()
            }
            Thread.sleep(forTimeInterval: 1)
            lock.lock(); let silent = ProcessInfo.processInfo.systemUptime - lastReply; lock.unlock()
            if silent < 2 { recorded = [] }
            if let at = [4.0, 30.0].first(where: { silent >= $0 && !recorded.contains($0) }) {
                recorded.append(at)
                record(silentFor: silent)
            }
        }
    }

    private func record(silentFor silent: TimeInterval) {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let file = Self.folder.appendingPathComponent("hang-\(Self.stamp.string(from: Date())).txt")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let header = "Shannon \(version): the main thread didn't answer for \(Int(silent)) s.\n\n"
        fm.createFile(atPath: file.path, contents: Data(header.utf8))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
        p.arguments = [String(ProcessInfo.processInfo.processIdentifier), "5", "-mayDie", "-file", file.path + ".sample"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return }
        p.waitUntilExit()
        // One file: the header, then the sample.
        if let sample = fm.contents(atPath: file.path + ".sample"), let h = FileHandle(forWritingAtPath: file.path) {
            h.seekToEndOfFile(); h.write(sample); try? h.close()
            try? fm.removeItem(atPath: file.path + ".sample")
        }
        Self.keep(10, "hang-", in: Self.folder)
    }

    /// Removes a folder's older logs of a kind: their names sort by when they were made.
    static func keep(_ count: Int, _ prefix: String, in folder: URL) {
        let old = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(prefix) }.sorted().dropLast(count)
        old.forEach { try? FileManager.default.removeItem(at: folder.appendingPathComponent($0)) }
    }

    static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f
    }()
}
