import Foundation

/// One line of a chat's file (JSONL), read from its bytes. A chat can run to hundreds of MB, nearly all of it what
/// tools gave back (a build's output, a file's text, a screenshot twice over), of which Shannon shows a few lines:
/// the rest is cut out before the line is parsed. Parsed whole, one chat of 470 MB took 14 s.
public enum TranscriptLine {
    /// Shorter lines and strings are taken as they are.
    static let cutAbove = 8 * 1024
    /// Base64 strings at least this long are inline file data (a screenshot, a PDF), never words.
    static let inlineDataMinimum = 4096
    /// In a line at least this long: a shorter one may be a key or a code you pasted.
    static let inlineDataLine = 16 * 1024
    /// What stays of a tool's long result: its first lines, up to a length each. More than is ever shown of it
    /// (`SubagentActivity.firstLines`).
    static let linesKept = 8, lineKept = 4096, kept = 32 * 1024

    /// The line's object, or nil when it isn't one, or holds none of `words` (in quotes: `"user"`), which is found
    /// out without parsing it. `whole`: nothing is cut out.
    public static func object(_ line: UnsafeRawBufferPointer, with words: [[UInt8]] = [], whole: Bool = false) -> [String: Any]? {
        guard line.count > cutAbove, !whole else { return parsed(line, with: words) }
        return shortened(line).withUnsafeBytes { parsed($0, with: words) }
    }

    public static func object(_ line: some StringProtocol, with words: [[UInt8]] = [], whole: Bool = false) -> [String: Any]? {
        var line = String(line)
        return line.withUTF8 { object(UnsafeRawBufferPointer($0), with: words, whole: whole) }
    }

