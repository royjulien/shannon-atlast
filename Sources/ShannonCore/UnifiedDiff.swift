import Foundation

/// One file's changes, line by line, as `git diff` and `gh pr diff` write them.
public struct FileDiff: Equatable, Sendable, Identifiable {
    public struct Line: Equatable, Sendable {
        public enum Kind: Sendable { case context, added, removed }
        public let kind: Kind
        /// Its number in the file: as it is now, or as it was for a removed line.
        public let number: Int
        public let text: String
        public init(_ kind: Kind, _ number: Int, _ text: String) { self.kind = kind; self.number = number; self.text = text }
    }
    /// Lines that follow each other; between two, lines that didn't change are left out.
    public struct Hunk: Equatable, Sendable {
        /// The function or section it's in, when git knows.
        public var heading: String
        public var lines: [Line]
        public init(heading: String = "", lines: [Line]) { self.heading = heading; self.lines = lines }
    }

    public var path: String
    public var oldPath: String?
    public var kind: ChangedFile.Kind
    public var binary: Bool
    public var hunks: [Hunk]
    public var id: String { "diff " + path }

    public init(path: String, oldPath: String? = nil, kind: ChangedFile.Kind, binary: Bool = false, hunks: [Hunk] = []) {
        self.path = path; self.oldPath = oldPath; self.kind = kind; self.binary = binary; self.hunks = hunks
    }

    public var added: Int { hunks.reduce(0) { $0 + $1.lines.count { $0.kind == .added } } }
    public var removed: Int { hunks.reduce(0) { $0 + $1.lines.count { $0.kind == .removed } } }
    public var lineCount: Int { hunks.reduce(0) { $0 + $1.lines.count } }

    /// A file git doesn't know yet: every line is new. `context`: a file as it is, nothing changed.
    public static func whole(_ text: String, path: String, as kind: Line.Kind = .added) -> FileDiff {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(clean)
        if lines.last == "" { lines.removeLast() }
        let hunk = Hunk(lines: lines.enumerated().map { Line(kind, $0 + 1, $1) })
        return FileDiff(path: path, kind: kind == .added ? .added : .modified, hunks: lines.isEmpty ? [] : [hunk])
    }

    /// Without the carriage return of a Windows line.
    private static func clean(_ line: Substring) -> String { line.hasSuffix("\r") ? String(line.dropLast()) : String(line) }

    /// Every file of a patch.
    public static func parse(_ patch: String) -> [FileDiff] {
        var files: [FileDiff] = []
        var file: FileDiff?
        var old = 0, new = 0
        // What's left of the hunk being read: a removed line that starts with "-- " isn't a header.
        var oldLeft = 0, newLeft = 0
        func close() { if let file { files.append(file) } }
        // By "\n" alone: Swift takes "\r\n" for one character, which isn't it.
        patch.utf8.split(separator: 10, omittingEmptySubsequences: false).forEach { bytes in
            let line = Substring(bytes)
            if oldLeft > 0 || newLeft > 0 {
                // By its first byte: an accent after the sign would make one character of the two.
                let text = clean(Substring(bytes.dropFirst()))
                switch bytes.first {
                case UInt8(ascii: "+"): append(.added, new, text); new += 1; newLeft -= 1; return
                case UInt8(ascii: "-"): append(.removed, old, text); old += 1; oldLeft -= 1; return
                case UInt8(ascii: "\\"): return // "\ No newline at end of file"
                default: append(.context, new, text); old += 1; new += 1; oldLeft -= 1; newLeft -= 1; return
                }
            }
            if line.hasPrefix("diff --git ") {
                close()
                let (a, b) = names(line.dropFirst(11))
                file = FileDiff(path: b, oldPath: a == b ? nil : a, kind: .modified)
            } else if line.hasPrefix("@@ ") {
                guard let range = Header(line) else { return }
                old = range.old; new = range.new; oldLeft = range.oldCount; newLeft = range.newCount
                file?.hunks.append(Hunk(heading: range.heading, lines: []))
            } else if line.hasPrefix("new file mode") { file?.kind = .added; file?.oldPath = nil }
            else if line.hasPrefix("deleted file mode") { file?.kind = .deleted; file?.oldPath = nil }
            else if line.hasPrefix("rename from ") { file?.kind = .renamed; file?.oldPath = unquoted(line.dropFirst(12)) }
            else if line.hasPrefix("rename to ") { file?.path = unquoted(line.dropFirst(10)) }
            else if line.hasPrefix("copy from ") { file?.kind = .added; file?.oldPath = nil }
            else if line.hasPrefix("copy to ") { file?.path = unquoted(line.dropFirst(8)) }
            else if line.hasPrefix("+++ "), let path = side(line.dropFirst(4)) { file?.path = path }
            else if line.hasPrefix("--- "), file?.kind == .deleted, let path = side(line.dropFirst(4)) { file?.path = path }
            else if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") { file?.binary = true }
        }
        close()
        return files

        func append(_ kind: Line.Kind, _ number: Int, _ text: String) {
            guard let count = file?.hunks.count, count > 0 else { return }
            file!.hunks[count - 1].lines.append(Line(kind, number, text))
        }
    }

