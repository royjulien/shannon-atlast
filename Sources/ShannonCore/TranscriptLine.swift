import Foundation

/// One line of a Claude session's JSONL, ready to parse.
public enum TranscriptLine {
    /// Base64 strings at least this long are inline file data (a screenshot, a PDF), never words.
    static let inlineDataMinimum = 4096
    /// Lines shorter than this can't hold any worth cutting; they're decoded as they are.
    static let scanAbove = 16 * 1024

    /// The line as text, with inline file data cut out (`"data":"iVBORw0…"` becomes
    /// `"data":""`). A screenshot is a megabyte or more of base64, often twice in one line
    /// (in the message and in the tool's result): parsing it as JSON only to skip it was
    /// most of the work of reading a session full of them. What the line says, and the
    /// fact that it held an image, stay.
    public static func text(_ bytes: Data) -> String? {
        guard bytes.count > scanAbove else { return String(data: bytes, encoding: .utf8) }
        return bytes.withUnsafeBytes { raw in text(raw.bindMemory(to: UInt8.self)) }
    }

    public static func text(_ bytes: [UInt8]) -> String? {
        bytes.withUnsafeBufferPointer { text($0) }
    }

    /// One pass over raw bytes: copies everything but the runs, a slice at a time.
    static func text(_ p: UnsafeBufferPointer<UInt8>) -> String? {
        let n = p.count
        guard n > scanAbove else { return String(decoding: p, as: UTF8.self) }
        let quote = UInt8(ascii: "\"")
        var out: [UInt8] = []
        out.reserveCapacity(min(n, 64 * 1024))
        var copyFrom = 0
        var i = 0
        while i < n {
            if p[i] != quote { i += 1; continue }
            // A string starts (or ends) here: is what follows a long run of base64, closed by a quote?
            var j = i + 1
            while j < n, isBase64(p[j]) { j += 1 }
            if j - (i + 1) >= inlineDataMinimum, j < n, p[j] == quote {
                out.append(contentsOf: UnsafeBufferPointer(rebasing: p[copyFrom...i]))
                copyFrom = j // from the closing quote on
                i = j + 1
            } else {
                i = max(i + 1, j)
            }
        }
        out.append(contentsOf: UnsafeBufferPointer(rebasing: p[copyFrom..<n]))
        return String(bytes: out, encoding: .utf8)
    }

    @inline(__always) private static func isBase64(_ b: UInt8) -> Bool {
        (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 43 || b == 47 || b == 61
    }
}