    private static func parsed(_ line: UnsafeRawBufferPointer, with words: [[UInt8]]) -> [String: Any]? {
        guard let base = line.baseAddress, words.isEmpty || words.contains(where: { find($0, in: line) != nil }) else { return nil }
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: base), count: line.count, deallocator: .none)
        if let read = try? JSONSerialization.jsonObject(with: data) { return read as? [String: Any] }
        // A character cut in two, somewhere in it, isn't worth the whole line.
        guard String(validating: line, as: UTF8.self) == nil else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(String(decoding: line, as: UTF8.self).utf8)) as? [String: Any]
    }

    /// Where `word` first is in `bytes`, from `start` on. By its first byte (`memmem` reads 1 GB/s, `memchr` twenty).
    static func find(_ word: [UInt8], in bytes: UnsafeRawBufferPointer, from start: Int = 0) -> Int? {
        guard let first = word.first else { return nil }
        var from = start
        while let at = find(first, in: bytes, from: from), at + word.count <= bytes.count {
            if memcmp(bytes.baseAddress! + at, word, word.count) == 0 { return at }
            from = at + 1
        }
        return nil
    }

    static func find(_ byte: UInt8, in bytes: UnsafeRawBufferPointer, from start: Int = 0) -> Int? {
        guard let base = bytes.baseAddress, start < bytes.count else { return nil }
        return memchr(base + start, Int32(byte), bytes.count - start).map { base.distance(to: UnsafeRawPointer($0)) }
    }

    private static let quote = UInt8(ascii: "\""), escape = UInt8(ascii: "\\")
    private static let lineEnd = Array("\\n".utf8), toolResult = Array("\"tool_result\"".utf8), notification = Array("<task-notification>".utf8)

    /// The line with inline file data cut out (`"data":"iVBORw0…"` becomes `"data":""`) and, when it's what a tool
    /// gave back, with its long strings cut down. What you and the AI wrote stays whole, and so does what a
    /// background task reported, whose end says how it went.
    static func shortened(_ line: UnsafeRawBufferPointer) -> [UInt8] {
        let cuts = find(toolResult, in: line) != nil && find(notification, in: line) == nil
        var out: [UInt8] = []
        out.reserveCapacity(min(line.count, 64 * 1024))
        var copied = 0, at = 0
        // From string to string: outside of them, JSON has no quotes.
        while let open = find(quote, in: line, from: at), let close = end(ofStringAt: open + 1, in: line) {
            let string = piece(line, open + 1, close)
            let isData = line.count > inlineDataLine && string.count >= inlineDataMinimum && isBase64(string)
            // One long line stays: it may be a line of an edit, which Chat shows whole.
            if isData || (cuts && string.count > cutAbove && hasLines(string)) {
                out.append(contentsOf: piece(line, copied, open + 1))
                if !isData { cut(string, into: &out) }
                copied = close
            }
            at = close + 1
        }
        out.append(contentsOf: piece(line, copied, line.count))
        return out
    }

    private static func piece(_ bytes: UnsafeRawBufferPointer, _ from: Int, _ to: Int) -> UnsafeRawBufferPointer {
        UnsafeRawBufferPointer(rebasing: bytes[from..<to])
    }

    /// The quote that closes the string starting at `start`.
    private static func end(ofStringAt start: Int, in line: UnsafeRawBufferPointer) -> Int? {
        unescaped([quote], in: line, from: start)
    }

    /// A line ends in the string. "\\n" is code that says "\n", on one line.
    private static func hasLines(_ string: UnsafeRawBufferPointer) -> Bool { unescaped(lineEnd, in: string, from: 0) != nil }

    /// Where `word` first is in a string that starts at `start`, with an even number of "\" before it.
    private static func unescaped(_ word: [UInt8], in bytes: UnsafeRawBufferPointer, from start: Int) -> Int? {
        var from = start
        while let at = find(word, in: bytes, from: from) {
            var before = at
            while before > start, bytes[before - 1] == escape { before -= 1 }
            if (at - before) % 2 == 0 { return at }
            from = at + 1
        }
        return nil
    }

    /// The string's first lines, and of the ones after only that they're there (a "." each): Chat says how many more
    /// there are.
    private static func cut(_ string: UnsafeRawBufferPointer, into out: inout [UInt8]) {
        let end = string.count, room = out.count + kept
        var i = 0, lines = 0, length = 0, begun = false, marked = false, returned = -1
        while i < end {
            let byte = string[i], next = byte == escape && i + 1 < end ? string[i + 1] : 0
            if next == UInt8(ascii: "n") || next == UInt8(ascii: "r") {
                out.append(contentsOf: string[i..<(i + 2)])
                // "\r\n" is one character to Swift, and doesn't end a line where they're counted.
                if begun, next == UInt8(ascii: "n"), returned != i { lines += 1 }
                (length, marked) = (0, false)
                i += 2
                if next == UInt8(ascii: "r") { returned = i }
                continue
            }
            let blank = byte == UInt8(ascii: " ") || next == UInt8(ascii: "t")
                || (byte == 0xC2 && i + 1 < end && string[i + 1] == 0xA0) // a space that doesn't break
            let size = min(sizeOfCharacter(at: i, in: string), end - i)
            if lines < linesKept, length < lineKept, out.count < room {
                out.append(contentsOf: string[i..<(i + size)])
                length += size
            } else if !blank, !marked {
                out.append(UInt8(ascii: "."))
                marked = true
            }
            if !blank { begun = true }
            i += size
            // The rest of a line already marked says nothing more: on to the next escape.
            if marked { i = find(escape, in: string, from: i) ?? end }
        }
    }

    /// How many bytes a character takes, so none is cut in two: as UTF-8, or escaped (`\u00e9`, and two of those for
    /// an emoji).
    private static func sizeOfCharacter(at i: Int, in string: UnsafeRawBufferPointer) -> Int {
        switch string[i] {
        case escape:
            guard i + 5 < string.count, string[i + 1] == UInt8(ascii: "u") else { return 2 }
            let isHalf = string[i + 2] | 0x20 == UInt8(ascii: "d") && "89abAB".utf8.contains(string[i + 3])
            return isHalf ? 12 : 6
        case 0..<0x80: return 1
        case 0xF0...: return 4
        case 0xE0...: return 3
        default: return 2
        }
    }

    /// Looked at whole where words would show (its start and end), and here and there in between: a screenshot is a MB.
    private static func isBase64(_ string: UnsafeRawBufferPointer) -> Bool {
        func known(_ i: Int) -> Bool {
            let b = string[i], letter = b | 0x20
            return (letter >= 97 && letter <= 122) || (b >= 47 && b <= 57) || b == 43 || b == 61
        }
        let head = min(inlineDataMinimum, string.count)
        return (0..<head).allSatisfy(known) && stride(from: head, to: string.count, by: 61).allSatisfy(known)
            && (max(head, string.count - 256)..<string.count).allSatisfy(known)
    }
}

