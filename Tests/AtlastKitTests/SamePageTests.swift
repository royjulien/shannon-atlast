import Foundation
import Testing
@testable import AtlastKit

@MainActor
struct SamePageTests {
    @Test func pagesMatchBySiteAndPathAndFilesByFile() {
        #expect(AtlastWindow.samePage(URL(string: "https://www.example.com/a/"), URL(string: "https://example.com/a?x=1")))
        #expect(!AtlastWindow.samePage(URL(string: "https://example.com/a"), URL(string: "https://example.com/b")))
        #expect(AtlastWindow.samePage(URL(string: "file:///tmp/design/index.html"), URL(fileURLWithPath: "/tmp/design/./index.html")))
        #expect(!AtlastWindow.samePage(URL(string: "file:///tmp/a.html"), URL(string: "file:///tmp/b.html")))
        #expect(!AtlastWindow.samePage(URL(string: "file:///tmp/a.html"), URL(string: "https://example.com/tmp/a.html")))
    }
}

@MainActor
struct FaviconKeyTests {
    @Test func localServersAreToldApartByPort() {
        #expect(FaviconStore.key(URL(string: "http://127.0.0.1:8941/a")!) == "127.0.0.1:8941")
        #expect(FaviconStore.key(URL(string: "http://localhost:3000/")!) == "localhost:3000")
        #expect(FaviconStore.key(URL(string: "https://www.royjulien.com:443/x")!) == "www.royjulien.com")
        #expect(FaviconStore.key(URL(string: "https://example.com/")!) == "example.com")
        #expect(FaviconStore.isLocal("192.168.1.20:80") && !FaviconStore.isLocal("example.com"))
    }
}
