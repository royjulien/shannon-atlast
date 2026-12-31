import Foundation

/// The commands your AIs left running, and which of them look stuck: for half an hour nothing printed, no work done and
/// nobody on the line. A search that waits for words nobody will type stays like that for good, and keeps the Mac awake.
/// Shannon only says so: you stop it, or not.
public struct QuietCommands: Equatable, Sendable {
    /// A process, and when it started: macOS uses its numbers again.
    public struct Key: Hashable, Sendable {
        public let pid: Int32
        public let started: TimeInterval
        public init(pid: Int32, started: TimeInterval) { self.pid = pid; self.started = started }
    }

    /// What shows that a command goes on.
    public struct Signs: Equatable, Sendable {
        /// The processor time each of its processes has used.
        public var work: [Int32: UInt64]
        /// How much it printed.
        public var printed: UInt64
        /// It's a server, or it's connected to something: what it waits for can still come.
        public var talks: Bool
        /// It waits for a set time (`sleep`), which comes by itself.
        public var sleeps: Bool
        public init(work: [Int32: UInt64], printed: UInt64, talks: Bool = false, sleeps: Bool = false) {
            self.work = work; self.printed = printed; self.talks = talks; self.sleeps = sleeps
        }
    }

    public static let after: TimeInterval = 30 * 60

    private struct Seen: Equatable, Sendable { var signs: Signs, since: TimeInterval }
    private var seen: [Key: Seen] = [:]
    /// You said to keep waiting for it.
    private var kept: Set<Key> = []

    public init() {}

    /// `time`: of a clock that stops while the Mac sleeps, as the commands do.
    public mutating func look(_ now: [Key: Signs], at time: TimeInterval) {
        for (key, signs) in now {
            if signs.talks || signs.sleeps || seen[key]?.signs != signs { seen[key] = Seen(signs: signs, since: time) }
        }
        seen = seen.filter { now[$0.key] != nil }
        kept.formIntersection(now.keys)
    }

    public func quiet(_ key: Key, at time: TimeInterval) -> TimeInterval { seen[key].map { max(0, time - $0.since) } ?? 0 }

    public func looksStuck(_ key: Key, at time: TimeInterval) -> Bool { !kept.contains(key) && quiet(key, at: time) >= Self.after }

    public mutating func keepWaiting(_ key: Key) { if seen[key] != nil { kept.insert(key) } }

    /// "30 minutes", "2 hours".
    public static func words(_ time: TimeInterval) -> String {
        let minutes = Int(time / 60), hours = minutes / 60
        return minutes < 1 ? "a moment" : minutes < 60 ? "\(minutes) minute\(minutes == 1 ? "" : "s")" : "\(hours) hour\(hours == 1 ? "" : "s")"
    }
}

/// What macOS and a helper's own conversation say about a command nobody listed.
public enum CommandLineWords {
    /// The command itself, out of what Claude Code starts its shell with: "source …/snapshot.sh && … && eval 'npm test' < /dev/null && pwd -P >| …".
    public static func command(in arguments: [String]) -> String? {
        guard let line = arguments.last, let start = line.range(of: "&& eval ") else { return nil }
        var rest = line[start.upperBound...]
        for end in [" \\< /dev/null", " < /dev/null", " && pwd -P >| "] { if let cut = rest.range(of: end, options: .backwards) { rest = rest[..<cut.lowerBound] } }
        var text = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > 1, let quote = text.first, "'\"".contains(quote), text.last == quote {
            text = String(text.dropFirst().dropLast()).replacingOccurrences(of: "'\"'\"'", with: "'").replacingOccurrences(of: "'\\''", with: "'")
        }
        return text.isEmpty ? nil : text
    }

    /// The command that got this number (its output file's name), in a helper's conversation: the call, then the result
    /// that names the number.
    public static func shell(_ task: String, in transcript: Data) -> ClaudeShell? {
        let mark = Data("\"\(task)\"".utf8)
        guard transcript.range(of: mark) != nil else { return nil }
        var calls: [String: ClaudeShell] = [:]
        for line in transcript.split(separator: UInt8(ascii: "\n")) {
            let isCall = line.range(of: Data("\"Bash\"".utf8)) != nil
            guard isCall || line.range(of: mark) != nil, let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let blocks = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            let time = (object["timestamp"] as? String).flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }
            for block in blocks {
                if block["type"] as? String == "tool_use", block["name"] as? String == "Bash", let id = block["id"] as? String, let input = block["input"] as? [String: Any] {
                    let command = input["command"] as? String ?? "", said = input["description"] as? String ?? ""
                    calls[id] = ClaudeShell(id: id, description: said.isEmpty ? command : said, command: command, startedAt: time)
                } else if (object["toolUseResult"] as? [String: Any])?["backgroundTaskId"] as? String == task, let id = block["tool_use_id"] as? String, var shell = calls[id] {
                    shell.taskID = task
                    shell.outputFile = ClaudeUsage.outputFile(in: block["content"])
                    if let time { shell.startedAt = time }
                    return shell
                }
            }
        }
        return nil
    }
}