/// What reads a chat's lines, each for what it wants to know.
public protocol TranscriptReader {
    /// Lines with none of these words aren't parsed. Empty: all are.
    static var words: [[UInt8]] { get }
    /// Lines of no interest are left alone.
    mutating func ingest(_ line: [String: Any])
}

extension TranscriptReader {
    public mutating func ingest(line: some StringProtocol) {
        if let object = TranscriptLine.object(line, with: Self.words) { ingest(object) }
    }

    public mutating func ingest(line: UnsafeRawBufferPointer) {
        if let object = TranscriptLine.object(line, with: Self.words) { ingest(object) }
    }
}

/// A file that grows a line at a time, read from where the last read stopped.
public struct LineTail: Equatable, Sendable {
    /// How far into the file it has read.
    public private(set) var offset: UInt64
    /// The start of a line not finished yet.
    private var partial = Data()
    /// Where in the file that line starts.
    public var lineStart: UInt64 { offset - UInt64(partial.count) }

    public init(at offset: UInt64 = 0) { self.offset = offset }

    /// Gives each whole line up to `limit`, and where in the file it starts. `skipFirst`: reading starts in the middle
    /// of a line, which is left out.
    public mutating func read(_ path: String, to limit: UInt64 = .max, skipFirst: Bool = false, _ take: (UnsafeRawBufferPointer, UInt64) -> Void) {
        guard limit > offset, let file = FileHandle(forReadingAtPath: path) else { return }
        defer { try? file.close() }
        guard (try? file.seek(toOffset: offset)) != nil else { return }
        var skip = skipFirst
        // 4 MB at a time, each let go before the next, keeps memory flat however long the file.
        while offset < limit, autoreleasepool(invoking: {
            guard let chunk = try? file.read(upToCount: Int(min(limit - offset, 4 * 1024 * 1024))), !chunk.isEmpty else { return false }
            feed(chunk, skipFirst: &skip, take)
            return true
        }) {}
    }

    /// The file's next piece, for one that isn't read from the disk as it is (packed).
    public mutating func feed(_ chunk: Data, _ take: (UnsafeRawBufferPointer, UInt64) -> Void) {
        var skip = false
        autoreleasepool { feed(chunk, skipFirst: &skip, take) }
    }

    private mutating func feed(_ chunk: Data, skipFirst skip: inout Bool, _ take: (UnsafeRawBufferPointer, UInt64) -> Void) {
        let start = lineStart, buffer = partial.isEmpty ? chunk : partial + chunk
        offset += UInt64(chunk.count)
        var at = 0
        buffer.withUnsafeBytes { bytes in
            while let newline = TranscriptLine.find(UInt8(ascii: "\n"), in: bytes, from: at) {
                if skip { skip = false } else if newline > at {
                    take(UnsafeRawBufferPointer(rebasing: bytes[at..<newline]), start + UInt64(at))
                }
                at = newline + 1
            }
        }
        partial = skip ? Data() : Data(buffer.dropFirst(at))
    }

    /// The last line, when the file ends without closing it.
    public func readRest(_ take: (UnsafeRawBufferPointer) -> Void) {
        if !partial.isEmpty { partial.withUnsafeBytes(take) }
    }

    /// How long a file is now; nil when it isn't there.
    public static func size(of path: String) -> UInt64? {
        var about = stat()
        return stat(path, &about) == 0 ? UInt64(about.st_size) : nil
    }
}
