import Foundation
import Testing
@testable import ShannonCore

@Suite struct ProjectChangesTests {
    // What git 2.54 wrote for a real folder: a program, a deleted name with an accent and a space, a moved file, an edit.
    private let diff = ":100644 100644 bdc955b 0000000 M\0bin\0:100644 000000 45b983b 0000000 D\0d/é b.txt\0"
        + ":100644 100644 ea8bf77 11b3fe9 R066\0old.txt\0new.txt\0:100644 100644 0fdf397 0000000 M\0one.txt\0"
        + "-\t-\tbin\0" + "0\t1\td/é b.txt\0" + "1\t0\t\0old.txt\0new.txt\0" + "3\t2\tone.txt\0"
    private let status = " M bin\0 D d/é b.txt\0RM new.txt\0old.txt\0?? un tracked\0"

    @Test func readsWhatChanged() {
        let files = ChangedFile.read(diff: diff, status: status)
        #expect(files.map(\.path) == ["bin", "d/é b.txt", "new.txt", "one.txt", "un tracked"])
        #expect(files[0].binary && files[0].uncommitted)
        #expect(files[1].kind == .deleted && files[1].removed == 1)
        #expect(files[2].kind == .renamed && files[2].oldPath == "old.txt" && files[2].added == 1 && files[2].gitPaths == ["new.txt", "old.txt"])
        #expect(files[3].added == 3 && files[3].removed == 2 && !files[3].uncommitted, "committed already")
        #expect(files[4].untracked && files[4].uncommitted && files[4].kind == .added)
        #expect(ChangedFile.read(diff: "", status: "").isEmpty)
        // Moved in an earlier commit, edited since: its old place is gone from git, and naming it would fail the commit.
        // Told to git by hand (`git add`), it's as new as one git doesn't know; edited since a commit, it isn't.
        let staged = ChangedFile.read(diff: ":000000 100644 0 b A\0.env\0:000000 100644 0 b A\0old.key\0", status: "A  .env\0 M old.key\0")
        #expect(staged.map(\.path) == [".env", "old.key"])
        #expect(staged[0].isNew && !staged[0].untracked && staged[0].uncommitted)
        #expect(!staged[1].isNew && staged[1].uncommitted)
        #expect(files[4].isNew)
        let edited = ChangedFile.read(diff: ":100644 100644 a b R090\0old\0new\0" + "1\t0\t\0old\0new\0", status: " M new\0?? nested/\0")
        #expect(edited.map(\.gitPaths) == [["new"]])
    }

    /// What git 2.54 says for each: a new file is never sent as part of another, and one git was told to let go of goes as gone.
    @Test func aNewFileWhereAnotherWasIsItsOwn() {
        // ".env" moved in an earlier commit; a new one was written in its place.
        let moved = ChangedFile.read(diff: ":100644 100644 a b R100\0.env\0.env.example\0" + "0\t0\t\0.env\0.env.example\0", status: "?? .env\0")
        #expect(moved.map(\.path) == [".env.example", ".env"])
        #expect(!moved[0].uncommitted && moved[0].gitPaths == [".env.example"])
        #expect(moved[1].isNew && moved[1].untracked && moved[1].uncommitted && moved[1].kind == .added && moved[1].mayHoldSecrets)
        // Deleted in an earlier commit, and there again.
        let back = ChangedFile.read(diff: ":100644 000000 a 0 D\0.env\0" + "0\t3\t.env\0", status: "?? .env\0")
        #expect(back.map(\.kind) == [.added] && back[0].isNew && back[0].untracked && back[0].removed == 0)
        // Moved with `git mv` and not committed: the move is one, the new file another.
        let both = ChangedFile.read(diff: ":100644 100644 a b R100\0a.txt\0b.txt\0" + "0\t0\t\0a.txt\0b.txt\0", status: "R  b.txt\0a.txt\0?? a.txt\0")
        #expect(both.map(\.path) == ["a.txt", "b.txt"])
        #expect(both[0].isNew && both[0].gitPaths == ["a.txt"] && both[1].movedFrom == "a.txt")
        // `git rm --cached`: still in the folder, gone from git.
        let letGo = ChangedFile.read(diff: ":100644 000000 a 0 D\0.env\0" + "0\t3\t.env\0", status: "D  .env\0?? .env\0")
        #expect(letGo.map(\.kind) == [.deleted] && letGo[0].uncommitted && !letGo[0].isNew && !letGo[0].untracked)
        // Moved in a commit, and the old place taken out of git since the one before: its own place goes with it.
        let late = ChangedFile.read(diff: ":100644 100644 a b R060\0old\0new\0" + "4\t4\t\0old\0new\0", status: "D  old\0A  new\0")
        #expect(late.map(\.gitPaths) == [["new", "old"]])
    }

