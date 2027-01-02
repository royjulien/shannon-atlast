import Foundation
import Testing
@testable import ShannonCore

@Suite struct PullRequestsTests {
    @Test func readsAListWithItsChecksAndReview() {
        let json = #"""
        [{"number":12,"title":"Fix login","url":"https://github.com/o/r/pull/12","state":"OPEN","isDraft":false,
          "author":{"login":"ana"},"headRefName":"fix/login","reviewDecision":"CHANGES_REQUESTED","updatedAt":"2026-12-22T16:31:08Z",
          "statusCheckRollup":[
            {"__typename":"CheckRun","name":"build","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/1"},
            {"__typename":"CheckRun","name":"lint","status":"COMPLETED","conclusion":"SKIPPED"},
            {"__typename":"CheckRun","name":"CodeRabbit","status":"IN_PROGRESS","conclusion":""},
            {"__typename":"StatusContext","context":"vercel","state":"SUCCESS","targetUrl":"https://vercel.com/x"},
            {"__typename":"StatusContext","context":"ci/old","state":"PENDING"}]},
         {"number":13,"title":"Draft idea","url":"https://github.com/o/r/pull/13","state":"OPEN","isDraft":true,
          "author":{"login":"bo"},"headRefName":"idea","reviewDecision":"","statusCheckRollup":[]},
         {"title":"broken"}]
        """#
        let list = PullRequest.parse(list: Data(json.utf8))
        #expect(list.map(\.number) == [12, 13])
        let first = list[0]
        #expect(first.state == .open && first.review == .changesRequested && first.author == "ana" && first.branch == "fix/login")
        #expect(first.checks.failed == 1 && first.checks.running == 2 && first.checks.passed == 2)
        #expect(first.checks.firstFailure?.name == "build")
        #expect(first.checks.firstFailure?.url?.absoluteString == "https://github.com/o/r/actions/runs/1")
        #expect(first.updatedAt != nil)
        #expect(list[1].state == .draft && list[1].review == .none && list[1].checks.total == 0)
    }

    @Test func readsOneMergedWithItsMergeState() {
        let json = #"{"number":7,"title":"Done","url":"https://github.com/o/r/pull/7","state":"MERGED","isDraft":false,"author":{"login":"c"},"mergeStateStatus":"BEHIND","statusCheckRollup":null}"#
        let pr = PullRequest.parse(one: Data(json.utf8))
        #expect(pr?.state == .merged && pr?.mergeState == "BEHIND" && pr?.checks.total == 0)
        #expect(PullRequest.parse(one: Data("no pull requests found".utf8)) == nil)
    }

    @Test func findsTheRepositoryFromAnyGitHubRemote() {
        #expect(PullRequest.repo(fromRemote: "https://github.com/royjulien/shannon-atlast.git") == "royjulien/shannon-atlast")
        #expect(PullRequest.repo(fromRemote: "git@github.com:stablyai/orca.git\n") == "stablyai/orca")
        #expect(PullRequest.repo(fromRemote: "ssh://git@github.com/o/r") == "o/r")
        #expect(PullRequest.repo(fromRemote: "https://gitlab.com/o/r.git") == nil)
        #expect(PullRequest.repo(fromRemote: "https://github.com/o") == nil)
        #expect(PullRequest.repo(fromRemote: "https://ana@github.com/o/r.git") == "o/r")
        #expect(PullRequest.repo(fromRemote: "git@github.com-work:o/r.git") == "o/r", "a second account in ~/.ssh/config")
        #expect(PullRequest.repo(fromRemote: "ssh://git@ssh.github.com:443/o/r.git") == "o/r")
        #expect(PullRequest.repo(fromRemote: "https://github.com.evil.io/o/r") == nil)
        #expect(PullRequest.repo(fromRemote: "/Users/ana/repos/r") == nil)
        #expect(PullRequest.repo(fromRemote: "") == nil)
    }

    @Test func readsWhatsNeededToChangeOne() {
        let json = #"{"number":7,"title":"T","url":"https://github.com/o/r/pull/7","state":"OPEN","isDraft":false,"headRefName":"b","baseRefName":"main","headRefOid":"abc","body":"One\r\nTwo","mergeStateStatus":"CLEAN"}"#
        let pr = PullRequest.parse(one: Data(json.utf8))
        #expect(pr?.body == "One\nTwo" && pr?.base == "main" && pr?.head == "abc" && pr?.canMerge == true)
        let blocked = PullRequest.parse(one: Data(json.replacingOccurrences(of: "CLEAN", with: "BLOCKED").utf8))
        #expect(blocked?.canMerge == false)
    }

    @Test func readsHowARepositoryMerges() {
        func read(_ usual: String, squash: Bool, merge: Bool, rebase: Bool) -> PullRequest.Repository? {
            PullRequest.Repository.parse(Data("""
            {"defaultBranchRef":{"name":"trunk"},"squashMergeAllowed":\(squash),"mergeCommitAllowed":\(merge),"rebaseMergeAllowed":\(rebase),"viewerDefaultMergeMethod":"\(usual)","viewerPermission":"READ"}
            """.utf8))
        }
        #expect(read("SQUASH", squash: true, merge: true, rebase: true)?.method == .squash)
        #expect(read("MERGE", squash: true, merge: false, rebase: false)?.method == .squash, "only what the repository allows")
        #expect(read("REBASE", squash: false, merge: false, rebase: true) == .init(defaultBranch: "trunk", method: .rebase, canPush: false))
        #expect(PullRequest.Repository.parse(Data("nope".utf8)) == nil)
    }

    @Test func whenOneWentIn() {
        let list = PullRequest.parse(list: Data(#"[{"number":4,"title":"Codes","url":"https://github.com/acme/shop/pull/4","state":"MERGED","author":{"login":"ana"},"headRefName":"codes","mergedAt":"2026-12-23T23:49:27Z"},{"number":3,"title":"Search","url":"https://github.com/acme/shop/pull/3","state":"OPEN","mergedAt":null}]"#.utf8))
        #expect(list.map(\.state) == [.merged, .open] && list[0].mergedAt == Date(timeIntervalSince1970: 1_798_069_767) && list[1].mergedAt == nil)
    }
}
