import Foundation
@testable import ShannonCore

/// The lines Claude Code writes in a chat's file, for tests that have one happen. `at` is in seconds from `ten`.
enum ChatFile {
    static let ten = Date(timeIntervalSince1970: 1_790_330_400) // ten in the morning, 25 September 2026

    static func line(_ type: String, at: Double? = nil, _ fields: [String: Any] = [:]) -> String {
        var line = fields
        line["type"] = type
        if let at { line["timestamp"] = (ten + at).formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)) + "Z" }
        return json(line)
    }

    static func json(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }

    /// What you said, or what Claude Code says in your place.
    static func you(_ words: String, at: Double? = nil, _ more: [String: Any] = [:]) -> String {
        line("user", at: at, more.merging(["message": ["role": "user", "content": words]]) { a, _ in a })
    }

    /// One answer: what it calls or says. `ends`: it's the turn's last.
    static func claude(_ id: String, at: Double? = nil, _ content: [[String: Any]] = [], ends: Bool = false, model: String? = nil,
                       usage: [String: Any] = ["input_tokens": 1], _ more: [String: Any] = [:]) -> String {
        var message: [String: Any] = ["id": id, "content": content, "usage": usage, "stop_reason": ends ? "end_turn" : "tool_use"]
        message["model"] = model
        return line("assistant", at: at, more.merging(["message": message]) { a, _ in a })
    }

    static func says(_ words: String) -> [String: Any] { ["type": "text", "text": words] }
    static func calls(_ id: String, _ tool: String, _ input: [String: Any] = [:]) -> [String: Any] {
        ["type": "tool_use", "id": id, "name": tool, "input": input]
    }

    /// What a call gave back: to Claude, and what Claude Code notes for itself.
    static func back(_ call: String, at: Double? = nil, _ words: Any = "ok", failed: Bool = false, _ noted: Any? = nil) -> String {
        var line: [String: Any] = ["message": ["content": [["type": "tool_result", "tool_use_id": call, "content": words, "is_error": failed]]]]
        line["toolUseResult"] = noted
        return self.line("user", at: at, line)
    }

    /// How Claude hears that something it left running is over.
    static func news(call: String? = nil, task: String? = nil, status: String?, _ more: String = "") -> String {
        let parts = [("task-id", task), ("tool-use-id", call), ("status", status)].compactMap { tag, value in value.map { "<\(tag)>\($0)</\(tag)>\n" } }
        return "<task-notification>\n" + parts.joined() + more + "\n</task-notification>"
    }

    /// The same while Claude is busy: it's kept for later.
    static func queued(_ news: String, at: Double) -> String { line("queue-operation", at: at, ["operation": "enqueue", "content": news]) }

    static func system(_ kind: String, at: Double? = nil, _ fields: [String: Any]) -> String {
        line("system", at: at, fields.merging(["subtype": kind]) { a, _ in a })
    }

    static func printed(_ words: String) -> String {
        system("local_command", ["content": "<local-command-stdout>\(words)</local-command-stdout>"])
    }
}

extension TranscriptReader {
    mutating func read(_ lines: String...) { lines.forEach { ingest(line: $0) } }
}
