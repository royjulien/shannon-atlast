import Testing
@testable import AtlastKit

/// Which profile a Claude's new tab opens in. Nil means: ask the user.
struct ClaudeProfileTests {
    private let known = ["me", "shop", "books"]

    @Test func unboundProjectAsks() {
        #expect(ProfileRules(name: "P").profileForNewTab(switched: nil, approved: [], known: known) == nil)
    }

    @Test func boundProjectUsesItsProfile() {
        #expect(ProfileRules(name: "P", profile: "shop").profileForNewTab(switched: nil, approved: [], known: known) == "shop")
    }

    @Test func switchingNeedsToBeAllowed() {
        let rules = ProfileRules(name: "P", profile: "shop")
        #expect(!rules.allows("books"))
        #expect(rules.profileForNewTab(switched: "books", approved: [], known: known) == "shop")
        #expect(rules.profileForNewTab(switched: "books", approved: ["books"], known: known) == "books")
        #expect(ProfileRules(name: "P", profile: "shop", also: ["books"]).profileForNewTab(switched: "books", approved: [], known: known) == "books")
    }

    /// The user rebinds the project while Claude is on the old profile: the next tab follows.
    @Test func rebindingMovesNewTabs() {
        let rules = ProfileRules(name: "P", profile: "books")
        #expect(rules.profileForNewTab(switched: "shop", approved: [], known: known) == "books")
    }

    @Test func deletedProfileAsksInsteadOfFallingBack() {
        let rules = ProfileRules(name: "P", profile: "gone", also: ["gone2"])
        #expect(rules.profileForNewTab(switched: "gone2", approved: [], known: known) == nil)
        #expect(rules.profileForNewTab(switched: nil, approved: [], known: ["me"]) == nil)
    }

    @Test func singleProfileIsNotAQuestion() {
        #expect(ProfileRules(name: "P").profileForNewTab(switched: nil, approved: [], known: ["me"]) == "me")
    }
}