    @Test func aFileMovedWithoutTellingGitIsOneLine() {
        let raw = ":100644 000000 aaaa 0000000 D\0guide.md\0:100644 000000 bbbb 0000000 D\0logo.png\0:100644 000000 aaaa 0000000 D\0copy.md\0"
        let files = ChangedFile.read(diff: raw + "0\t24\tguide.md\0-\t-\tlogo.png\0" + "0\t24\tcopy.md\0",
                                     status: " D guide.md\0 D logo.png\0 D copy.md\0?? docs/guide.md\0?? other.png\0?? .env\0")
        let before = ChangedFile.heldBefore(diff: raw + "0\t24\tguide.md\0")
        #expect(before == ["guide.md": "aaaa", "logo.png": "bbbb", "copy.md": "aaaa"])
        let joined = ChangedFile.joiningMoves(files, before: before, now: ["docs/guide.md": "aaaa", "other.png": "cccc", ".env": "dddd"])
        #expect(joined.map(\.path) == ["copy.md", "docs/guide.md", "logo.png", "other.png", ".env"])
        #expect(joined[1].kind == .renamed && joined[1].oldPath == "guide.md" && joined[1].gitPaths == ["docs/guide.md", "guide.md"])
        #expect(joined[1].uncommitted && !joined[1].untracked && joined[1].added == 0 && joined[1].removed == 0)
        #expect(joined[0].kind == .deleted, "it held the same, but the new one is guide.md")
        #expect(ChangedFile.joiningMoves(files, before: [:], now: [:]) == files)
    }

    @Test func aFileChangedBackIsStillAChangeToSend() {
        // Added and committed on the branch, then deleted: no difference from the base, but the branch has it.
        let files = ChangedFile.read(diff: "", status: " D gone.txt\0 M back.txt\0")
        #expect(files.map(\.path) == ["back.txt", "gone.txt"])
        #expect(files.count { $0.uncommitted } == 2)
        #expect(files[1].kind == .deleted)
    }

    @Test func knowsWhatMayHoldSecrets() {
        for path in [".env", "app/.env.local", ".env.production", "certs/server.pem", "AuthKey_ABC.p8", "home/.ssh/id_ed25519", "config/secrets.yml",
                     "service-account-prod.json", "credentials.json", "sparkle_ed25519.key"] {
            #expect(ChangedFile.mayHoldSecrets(path), "\(path)")
        }
        for path in [".env.example", "env.swift", "Sources/Keys.swift", "id_ed25519.pub", "secrets/README.md", "package.json", "docs/credentials.md"] {
            #expect(!ChangedFile.mayHoldSecrets(path), "\(path)")
        }
        #expect(ChangedFile.isGenerated("web/package-lock.json") && ChangedFile.isGenerated("dist/app.js") && !ChangedFile.isGenerated("src/dist.ts"))
    }

    // MARK: From changes to a pull request

    private let edit = ChangedFile(path: "a.swift", kind: .modified, uncommitted: true)
    private let env = ChangedFile(path: ".env", kind: .added, uncommitted: true, untracked: true)

    @Test func onTheMainBranchItMakesOneFirst() {
        let s = ShipState(branch: "main", base: "main", uncommitted: [edit, env])
        #expect(Shipping.steps(s, leavingOut: [".env"]) == .success([.branch, .commit(["a.swift"]), .push, .create]))
        #expect(Shipping.steps(ShipState(branch: nil, base: "main", uncommitted: [edit])) == .success([.branch, .commit(["a.swift"]), .push, .create]))
        #expect(Shipping.steps(ShipState(branch: "main", base: "main", ahead: 2)) == .success([.branch, .push, .create]))
        #expect(Shipping.steps(ShipState(branch: "main", base: "main", uncommitted: [env]), leavingOut: [".env"]) == .failure(.nothingToSend))
    }

    @Test func pressedAgainItGoesOnFromWhereItStopped() {
        // The branch was made and the commit too; the push failed.
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", ahead: 1, unpushed: 1)) == .success([.push, .create]))
        // The push went through; making the pull request failed.
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", ahead: 1)) == .success([.push, .create]))
        // All done.
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", ahead: 1, pull: .open)) == .failure(.nothingToSend))
    }

    @Test func anOpenOneOnlyGetsWhatsNew() {
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", uncommitted: [edit], ahead: 1, pull: .open)) == .success([.commit(["a.swift"]), .push]))
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", ahead: 2, unpushed: 1, pull: .draft)) == .success([.push]))
    }

