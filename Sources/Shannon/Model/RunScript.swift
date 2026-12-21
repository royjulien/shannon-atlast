import Foundation

/// A command Shannon runs for Claude, as a script the shell sources: it shows the command,
/// runs it in that shell (so `cd` and variables stay, and a prompt for a password still
/// reaches you), then writes its exit code to a file Shannon waits for.
struct RunScript {
    let command: String
    let id: String
    let file: URL
    let status: URL
    /// Ends the line that shows the command; its output starts on the next line.
    var marker: String { "(shannon run \(id))" }
    /// What's typed into the terminal.
    var typed: String { ". " + Self.quoted(file.path) }

    static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("shannon-runs", isDirectory: true) }

    init?(_ command: String) {
        self.command = command
        id = String(UUID().uuidString.prefix(8)).lowercased()
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        file = Self.folder.appendingPathComponent("run-\(id).sh")
        status = Self.folder.appendingPathComponent("run-\(id).status")
        let script = [
            "printf '\\033[2m▶ %s  %s\\033[0m\\n' \(Self.quoted(command)) \(Self.quoted(marker))",
            command,
            "printf '%s' \"$?\" > \(Self.quoted(status.path))",
        ].joined(separator: "\n") + "\n"
        guard (try? script.write(to: file, atomically: true, encoding: .utf8)) != nil else { return nil }
    }

    /// The command's exit code, once it has ended.
    func exitCode() -> Int32? {
        guard let text = try? String(contentsOf: status, encoding: .utf8) else { return nil }
        return Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func remove() {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: status)
    }

    static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Logs folder (next to the hang reports): one file per run, the last 50 kept.
    static var logFolder: URL { HangRecorder.folder.appendingPathComponent("runs", isDirectory: true) }

    static func log(command: String, outcome: AppModel.RunOutcome, output: String, elapsed: TimeInterval) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: logFolder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        let url = logFolder.appendingPathComponent("run-\(f.string(from: Date())).log")
        let result = switch outcome {
        case .worked: "worked (exit code 0)"
        case .failed(let code): "failed (exit code \(code))"
        case .stillRunning: "still running"
        case .stopped: "stopped before finishing (no exit code)"
        }
        let text = "$ \(command)\n# \(result), after \(Int(elapsed.rounded())) s\n\n\(output)\n"
        guard (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil else { return nil }
        let old = ((try? fm.contentsOfDirectory(atPath: logFolder.path)) ?? []).filter { $0.hasPrefix("run-") }.sorted().dropLast(50)
        old.forEach { try? fm.removeItem(at: logFolder.appendingPathComponent($0)) }
        return url
    }
}
