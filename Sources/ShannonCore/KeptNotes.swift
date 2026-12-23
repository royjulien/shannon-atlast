import Foundation

/// What an AI's app said only on its screen (a limit reached, an update that failed), kept beside the copy of
/// its chat that Chat reads. That copy is written anew from the app's own file each time the chat opens, and
/// the file has none of these.
public struct KeptNotes: Sendable {
    private var left: [(time: String, line: String)]

    /// `text`: the notes as they were kept, a line each (`AIMirror.notice`).
    public init(_ text: String = "") {
        left = text.split(separator: "\n").compactMap { line in
            Self.time(of: line).map { (String($0), String(line)) }
        }.sorted { $0.time < $1.time }
    }

    public var isEmpty: Bool { left.isEmpty }

    /// The chat's next lines, with each note before the first line that came after it.
    public mutating func placed(among lines: [String]) -> [String] {
        guard !left.isEmpty else { return lines }
        var out: [String] = []
        out.reserveCapacity(lines.count + left.count)
        for line in lines {
            if let first = left.first, let time = Self.time(of: line), first.time < time {
                let due = left.prefix { $0.time < time }
                out += due.map(\.line)
                left.removeFirst(due.count)
            }
            out.append(line)
        }
        return out
    }

    /// Those later than all of it.
    public mutating func rest() -> [String] {
        defer { left = [] }
        return left.map(\.line)
    }

    /// When a line was written. `AIMirror` writes every time the same way, so they sort as text.
    private static func time(of line: some StringProtocol) -> Substring? {
        let line = Substring(line)
        guard let key = line.range(of: "\"timestamp\":\"") else { return nil }
        return line[key.upperBound...].prefix { $0 != "\"" }
    }
}
