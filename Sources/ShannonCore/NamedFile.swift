import Foundation

/// Whether an AI named a file to you: in what it wrote in its chat, not in what its tools read or gave back. Such a file
/// is one the phone may show, wherever it is: on the Mac you'd open it from the same words.
public enum NamedFile {
    /// - Parameter reference: as the chat wrote it, with or without "%20" for a space.
    public static func isNamed(_ reference: String, inChat file: String) -> Bool {
        let wanted = plain(reference)
        guard let needle = needle(of: wanted) else { return false }
        var tail = LineTail(), found = false
        tail.read(file) { line, _ in
            guard !found, TranscriptLine.find(needle, in: line) != nil, let object = TranscriptLine.object(line, whole: true),
                  object["type"] as? String == "assistant", object["isSidechain"] as? Bool != true,
                  let content = (object["message"] as? [String: Any])?["content"] else { return }
            let texts = (content as? [[String: Any]])?.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil } ?? [content as? String].compactMap { $0 }
            found = texts.contains { names(wanted, in: plain($0)) }
        }
        return found
    }

    /// The whole of it: "/a/b" isn't named by "/a/bc", nor by "/x/a/b".
    private static func names(_ wanted: String, in text: String) -> Bool {
        var from = text.startIndex
        while let range = text.range(of: wanted, range: from..<text.endIndex) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)], after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            func goesOn(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber || "-_".contains($0) } ?? false }
            // "file:///a/b" ends in a slash before it.
            if !goesOn(before), !goesOn(after), before != "/" || text[..<range.lowerBound].hasSuffix("file://") { return true }
            from = text.index(after: range.lowerBound)
        }
        return false
    }

    /// What's surely in its line as it is, however the rest was written: the longest plain part of its name.
    private static func needle(of reference: String) -> [UInt8]? {
        let name = reference.split(separator: "/").last.map(String.init) ?? ""
        return name.utf8.split { !($0 < 128 && (Character(UnicodeScalar($0)).isLetter || Character(UnicodeScalar($0)).isNumber)) }.max { $0.count < $1.count }.map(Array.init)
    }

    /// Without "%20" and the like; a "%" that's only a percent stays.
    static func plain(_ text: String) -> String {
        guard text.contains("%") else { return text }
        return text.replacing(/(?:%[0-9A-Fa-f]{2})+/) { String($0.output).removingPercentEncoding ?? String($0.output) }
    }

    /// A video a phone can play once it's made small: it's sent as one, not as a picture of a page.
    public static func isVideo(_ path: String) -> Bool { ["mp4", "mov", "m4v", "webm"].contains((path as NSString).pathExtension.lowercased()) }
}
