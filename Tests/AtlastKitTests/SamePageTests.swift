import AppKit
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

/// Which icon a tab shows for its site.
@MainActor
struct FaviconStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "favicons-\(UUID().uuidString)")
    private let page = URL(string: "https://site.example/app/")!
    private let own = URL(string: "https://site.example/app/icon.png")!

    /// A square of `side` points, to tell one icon from another.
    private nonisolated static func icon(_ side: Int) -> Data {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
    }

    private func shows(_ side: CGFloat, _ store: FaviconStore) async -> Bool {
        for _ in 0..<200 {
            if store.images["site.example"]?.size.width == side { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// A site in a folder of a bigger one, as on GitHub Pages: nothing at /favicon.ico, and an icon its page names.
    @Test func aSiteWithoutAFaviconFileShowsTheIconItsPageNames() async {
        let own = own
        let store = FaviconStore(folder: folder) { $0 == own ? Self.icon(32) : nil }
        store.ensure("site.example")
        try? await Task.sleep(for: .milliseconds(50))
        store.loaded(page, host: "site.example", names: own)
        #expect(await shows(32, store))
    }

    @Test func aNewIconReplacesTheOneFromLastTime() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.icon(16).write(to: folder.appending(path: "site.example.png"))
        let store = FaviconStore(folder: folder) { _ in Self.icon(32) }
        store.ensure("site.example")
        #expect(store.images["site.example"]?.size.width == 16)
        store.loaded(page, host: "site.example", names: own)
        #expect(await shows(32, store))
        // And it's the one kept for next time.
        #expect(NSImage(contentsOf: folder.appending(path: "site.example.png"))?.size.width == 32)
    }

    @Test func aGuessThatComesLateDoesNotReplaceThePagesOwn() async {
        let own = own
        let store = FaviconStore(folder: folder) { url in
            if url != own { try? await Task.sleep(for: .milliseconds(150)) }
            return Self.icon(url == own ? 32 : 16)
        }
        store.ensure("site.example")
        store.loaded(page, host: "site.example", names: own)
        #expect(await shows(32, store))
        try? await Task.sleep(for: .milliseconds(300))
        #expect(store.images["site.example"]?.size.width == 32)
    }

    @Test func aPageThatNamesNoIconLeavesTheSitesAlone() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.icon(16).write(to: folder.appending(path: "site.example.png"))
        let own = own
        let store = FaviconStore(folder: folder) { Self.icon($0 == own ? 32 : 24) }
        store.loaded(page, host: "site.example", names: nil)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(store.images["site.example"]?.size.width == 16)
        #expect(NSImage(contentsOf: folder.appending(path: "site.example.png"))?.size.width == 16)
        store.loaded(page, host: "site.example", names: own)
        #expect(await shows(32, store))
    }

    /// Another project on the same port: its page names no icon, and the last project's goes.
    @Test func aLocalServerWithoutAnIconLosesTheLastProjects() async {
        let local = URL(string: "http://localhost:3000/a/b")!, icon = URL(string: "http://localhost:3000/icon.png")!
        let store = FaviconStore(folder: folder) { $0 == icon ? Self.icon(32) : nil }
        store.loaded(local, host: "localhost:3000", names: icon)
        for _ in 0..<200 where store.images["localhost:3000"] == nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(store.images["localhost:3000"]?.size.width == 32)
        store.loaded(local, host: "localhost:3000", names: nil)
        for _ in 0..<200 where store.images["localhost:3000"] != nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(store.images["localhost:3000"] == nil)
    }
}
