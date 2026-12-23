import Foundation

/// Web addresses in what an AI, a command or you wrote, so each opens with a click however it's written: in a
/// sentence, as code, in brackets, or without its https://.
public enum WebAddress {
    public struct Found: Equatable, Sendable {
        /// In UTF-16 units, as attributed text counts.
        public var range: NSRange
        public var url: URL
    }

    /// `text`'s addresses, in order. `inFull`: only the ones no code could be mistaken for (https://…,
    /// localhost:3000), for code and what commands print; otherwise "claude.ai/settings" and "example.com" too.
    public static func find(in text: String, inFull: Bool = false) -> [Found] {
        // Most text has none, and the chat asks for every piece of it.
        guard text.contains("://") || text.contains("localhost:") || text.contains("127.0.0.1:") || (!inFull && text.contains(".")) else { return [] }
        let whole = text as NSString
        return (inFull ? full : any).matches(in: text, range: NSRange(location: 0, length: whole.length)).compactMap { match in
            // Cut short where it was written ("https://example.com/a-long…"): it would open another page.
            let after = NSMaxRange(match.range)
            if after < whole.length, whole.character(at: after) == 0x2026 { return nil }
            let written = trimmed(whole.substring(with: match.range))
            guard let url = url(written) else { return nil }
            return Found(range: NSRange(location: match.range.location, length: (written as NSString).length), url: url)
        }
    }

    /// The address `text` is, whole ("claude.ai/settings" as a link's target).
    public static func url(whole text: String) -> URL? {
        let found = find(in: text)
        return found.count == 1 && found[0].range == NSRange(location: 0, length: (text as NSString).length) ? found[0].url : nil
    }

    private static func url(_ written: String) -> URL? {
        let hasScheme = written.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil
        let isLocal = written.hasPrefix("localhost") || written.hasPrefix("127.0.0.1")
        guard let url = URL(string: hasScheme ? written : (isLocal ? "http://" : "https://") + written),
              let host = url.host(), host.contains(where: \.isLetter) || host.contains(where: \.isNumber) else { return nil }
        return url
    }

    /// Without the sentence's own punctuation after it, or the bracket it's in; brackets of its own stay
    /// (".../Mercury_(planet)").
    private static func trimmed(_ address: String) -> String {
        var s = Substring(address)
        while let last = s.last {
            if ".,;:!?'*_~".contains(last) { s.removeLast(); continue }
            if let open = [")": "(", "]": "[", "}": "{"][String(last)],
               s.filter({ $0 == last }).count > s.filter({ String($0) == open }).count { s.removeLast(); continue }
            break
        }
        return String(s)
    }

    /// Up to a space, a quote, or what surrounds an address in other scripts and in a terminal's boxes.
    private static let rest = #"[^\s<>`"“”‘’«»\\│┃…，。、；：！？（）【】「」《》]"#
    private static let withScheme = #"(?<![A-Za-z0-9])https?://"# + rest + "+"
    /// Not inside a longer word, an email address or a path.
    private static let start = #"(?<![\w@./:\-])"#
    private static let end = #"(?![\w@\-]|\.\w|:\w)"#
    private static let local = start + #"(?:localhost|127\.0\.0\.1):\d{2,5}(?:[/?#]"# + rest + "*)?" + end
    private static let www = start + #"www\.(?:[a-z0-9\-]+\.)+[a-z]{2,}(?::\d+)?(?:[/?#]"# + rest + "*)?" + end
    /// Endings files and code don't have ("README.md", "main.rs"). The ones they could (java.io, ASP.NET) need a
    /// page after them.
    private static let site = start + #"(?:[A-Za-z0-9][A-Za-z0-9\-]*\.)+(?:com|org)(?::\d+)?(?:[/?#]"# + rest + "*)?" + end
    private static let page = start + #"(?:[a-z0-9][a-z0-9\-]*\.)+(?:ai|io|dev|net|co|edu|gov|gg|me|tv|so|ca|fr|uk|de|eu|us)/"# + rest + "+"

    private static let full = expression([withScheme, local])
    private static let any = expression([withScheme, local, www, site, page])

    private static func expression(_ parts: [String]) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: parts.map { "(?:\($0))" }.joined(separator: "|"))
    }
}
