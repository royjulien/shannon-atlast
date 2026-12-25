import Foundation
import Testing
@testable import AtlastKit

@Suite struct FormEntriesTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func entry(_ site: String?, _ field: String, _ value: String, count: Int = 1, ago: TimeInterval = 0) -> FormEntry {
        FormEntry(site: site, field: field, value: value, count: count, lastUsed: now.addingTimeInterval(-ago))
    }

    @Test func thisSiteFirstThenElsewhereAndChrome() {
        let all = [entry(nil, "customer_id", "C-9001", count: 9),
                   entry("shop.com", "customer_id", "C-1234"),
                   entry("other.com", "customer_id", "C-5555", count: 3),
                   entry("shop.com", "zip", "94110")]
        let got = FormEntries.suggestions(all, field: "Customer_ID", site: "shop.com", typed: "")
        #expect(got.map(\.value) == ["C-1234", "C-9001", "C-5555"])
        #expect(FormEntries.suggestions(all, field: "customer_id", site: "shop.com", typed: "c-9").map(\.value) == ["C-9001"])
        // What's already in the field isn't offered again.
        #expect(FormEntries.suggestions(all, field: "zip", site: "shop.com", typed: "94110").isEmpty)
    }

    @Test func spellingsAreOne() {
        let all = [entry(nil, "city", "ABREST", count: 4), entry(nil, "city", "Abrest", count: 3), entry(nil, "city", "VICHY", count: 2),
                   entry(nil, "city", "Vichy", count: 6), entry(nil, "city", "Calabasas", count: 5), entry("a.com", "city", "calabasas")]
        #expect(FormEntries.suggestions(all, field: "city", site: "b.com", typed: "").map(\.value) == ["Vichy", "Abrest", "Calabasas"])
        // Typed here in any spelling: first.
        #expect(FormEntries.suggestions(all, field: "city", site: "a.com", typed: "").map(\.value) == ["Calabasas", "Vichy", "Abrest"])
        #expect(FormEntries.suggestions([entry(nil, "n", "roy"), entry(nil, "n", "Roy")], field: "n", site: "a.com", typed: "Ro").map(\.value) == ["Roy"])
        #expect(FormEntries.suggestions([entry(nil, "n", "roy")], field: "n", site: "a.com", typed: "").map(\.value) == ["roy"])
    }

    @Test func accountsInOrder() {
        func login(_ host: String, _ name: String, ago: TimeInterval) -> SavedLogin {
            SavedLogin(site: "https://\(host)/", username: name, lastUsed: now.addingTimeInterval(-ago))
        }
        let all = [login("www.google.com", "ana@a.com", ago: 1), login("accounts.google.com", "Ana@a.com", ago: 50), login("accounts.google.com", "bo@a.com", ago: 9),
                   login("www.google.com", "support", ago: 3), login("accounts.google.com", "support", ago: 30), login("mail.google.com", "zoe@a.com", ago: 2)]
        func names(_ named: Set<String> = []) -> [String] { all.ordered(at: "accounts.google.com", named: named).map { "\($0.username) \($0.host.prefix(3))" } }
        #expect(names() == ["bo@a.com acc", "support acc", "Ana@a.com acc", "zoe@a.com mai", "support www"])
        #expect(names(["ana@a.com"]).first == "Ana@a.com acc")
        #expect(names(["zoe@a.com"]).first == "zoe@a.com mai")
    }

    @Test func sendingAgainCounts() {
        let one = FormEntries.merged([], adding: [entry("a.com", "id", "42")])
        let two = FormEntries.merged(one, adding: [entry("a.com", "ID", "42")])
        #expect(two.count == 1 && two[0].count == 2)
    }

    @Test func whatIsKeptInAFileReadsBack() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "kept-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Profiles/a/entries.json"), all = [entry("a.com", "id", "42", ago: 0.5)]
        let missing: [FormEntry]? = Atlast.read(file)
        #expect(missing == nil)
        #expect(Atlast.write(all, to: file)) // making its folders
        #expect(Atlast.read(file) == all)
        try Data("{".utf8).write(to: file)
        let broken: [FormEntry]? = Atlast.read(file)
        #expect(broken == nil)
    }

    @Test func cardNumbersAndParagraphsAreNotKept() {
        #expect(!FormEntries.worthKeeping("4242 4242 4242 4242"))
        #expect(!FormEntries.worthKeeping("line one\nline two"))
        #expect(FormEntries.worthKeeping("1234567890123")) // 13 digits, not a card
        #expect(FormEntries.worthKeeping("PO-55812"))
    }
}