    @Test func afterAMergeItStartsAgainFromTheBase() {
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", uncommitted: [edit], ahead: 1, pull: .merged))
                == .success([.branchFromBase, .commit(["a.swift"]), .push, .create]))
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", ahead: 1, pull: .merged)) == .failure(.nothingToSend))
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", uncommitted: [edit], ahead: 2, pull: .merged, movedOn: true)) == .failure(.movedOn))
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", uncommitted: [edit], ahead: 1, pull: .closed)) == .success([.commit(["a.swift"]), .push, .create]))
    }

    @Test func leavesAnUnfinishedMergeAlone() {
        #expect(Shipping.steps(ShipState(branch: "fix", base: "main", unfinished: "merge", uncommitted: [edit])) == .failure(.unfinished("merge")))
    }

    @Test func namesBranchesAndCommits() {
        #expect(Shipping.branchName(for: "Fix the login button!") == "fix-the-login-button")
        #expect(Shipping.branchName(for: "Été : réglages d’écran") == "ete-reglages-d-ecran")
        #expect(Shipping.branchName(for: "修复") == "changes")
        #expect(Shipping.branchName(for: "HEAD") == "changes")
        let long = Shipping.branchName(for: String(repeating: "word ", count: 40))
        #expect(long.count <= 48 && !long.hasSuffix("-"))
        #expect(Shipping.branchName(for: "Fix it", taken: ["fix-it", "fix-it-2"].contains) == "fix-it-3")
        #expect(Shipping.title(fromBranch: "fix/login-button") == "Fix login button")
        #expect(Shipping.title(fromBranch: "ana/fix/login_page") == "Fix login page")
        #expect(Shipping.message(for: [edit]) == "Update a.swift")
        #expect(Shipping.message(for: [env, ChangedFile(path: "x/b.md", kind: .added), edit]) == "Update .env and 2 more files")
        #expect(Shipping.message(for: [env, ChangedFile(path: "x/b.md", kind: .added)]) == "Add .env and b.md")
    }

    // MARK: The files

    @Test func showsFilesAsFolders() {
        let tree = FileTree(["README.md", "Sources/App/main.swift", "Sources/App/Views/A.swift", "Sources/App/Views/B.swift", "docs/a.md", "docs/img/x.png", "file10", "file2"])
        #expect(tree.rows(open: []).map(\.name) == ["docs", "Sources/App", "file2", "file10", "README.md"])
        let open = tree.rows(open: ["Sources/App"])
        #expect(open.map(\.path) == ["docs", "Sources/App", "Sources/App/Views", "Sources/App/main.swift", "file2", "file10", "README.md"])
        #expect(open.map(\.depth) == [0, 0, 1, 1, 0, 0, 0])
        #expect(tree.count == 8)
        #expect(FileTree([]).rows(open: []).isEmpty)
    }
}

@Suite struct UnifiedDiffTests {
    @Test func readsAPatch() {
        let patch = """
        diff --git a/one.txt b/one.txt
        index 0fdf397..1c2e3f4 100644
        --- a/one.txt
        +++ b/one.txt
        @@ -1,4 +1,4 @@ func top() {
         a
        --- not a header
        +++ nor this
         c

        @@ -20 +20,2 @@
         x
        +y\r
        diff --git a/old name.txt b/new name.txt
        similarity index 90%
        rename from old name.txt
        rename to new name.txt
        diff --git a/pic.png b/pic.png
        new file mode 100644
        index 0000000..bdc955b
        Binary files /dev/null and b/pic.png differ
        diff --git "a/d/\\303\\251.txt" "b/d/\\303\\251.txt"
        deleted file mode 100644
        index 45b983b..0000000
        --- "a/d/\\303\\251.txt"
        +++ /dev/null
        @@ -1 +0,0 @@
        -hi
        \\ No newline at end of file
        diff --git a/empty b/empty
        new file mode 100644
        index 0000000..e69de29
        """
        let files = FileDiff.parse(patch)
        #expect(files.map(\.path) == ["one.txt", "new name.txt", "pic.png", "d/é.txt", "empty"])
        let one = files[0]
        #expect(one.hunks.count == 2 && one.hunks[0].heading == "func top() {")
        #expect(one.hunks[0].lines == [.init(.context, 1, "a"), .init(.removed, 2, "-- not a header"), .init(.added, 2, "++ nor this"), .init(.context, 3, "c"), .init(.context, 4, "")])
        #expect(one.hunks[1].lines == [.init(.context, 20, "x"), .init(.added, 21, "y")], "a Windows line without its return")
        #expect(one.added == 2 && one.removed == 1)
        #expect(files[1].kind == .renamed && files[1].oldPath == "old name.txt" && files[1].hunks.isEmpty)
        #expect(files[2].kind == .added && files[2].binary)
        #expect(files[3].kind == .deleted && files[3].hunks[0].lines == [.init(.removed, 1, "hi")])
        #expect(files[4].kind == .added && files[4].hunks.isEmpty)
        #expect(FileDiff.parse("").isEmpty)
    }

