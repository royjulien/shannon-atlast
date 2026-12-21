import Foundation

/// The message Shannon sends Claude after you press Run on a command ("I ran this in a
/// terminal and it worked…"), read back into its parts so Chat can show it as a run.
public struct RunReport: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable { case worked, failed, stillRunning, stopped }

    public let outcome: Outcome
    /// The first line, without its closing colon.
    public let headline: String
    public let command: String
    /// "Its output:", "Its last 40 lines of output:"; nil when it printed nothing.
    public let outputLabel: String?
    public let output: [String]
    /// What follows: where the full log is, what's asked of Claude.
    public let notes: [String]

    static let prefix = "I ran this in a terminal"

    public init?(_ text: String) {
        let lines = text.components(separatedBy: "\n")
        guard let first = lines.first, first.hasPrefix(Self.prefix) else { return nil }
        let fence = "```"
        let fences = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces) == fence }
        guard fences.count >= 2 else { return nil }
        command = lines[(fences[0] + 1)..<fences[1]].joined(separator: "\n")
        var rest = Array(lines[(fences[1] + 1)...])
        // The output's own fences: the next one, and the last one (output may hold fences).
        if fences.count >= 4, let last = fences.last {
            let label = lines[(fences[1] + 1)..<fences[2]].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            outputLabel = label.last
            output = Array(lines[(fences[2] + 1)..<last])
            rest = Array(lines[(last + 1)...])
        } else {
            outputLabel = nil
            output = []
            rest.removeAll { $0.trimmingCharacters(in: .whitespaces) == "It printed nothing." }
        }
        notes = rest.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var h = first.trimmingCharacters(in: .whitespaces)
        if h.hasSuffix(":") { h.removeLast() }
        headline = h
        outcome = h.contains("it worked") ? .worked
            : h.contains("it failed") ? .failed
            : h.contains("still running") ? .stillRunning
            : .stopped
    }
}
