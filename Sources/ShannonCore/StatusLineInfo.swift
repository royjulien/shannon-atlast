import Foundation

/// What Claude Code hands its status line, as last saved for a session (see the
/// user's `~/.claude/statusline.sh`): the live model, effort, context and limits.
public struct StatusLineInfo: Equatable, Sendable {
    public struct Limit: Equatable, Sendable {
        public let usedPercent: Double
        public let resetsAt: Date?
    }

    public var model: String?
    public var effort: String?
    public var contextPercent: Double?
    public var contextUsed: Int?
    public var contextSize: Int?
    public var fiveHour: Limit?
    public var sevenDay: Limit?
    public var cwd: String?

    public init() {}

    public static func parse(_ data: Data) -> StatusLineInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func dict(_ o: Any?, _ k: String) -> [String: Any]? { (o as? [String: Any])?[k] as? [String: Any] }
        func num(_ o: Any?) -> Double? { (o as? NSNumber)?.doubleValue }
        var info = StatusLineInfo()
        info.model = dict(obj, "model")?["display_name"] as? String
        info.effort = dict(obj, "effort")?["level"] as? String
        let context = dict(obj, "context_window")
        info.contextSize = (context?["context_window_size"] as? NSNumber)?.intValue
        if let usage = context?["current_usage"] as? [String: Any] {
            let used = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
                .compactMap { (usage[$0] as? NSNumber)?.intValue }.reduce(0, +)
            if used > 0 { info.contextUsed = used }
        }
        info.contextPercent = num(context?["used_percentage"])
            ?? both(info.contextUsed, info.contextSize).flatMap { p in p.1 > 0 ? Double(p.0) * 100 / Double(p.1) : nil }
        func limit(_ name: String) -> Limit? {
            guard let l = dict(dict(obj, "rate_limits"), name), let used = num(l["used_percentage"]) else { return nil }
            return Limit(usedPercent: used, resetsAt: num(l["resets_at"]).map { Date(timeIntervalSince1970: $0) })
        }
        info.fiveHour = limit("five_hour")
        info.sevenDay = limit("seven_day")
        info.cwd = dict(obj, "workspace")?["current_dir"] as? String ?? obj["cwd"] as? String
        return info
    }

    /// The branch checked out in `folder`'s repository, read from `.git/HEAD`
    /// (a worktree's `.git` file points at its own HEAD); a short hash when detached.
    public static func gitBranch(in folder: String) -> String? {
        let fm = FileManager.default
        var dir = URL(fileURLWithPath: folder)
        while dir.path != "/" {
            let git = dir.appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: git.path, isDirectory: &isDir) {
                var gitDir = git
                if !isDir.boolValue {
                    guard let text = try? String(contentsOf: git, encoding: .utf8),
                          let line = text.split(separator: "\n").first(where: { $0.hasPrefix("gitdir: ") }) else { return nil }
                    let path = String(line.dropFirst("gitdir: ".count))
                    gitDir = path.hasPrefix("/") ? URL(fileURLWithPath: path) : dir.appendingPathComponent(path)
                }
                guard let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
                if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst("ref: refs/heads/".count)) }
                return String(head.prefix(7))
            }
            dir.deleteLastPathComponent()
        }
        return nil
    }
}

private func both<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}