    @Test func aNewFileIsAllNew() {
        let new = FileDiff.whole("a\nb\n", path: "n.txt")
        #expect(new.kind == .added && new.hunks[0].lines == [.init(.added, 1, "a"), .init(.added, 2, "b")])
        #expect(FileDiff.whole("", path: "n").hunks.isEmpty)
        #expect(FileDiff.whole("a", path: "n", as: .context).hunks[0].lines == [.init(.context, 1, "a")])
    }

    @Test func findsThePartOfALineThatChanged() {
        let part = FileDiff.changedPart(old: "let size = 12", new: "let size = 144")
        #expect(part?.old == NSRange(location: 12, length: 1) && part?.new == NSRange(location: 12, length: 2))
        #expect(FileDiff.changedPart(old: "one thing", new: "quite another line") == nil, "nothing in common")
        #expect(FileDiff.changedPart(old: "same", new: "same") == nil)
        let emoji = FileDiff.changedPart(old: "mood is 😀 ok", new: "mood is 😁 ok")
        #expect(emoji?.old == NSRange(location: 8, length: 2), "never half a character")
        #expect(FileDiff.changedPart(old: "aa a", new: "aa aa a") != nil)
    }

    /// A chat is shown the copy of its project its AI works in, and nobody else's project.
    @Test func aChatIsFollowedToItsCopyOfTheProject() {
        let main = ProjectSpot(said: "/p/shop\n.git", in: "/p/shop"), inside = ProjectSpot(said: "/p/shop\n../.git", in: "/p/shop/src")
        let copy = ProjectSpot(said: "/p/shop/.claude/worktrees/news\n/p/shop/.git", in: "/p/shop/.claude/worktrees/news")
        let other = ProjectSpot(said: "/p/blog\n.git", in: "/p/blog"), none = ProjectSpot(said: nil, in: "/p")
        #expect(main.shared == "/p/shop/.git" && inside == main && none == ProjectSpot())
        #expect(main.follows(to: copy, from: "/p/shop") && copy.follows(to: main, from: "/p/shop/.claude/worktrees/news"))
        #expect(!main.follows(to: other, from: "/p/shop"), "a look at another project")
        #expect(!main.follows(to: none, from: "/p/shop"), "gone, or a folder for passing files")
        // Started in a folder of projects: the one it works in. Not one from somewhere else.
        #expect(none.follows(to: other, from: "/p") && !none.follows(to: other, from: "/q") && !none.follows(to: other, from: "/p/bl"))
    }

    @Test func theFolderAnAIWorksInByNow() {
        func line(_ folder: String, _ more: String = "") -> String { #"{"type":"user","isSidechain":false\#(more),"cwd":"\#(folder)","sessionId":"a"}"# }
        func folder(_ lines: [String], known: String? = nil) -> String? { ClaudeTranscriptState.folder(in: Data(lines.joined(separator: "\n").utf8), known: known) }
        #expect(folder([line("/p/shop"), line("/p/shop/copy"), #"{"type":"ai-title","aiTitle":"Shop"}"#]) == "/p/shop/copy")
        #expect(folder([line("/p/shop"), line("/p/shop/copy")], known: "/p/shop") == "/p/shop/copy")
        #expect(folder([line("/p/shop")], known: "/p/shop") == "/p/shop")
        #expect(folder([line(##"/p/café \"x\""##)]) == "/p/café \"x\"")
        // An agent's folder isn't the chat's; a line that quotes one isn't one; nor is one that was cut off.
        #expect(folder([line("/p/shop"), #"{"isSidechain":true,"cwd":"/p/agent"}"#]) == "/p/shop")
        #expect(folder([line("/p/shop"), line("/p/shop", #","text":"{\"cwd\":\"/tmp\"}""#)]) == "/p/shop")
        #expect(folder([line("/p/shop"), #"{"type":"user","cwd":"/p/shop/co"#]) == "/p/shop")
        #expect(folder([#"{"type":"ai-title","aiTitle":"Shop"}"#]) == nil && folder([]) == nil)
        #expect(ClaudeTranscriptState.reading(Data(line("/p/shop").utf8), cutFirst: false).folder == "/p/shop")
    }
}