    /// "@@ -12,7 +12,9 @@ func login()".
    private struct Header {
        var old = 0, oldCount = 1, new = 0, newCount = 1, heading = ""
        init?(_ line: Substring) {
            guard let end = line.dropFirst(3).range(of: " @@") else { return nil }
            let ranges = line[line.index(line.startIndex, offsetBy: 3)..<end.lowerBound].split(separator: " ")
            guard ranges.count == 2 else { return nil }
            func read(_ s: Substring) -> (Int, Int)? {
                let numbers = s.dropFirst().split(separator: ",")
                guard let first = numbers.first.flatMap({ Int($0) }) else { return nil }
                return (first, numbers.count > 1 ? Int(numbers[1]) ?? 1 : 1)
            }
            guard let a = read(ranges[0]), let b = read(ranges[1]) else { return nil }
            (old, oldCount) = a
            (new, newCount) = b
            heading = line[end.upperBound...].trimmingCharacters(in: .whitespaces)
        }
    }

    /// The path after "+++ " or "--- ", without its "a/" or "b/"; nil for /dev/null.
    private static func side(_ s: Substring) -> String? {
        // A path with a space in it is followed by a tab.
        let path = unquoted(s.hasSuffix("\t") ? s.dropLast() : s)
        return path == "/dev/null" ? nil : String(path.dropFirst(2))
    }

    /// Both names on a "diff --git a/… b/…" line. Used when nothing below repeats them (an empty file, a program):
    /// then they are the same, so it's the line cut in its middle.
    private static func names(_ s: Substring) -> (String, String) {
        if s.hasPrefix("\""), let end = s.range(of: "\" ") {
            return (String(unquoted(s[..<end.upperBound].dropLast()).dropFirst(2)), String(unquoted(s[end.upperBound...]).dropFirst(2)))
        }
        let half = s.index(s.startIndex, offsetBy: max(0, (s.count - 1) / 2))
        let a = s[..<half], b = s[half...].dropFirst()
        if a.dropFirst(2) == b.dropFirst(2) { return (String(a.dropFirst(2)), String(b.dropFirst(2))) }
        guard let cut = s.range(of: " b/", options: .backwards) else { return (String(s), String(s)) }
        return (String(s[..<cut.lowerBound].dropFirst(2)), String(s[cut.upperBound...]))
    }

    /// Git quotes a name with unusual letters: "d/\303\251.txt".
    static func unquoted(_ s: Substring) -> String {
        guard s.count >= 2, s.hasPrefix("\""), s.hasSuffix("\"") else { return String(s) }
        var bytes: [UInt8] = []
        var rest = Array(s.dropFirst().dropLast().utf8)[...]
        while let c = rest.popFirst() {
            guard c == UInt8(ascii: "\\"), let next = rest.popFirst() else { bytes.append(c); continue }
            switch next {
            case UInt8(ascii: "n"): bytes.append(10)
            case UInt8(ascii: "t"): bytes.append(9)
            case UInt8(ascii: "r"): bytes.append(13)
            case UInt8(ascii: "0")...UInt8(ascii: "3"):
                let digits = [next] + rest.prefix(2)
                rest = rest.dropFirst(2)
                bytes.append(UInt8(truncatingIfNeeded: digits.reduce(0) { $0 * 8 + Int($1) - 48 }))
            default: bytes.append(next)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// In a line that was changed, the part that differs: where the old one and the new one start to, up to where
    /// they're the same again (UTF-16, for a text view). Nil when little is the same: then the whole line changed.
    public static func changedPart(old: String, new: String) -> (old: NSRange, new: NSRange)? {
        let a = Array(old.utf16), b = Array(new.utf16)
        guard a != b else { return nil }
        var start = 0
        while start < min(a.count, b.count), a[start] == b[start] { start += 1 }
        var end = 0
        while end < min(a.count, b.count) - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        // Never half a character.
        func half(_ u: UInt16) -> Bool { UTF16.isTrailSurrogate(u) || UTF16.isLeadSurrogate(u) }
        while start > 0, half(a[start - 1]) { start -= 1 }
        while end > 0, half(a[a.count - end]) { end -= 1 }
        let same = a.prefix(start).count { $0 != 32 && $0 != 9 } + a.suffix(end).count { $0 != 32 && $0 != 9 }
        guard same * 3 >= max(a.count { $0 != 32 && $0 != 9 }, b.count { $0 != 32 && $0 != 9 }) else { return nil }
        return (NSRange(location: start, length: a.count - end - start), NSRange(location: start, length: b.count - end - start))
    }
}
