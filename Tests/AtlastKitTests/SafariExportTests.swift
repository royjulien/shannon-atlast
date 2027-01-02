import Foundation
import Testing
@testable import AtlastKit

/// Reading what Safari's File > Export Browsing Data to File… writes.
struct SafariExportTests {
    @Test func bookmarksKeepTheirFolders() {
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>
            <DT><H3 FOLDED>Favorites</H3>
            <DL><p>
                <DT><A HREF="https://apple.com/">Apple</A>
                <DT><H3>Shops &amp; more</H3>
                <DL><p>
                    <DT><A HREF="https://example.com/?a=1&amp;b=2">Example &quot;shop&quot;</A>
                </DL><p>
            </DL><p>
            <DT><A HREF="https://claude.ai/">Claude</A>
        </DL><p>
        """
        let tree = SafariExport.bookmarks(html: html)
        #expect(tree.count == 2)
        #expect(tree[0].title == "Favorites")
        #expect(tree[0].children?.first?.url == "https://apple.com/")
        let shops = tree[0].children?.last
        #expect(shops?.title == "Shops & more")
        #expect(shops?.children?.first?.url == "https://example.com/?a=1&b=2")
        #expect(shops?.children?.first?.title == "Example \"shop\"")
        #expect(tree[1].url == "https://claude.ai/")
        #expect(tree.flatMap(\.links).count == 3)
    }

    /// A file cut short: what was in the folders still open stays in them.
    @Test func bookmarksOfAFileCutShort() {
        let tree = SafariExport.bookmarks(html: "<DL><p><DT><H3>One</H3><DL><p><DT><A HREF=\"https://a.com/\">A</A><DT><H3>Two</H3><DL><p><DT><A HREF=\"https://b.com/\">B</A>")
        #expect(tree.map(\.title) == ["One"])
        #expect(tree[0].children?.map(\.title) == ["A", "Two"])
        #expect(tree[0].children?.last?.children?.map(\.url) == ["https://b.com/"])
    }

    @Test func historyFromMicroseconds() throws {
        let json = #"{"metadata":{"browser_name":"Safari","data_type":"history"},"history":[{"url":"https://apple.com/","title":"Apple","time_usec":1700000000000000,"visit_count":3},{"url":"about:blank","time_usec":1},{"url":"https://x.com/"}]}"#
        let visits = SafariExport.history(json: Data(json.utf8))
        #expect(visits.count == 1)
        #expect(visits[0].title == "Apple")
        #expect(visits[0].date == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func readsAFolderAndRefusesOtherFiles() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "safari-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        try "<DL><p><DT><A HREF=\"https://a.com/\">A</A></DL>".write(to: folder.appending(path: "Bookmarks.html"), atomically: true, encoding: .utf8)
        try "Title,URL,Username,Password,Notes,OTPAuth\nA,https://a.com/,me,secret,,\n".write(to: folder.appending(path: "Passwords.csv"), atomically: true, encoding: .utf8)
        let export = try SafariExport.read(folder)
        #expect(export.bookmarks.flatMap(\.links).count == 1)
        #expect(export.passwords.count == 1)

        let empty = fm.temporaryDirectory.appending(path: "safari-empty-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: empty) }
        #expect(throws: SafariExport.Failure.self) { try SafariExport.read(empty) }
    }
}
