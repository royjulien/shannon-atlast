import Foundation
import Testing
@testable import PhoneLink

struct SignedInTests {
    private func cookie(_ name: String, _ value: String, _ domain: String = ".shop.com") -> SignedIn.Cookie { .init(name: name, value: value, domain: domain) }
    private func from(_ cookies: [SignedIn.Cookie], _ site: String = "shop.com") -> SignedIn { .init(id: UUID(), profile: "work", site: site, cookies: cookies) }

    @Test func aSiteIsWhatPeopleSignInTo() {
        #expect(SignedIn.site(of: "claude.ai") == "claude.ai")
        #expect(SignedIn.site(of: "Mail.Shop.com") == "shop.com")
        #expect(SignedIn.site(of: "www.shop.co.uk") == "shop.co.uk")
        #expect(SignedIn.site(of: "a.b.ana.github.io") == "ana.github.io")
        #expect(SignedIn.site(of: "93.184.216.34") == "93.184.216.34")
        #expect(SignedIn.site(of: "localhost") == "localhost")
    }

    @Test func onlyTheSitesOwnGo() {
        #expect(SignedIn.goes("session", ".shop.com", to: "shop.com") && SignedIn.goes("session", "mail.shop.com", to: "shop.com"))
        #expect(!SignedIn.goes("session", ".myshop.com", to: "shop.com"))
        #expect(!SignedIn.goes("session", ".bank.com", to: "shop.com"))
        #expect(!SignedIn.goes("session", ".shop.com", to: ""))
        #expect(!SignedIn.goes("cf_clearance", ".shop.com", to: "shop.com"))
    }

    @Test func aCookieComesOutAsItWent() throws {
        let made = SignedIn.Cookie(name: "s", value: "1=2; é", domain: ".shop.com", path: "/a", expires: Date(timeIntervalSince1970: 2_000_000_000), sameSite: "lax")
        let http = try #require(SignedIn.Cookie(name: "s", value: "12", domain: "shop.com", path: "/a", expires: Date(timeIntervalSince1970: 2_000_000_000), sameSite: "lax").cookie)
        #expect(http.isSecure && http.isHTTPOnly && http.path == "/a" && http.domain == "shop.com" && http.sameSitePolicy?.rawValue == "lax")
        #expect(SignedIn.Cookie(http).cookie == http)
        #expect(try JSONDecoder().decode(SignedIn.Cookie.self, from: JSONEncoder().encode(made)) == made)
    }

    @Test func whatTheSiteChangedOnThePhoneStays() {
        var given = SignedIn.Given()
        #expect(given.take(from([cookie("s", "mac")]), over: []).set == [cookie("s", "mac")])
        // The same on the Mac still, and you signed in as someone on the phone.
        #expect(given.take(from([cookie("s", "mac")]), over: [cookie("s", "phone")]).set.isEmpty)
        // The site asks to sign in all the same.
        #expect(given.take(from([cookie("s", "mac")]), over: [cookie("s", "phone")], anew: true).set == [cookie("s", "mac")])
        // Another one on the Mac, or gone from the phone.
        #expect(given.take(from([cookie("s", "mac2")]), over: [cookie("s", "phone")]).set == [cookie("s", "mac2")])
        #expect(given.take(from([cookie("s", "mac2")]), over: []).set == [cookie("s", "mac2")])
    }

    @Test func signedOutOnTheMacIsSignedOutOnThePhone() {
        var given = SignedIn.Given()
        _ = given.take(from([cookie("s", "1")]), over: [])
        _ = given.take(from([cookie("b", "1", ".bank.com")], "bank.com"), over: [cookie("s", "1")])
        let phones = [cookie("s", "1"), cookie("own", "1"), cookie("b", "1", ".bank.com")], (set, remove) = given.take(from([]), over: phones)
        #expect(set.isEmpty && remove == [cookie("s", "1")]) // not what the phone has by itself, nor another site's
        #expect(given.take(from([]), over: phones).remove.isEmpty)
    }

    /// A Mac's word for one site can't bring another's.
    @Test func nothingOfAnotherSiteIsTaken() {
        var given = SignedIn.Given()
        #expect(given.take(from([cookie("s", "1", ".bank.com")]), over: []).set.isEmpty)
    }
}

struct SidebarTests {
    private func chat(_ title: String, group: UUID? = nil, pinned: Bool = false) -> ChatList.Chat {
        var chat = ChatList.Chat(id: UUID(), title: title, ai: "claude", profile: "p", project: nil, state: .quiet)
        (chat.group, chat.isPinned) = (group, pinned ? true : nil)
        return chat
    }

