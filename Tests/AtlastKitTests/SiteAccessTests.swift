import Foundation
import Testing
@testable import AtlastKit

@Suite @MainActor struct SiteAccessTests {
    @Test func pagesOnThisMacAreOneSiteWhateverThePort() {
        #expect(SiteAccess.site(URL(string: "http://127.0.0.1:47845/mac")!) == "local")
        #expect(SiteAccess.site(URL(string: "http://localhost:3000/")!) == "local")
        #expect(SiteAccess.site(URL(string: "http://[::1]:8080/")!) == "local")
        #expect(SiteAccess.site(URL(string: "https://meet.google.com/abc")!) == "https://meet.google.com")
        #expect(SiteAccess.site(URL(string: "https://example.com:8443/")!) == "https://example.com:8443")
        #expect(SiteAccess.site(URL(fileURLWithPath: "/tmp/a.html")) == "file")
        #expect(!SiteAccess.isLocal("127.example.com"))
    }

    @Test func answersKeptForOnePortCountForAll() {
        #expect(SiteAccess.kept("http://127.0.0.1:47839 microphone") == "local microphone")
        #expect(SiteAccess.kept("https://meet.google.com microphone") == "https://meet.google.com microphone")
        #expect(SiteAccess.kept("file microphone") == "file microphone")
    }
}
