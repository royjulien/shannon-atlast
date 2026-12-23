import Foundation
import Testing
@testable import ShannonCore

@Suite("Web addresses in text") struct WebAddressTests {
    /// What's found in `text`: as written, and where it goes.
    private func found(_ text: String, inFull: Bool = false) -> [String] {
        WebAddress.find(in: text, inFull: inFull).map { (text as NSString).substring(with: $0.range) + " → " + $0.url.absoluteString }
    }

    @Test("an address alone, in a sentence, or in brackets, without the sentence's punctuation") func sentences() {
        #expect(found("https://royjulien.github.io/shannon-atlast/") == ["https://royjulien.github.io/shannon-atlast/ → https://royjulien.github.io/shannon-atlast/"])
        #expect(found("It's at https://example.com/a?b=c&d=1#top.") == ["https://example.com/a?b=c&d=1#top → https://example.com/a?b=c&d=1#top"])
        #expect(found("(see https://example.com/docs), or https://example.org!") == ["https://example.com/docs → https://example.com/docs", "https://example.org → https://example.org"])
        #expect(found("https://en.wikipedia.org/wiki/Mercury_(planet)") == ["https://en.wikipedia.org/wiki/Mercury_(planet) → https://en.wikipedia.org/wiki/Mercury_(planet)"])
        #expect(found("(https://en.wikipedia.org/wiki/Mercury_(planet))").first?.hasPrefix("https://en.wikipedia.org/wiki/Mercury_(planet) →") == true)
        #expect(found("👋🏽 « http://a.example/é »").first?.hasPrefix("http://a.example/é →") == true)
        #expect(found("请看 https://example.com/页。谢谢").first?.hasPrefix("https://example.com/页 →") == true)
    }

    @Test("a server on this Mac, with or without http://") func local() {
        #expect(found("Open localhost:3000, or 127.0.0.1:8741/x.") == ["localhost:3000 → http://localhost:3000", "127.0.0.1:8741/x → http://127.0.0.1:8741/x"])
        #expect(found("  ➜  Local:   http://localhost:5173/", inFull: true) == ["http://localhost:5173/ → http://localhost:5173/"])
        #expect(found("localhost and 127.0.0.1 alone, localhost:x").isEmpty)
    }

    @Test("without its https://") func short() {
        #expect(found("Go to claude.ai/settings/usage.") == ["claude.ai/settings/usage → https://claude.ai/settings/usage"])
        #expect(found("github.com/royjulien/shannon-atlast") == ["github.com/royjulien/shannon-atlast → https://github.com/royjulien/shannon-atlast"])
        #expect(found("Booking.com, www.example.fr and shop.example.org") == ["Booking.com → https://Booking.com", "www.example.fr → https://www.example.fr", "shop.example.org → https://shop.example.org"])
        #expect(found("claude.ai/settings github.com/a www.a.com", inFull: true).isEmpty)
    }

    @Test("files, code, email addresses and ordinary words aren't addresses", arguments: [
        "README.md", "Sources/App/main.rs:12", "com.julienroy.shannon", "java.io", "System.IO/Path", "ASP.NET/Core", "Node.js/npm",
        "someone@example.com", "git@github.com:royjulien/shannon-atlast.git", "example.com@v2", "example.command", "user.org.name",
        "Shannon.app/Contents/MacOS", "/Users/me/example.com", "v1.2.3", "e.g. this", "and/or", "https://", "https://...", "http:// x", "3.5.ai",
    ]) func notAddresses(_ text: String) {
        #expect(found(text).isEmpty)
    }

    @Test("one that was cut short isn't a link: it would open another page") func cut() {
        #expect(found("https://example.com/a-very-long…").isEmpty)
    }

    @Test("in code and what commands print: up to the quote or the backslash") func code() {
        #expect(found(#"curl -s 'https://example.com/a' | sh"#, inFull: true) == ["https://example.com/a → https://example.com/a"])
        #expect(found(#"{"url":"https://example.com/a","n":1}"#, inFull: true) == ["https://example.com/a → https://example.com/a"])
        #expect(found(#"see https://example.com/a\nnext"#, inFull: true) == ["https://example.com/a → https://example.com/a"])
    }

    @Test("a link's target written without https://") func whole() {
        #expect(WebAddress.url(whole: "claude.ai/settings")?.absoluteString == "https://claude.ai/settings")
        #expect(WebAddress.url(whole: "docs/GUIDE.md") == nil)
        #expect(WebAddress.url(whole: "see claude.ai/settings") == nil)
    }

    @Test("a long text takes no time") func quick() {
        let text = String(repeating: "Sources/App.swift:12 changed a.b.c, version 1.2.3 of example-package and/or e.g. more. ", count: 5_000)
        let start = ContinuousClock.now
        #expect(WebAddress.find(in: text).isEmpty)
        #expect(ContinuousClock.now - start < .seconds(3))
    }
}