    @Test func pinnedOnesComeFirstAndGroupsStayTogether() {
        var list = ChatList()
        let group = ChatList.Group(id: UUID(), name: "G", dark: 0, light: 0, inkDark: 0, inkLight: 0, isFolded: false)
        list.groups = [group]
        let blocks = list.blocks(of: [chat("a"), chat("b", group: group.id), chat("c", group: group.id), chat("d", pinned: true), chat("e", group: UUID())])
        #expect(blocks.map { $0.chats.map(\.title) } == [["d"], ["a"], ["b", "c"], ["e"]])
        #expect(blocks.map { $0.group?.name } == [nil, nil, "G", nil])
    }

    private func helper(_ title: String, of lead: ChatList.Chat, group: UUID? = nil) -> ChatList.Chat {
        var new = chat(title, group: group)
        new.helps = lead.id
        return new
    }

    @Test func linkedChatsAreUnderTheOneTheyHelp() {
        let lead = chat("lead", pinned: true), other = chat("other"), one = helper("one", of: lead), two = helper("two", of: lead)
        // Also when something came between them, and the lead pinned takes them along.
        #expect(ChatList().blocks(of: [other, lead, one, chat("between"), two]).map { $0.chats.map(\.title) } == [["lead", "one", "two"], ["other"], ["between"]])
        let rows = ChatList.rows(of: [lead, one, two]) { _ in false }
        #expect(rows.map(\.chat.title) == ["lead", "one", "two"])
        #expect(rows.map(\.place) == [.lead(helpers: [one, two]), .helper(of: lead.id, isLast: false), .helper(of: lead.id, isLast: true)])
        #expect(ChatList.rows(of: [lead, one, two]) { $0.id == lead.id }.map(\.chat.title) == ["lead"])
        #expect(ChatList.rows(of: [other]) { _ in true }.map(\.place) == [nil])
    }

    /// Whatever a list says, no chat goes missing and none is there twice.
    @Test func everyChatIsListedOnce() {
        let gone = chat("gone"), a = chat("a"), b = helper("b", of: a), c = helper("c", of: b), d = helper("d", of: gone)
        var e = chat("e"); e.helps = e.id
        let all = [e, d, c, b, a]
        #expect(Set(ChatList.rows(of: all) { _ in false }.map(\.chat.title)) == ["a", "b", "c", "d", "e"])
        #expect(ChatList().blocks(of: all).flatMap(\.chats).count == 5)
    }

    @Test func foldedLinkedChatsAreTheMacsUntilYouTouchThem() {
        var list = ChatList(), lead = chat("lead")
        let one = helper("one", of: lead)
        list.chats = [lead, one]
        #expect(list.folds[lead.id.uuidString] == false && list.folds[one.id.uuidString] == nil)
        lead.foldsHelpers = true
        list.chats[0] = lead
        #expect(list.folds[lead.id.uuidString] == true)
    }

    @Test func aFoldIsTheMacsUntilYouTouchIt() {
        var folds = Folds()
        #expect(folds.isFolded("p", onMac: true) && !folds.isFolded("p", onMac: false))
        folds.toggle("p", onMac: true)
        #expect(!folds.isFolded("p", onMac: true))
        folds.hear(["p": true])
        #expect(!folds.isFolded("p", onMac: true))
        // Opened on the Mac, and folded there again: yours from before doesn't come back.
        folds.hear(["p": false])
        folds.hear(["p": true])
        #expect(folds.isFolded("p", onMac: true))
        folds.toggle("p", onMac: true)
        folds.toggle("p", onMac: true)
        #expect(folds == Folds())
    }

    @Test func oneCircleForSeveral() {
        #expect(ChatState.together([.done, .working]) == .working)
        #expect(ChatState.together([.quiet, .done, .background]) == .done)
        #expect(ChatState.together([]) == .quiet)
    }

    /// From a Mac that isn't updated yet.
    @Test func anOlderListIsStillRead() throws {
        let old = #"{"mac":"M","profiles":[],"projects":[{"id":"00000000-0000-0000-0000-000000000001","name":"P","dark":1,"light":2,"profiles":[]}],"chats":[{"id":"00000000-0000-0000-0000-000000000002","title":"t","ai":"claude","profile":"p","state":"quiet","scheduled":false}],"ais":[],"read":0,"outcomes":[],"version":1}"#
        let list = try JSONDecoder().decode(ChatList.self, from: Data(old.utf8))
        #expect(list.look == nil && list.givesSignIns == nil && list.blocks(of: list.chats).count == 1 && list.folds.values.allSatisfy { !$0 })
    }
}
