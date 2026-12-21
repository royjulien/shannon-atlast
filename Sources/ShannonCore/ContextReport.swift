import Foundation

/// What `/context` says fills Claude's context: tokens per category ("System prompt",
/// "Messages", "MCP tools (deferred)"…) and, when listed, per MCP tool, memory file and
/// skill. Read from either form it prints: the Markdown tables of `claude -p /context`,
/// or the colored "⛁ System prompt: 4.4k tokens (0.4%)" lines of an interactive session.
public struct ContextReport: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var name: String
        /// The MCP server, the memory file's type, the skill's source.
        public var detail: String?
        public var tokens: Int
        public init(name: String, detail: String? = nil, tokens: Int) {
            self.name = name; self.detail = detail; self.tokens = tokens
        }
    }

    public var categories: [Item] = []
    public var mcpTools: [Item] = []
    public var memoryFiles: [Item] = []
    public var skills: [Item] = []
    /// "395.1k/1m tokens": the context used and its window.
    public var used: Int?
    public var window: Int?
    /// Counts from the interactive summary ("└ 82 tools · 5.7k tokens"), which has no lists.
    public var mcpToolCount: Int?
    public var memoryFileCount: Int?
    public var skillCount: Int?

    public init() {}

    public func tokens(_ category: String) -> Int? { categories.first { $0.name == category }?.tokens }

    /// Categories the conversation doesn't fill: everything but Messages, Free space and the
    /// autocompact buffer, and not deferred tools, which aren't in the context until used.
    public var fixedCategories: [Item] {
        categories.filter { !["Messages", "Free space", "Autocompact buffer"].contains($0.name) && !$0.name.contains("(deferred)") }
    }

    public static func parse(_ text: String) -> ContextReport? {
        guard text.contains("Context Usage") else { return nil }
        var report = ContextReport()
        var section = ""
        var lastHeading = ""
        for raw in stripANSI(text).components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                section = line.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
                continue
            }
            // "**Tokens:** 15.9k / 1m (2%)" or "395.1k/1m tokens (40%)"
            if report.window == nil, let m = line.firstMatch(of: #/([\d.]+[kKmM]?)\s*/\s*([\d.]+[kKmM]?)\s*(?:tokens)?\s*\(/#) {
                report.used = tokenCount(String(m.1)); report.window = tokenCount(String(m.2))
                continue
            }
            if line.hasPrefix("|") {
                let cells = line.split(separator: "|", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }.dropFirst().dropLast()
                guard cells.count >= 2, !cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } }) else { continue }
                let c = Array(cells)
                switch section {
                case let s where s.contains("by category"):
                    if let t = tokenCount(c[1]) { report.categories.append(Item(name: c[0], tokens: t)) }
                case "mcp tools":
                    if c.count >= 3, let t = tokenCount(c[2]) { report.mcpTools.append(Item(name: c[0], detail: c[1], tokens: t)) }
                case "memory files":
                    if c.count >= 3, let t = tokenCount(c[2]) { report.memoryFiles.append(Item(name: c[1], detail: c[0], tokens: t)) }
                case "skills":
                    if c.count >= 3, let t = tokenCount(c[2]) { report.skills.append(Item(name: c[0], detail: c[1], tokens: t)) }
                default:
                    break
                }
                continue
            }
            // "⛁ System prompt: 4.4k tokens (0.4%)", "⛝ Autocompact buffer: 33k tokens (3.3%)"
            if let m = line.firstMatch(of: #/(?:^|\s)[⛁⛶⛝]?\s*([A-Z][A-Za-z ()]+?):\s*([\d.]+[kKmM]?)\s*(?:tokens)?\s*\(/#) {
                let name = String(m.1)
                if let t = tokenCount(String(m.2)), !report.categories.contains(where: { $0.name == name }) {
                    report.categories.append(Item(name: name, tokens: t))
                }
                continue
            }
            // "MCP tools · /mcp (loaded on-demand)" then "└ 82 tools · 5.7k tokens"
            if !line.hasPrefix("└") { lastHeading = line.lowercased(); continue }
            if let m = line.firstMatch(of: #/└\s*(\d+)\s+(tools|files|skills)/#), let n = Int(m.1) {
                if lastHeading.hasPrefix("mcp tools") { report.mcpToolCount = n }
                if lastHeading.hasPrefix("memory files") { report.memoryFileCount = n }
                if lastHeading.hasPrefix("skills") { report.skillCount = n }
            }
        }
        if report.mcpToolCount == nil, !report.mcpTools.isEmpty { report.mcpToolCount = report.mcpTools.count }
        if report.memoryFileCount == nil, !report.memoryFiles.isEmpty { report.memoryFileCount = report.memoryFiles.count }
        if report.skillCount == nil, !report.skills.isEmpty { report.skillCount = report.skills.count }
        return report.categories.isEmpty ? nil : report
    }

    /// "15.6k", "~30", "1m", "664", "1,234" → tokens.
    public static func tokenCount(_ s: String) -> Int? {
        var t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        if t.hasPrefix("~") { t.removeFirst() }
        var scale = 1.0
        if let last = t.last?.lowercased() {
            if last == "k" { scale = 1_000; t.removeLast() }
            if last == "m" { scale = 1_000_000; t.removeLast() }
        }
        return Double(t).map { Int(($0 * scale).rounded()) }
    }

    static func stripANSI(_ s: String) -> String {
        s.replacing(#/\u{1B}\[[0-9;]*m/#, with: "")
    }
}
