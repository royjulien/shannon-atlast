import Foundation

/// What an agent that Claude started has done, read from the agent's own file: its task, what it wrote, each tool it used.
public struct SubagentActivity: Equatable, Sendable, TranscriptReader {
    public struct ToolUse: Equatable, Sendable {
        public let id, name: String
        /// What it's used on: a command, a file.
        public let summary: String
        /// The start of what came back; nil while it's at it.
        public var result: String?
        public var failed = false

        public init(id: String, name: String, summary: String, result: String? = nil, failed: Bool = false) {
            (self.id, self.name, self.summary) = (id, name, summary)
            (self.result, self.failed) = (result, failed)
        }
    }

    public enum Entry: Equatable, Sendable {
        case task(String), text(String), tool(ToolUse)
    }

    public private(set) var entries: [Entry] = []
    public private(set) var model: String?
    /// Its latest report through the savvy-progress mod's `step` tool.
    public private(set) var step: SavvyStep?
    /// What it had in mind at its latest answer, in tokens.
    public private(set) var contextTokens = 0

    public init() {}

    public static let words = ["\"assistant\"", "\"user\""].map { Array($0.utf8) }

    public mutating func ingest(_ line: [String: Any]) {
        let line = Fields(line), message = line["message"]
        switch line.text("type") {
        case "assistant": answered(message)
        case "user": if let task = message.text("content") { asked(task) } else { message.list("content").forEach { toolEnded($0) } }
        default: break
        }
    }

    /// Only the first one is its task.
    private mutating func asked(_ words: String) {
        if entries.isEmpty { entries = [.task(words.trimmingCharacters(in: .whitespacesAndNewlines))] }
    }

    private mutating func answered(_ message: Fields) {
        model = ClaudeUsage.model(of: message) ?? model
        let context = ClaudeUsage.Tokens(message["usage"]).context
        if context > 0 { contextTokens = context }
        for block in message.list("content") {
            if block.text("type") == "text" {
                let words = block.text("text")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !words.isEmpty { entries.append(.text(words)) }
            } else if block.text("type") == "tool_use", let id = block.text("id"), let name = block.text("name") {
                let input = block["input"].all
                if SavvyFlow.isStepTool(name) { step = SavvyStep.merge(step, input) }
                entries.append(.tool(ToolUse(id: id, name: name, summary: Self.summary(name, input))))
            }
        }
    }

    private mutating func toolEnded(_ block: Fields) {
        guard block.text("type") == "tool_result", let id = block.text("tool_use_id") else { return }
        for i in entries.indices.reversed() {
            guard case .tool(var use) = entries[i], use.id == id else { continue }
            use.result = Self.firstLines(Self.text(of: block.all["content"]))
            use.failed = block.isOn("is_error")
            entries[i] = .tool(use)
            return
        }
    }

    /// The input that says best what a tool is used on, on one line: a file's path, a command.
    static func summary(_ tool: String, _ input: [String: Any]) -> String {
        let telling = ["Bash": "command", "Read": "file_path", "Edit": "file_path", "Write": "file_path", "NotebookEdit": "file_path",
                       "Grep": "pattern", "Glob": "pattern", "WebFetch": "url", "WebSearch": "query", "Agent": "description", "Task": "description"]
        var words = ""
        if let key = telling[tool] {
            words = Fields(input).text(key) ?? ""
            if key == "file_path" { words = (words as NSString).abbreviatingWithTildeInPath }
        } else {
            words = input.values.lazy.compactMap { $0 as? String }.first ?? ""
        }
        words = words.replacing("\n", with: " ⏎ ")
        return words.count <= 160 ? words : words.prefix(160) + "…"
    }

    static func text(of content: Any?) -> String { Fields.text(in: content) ?? "" }

    static let resultLines = 6

    static func firstLines(_ s: String) -> String {
        var text = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "(no output)" }
        // By bytes, as results are long. "\r\n" is one character to Swift, which ends no line here.
        return text.withUTF8 { bytes in
            var head: [String] = [], start = 0, count = 1
            func take(to end: Int) {
                let line = String(decoding: bytes[start..<end], as: UTF8.self)
                head.append(line.count > 200 ? line.prefix(200) + "…" : line)
            }
            for i in bytes.indices where bytes[i] == UInt8(ascii: "\n") && (i == 0 || bytes[i - 1] != UInt8(ascii: "\r")) {
                if head.count < resultLines { take(to: i) }
                start = i + 1
                count += 1
            }
            if head.count < resultLines { take(to: bytes.count) }
            if count > resultLines { head.append("… +\(count - resultLines) lines") }
            return head.joined(separator: "\n")
        }
    }
}
