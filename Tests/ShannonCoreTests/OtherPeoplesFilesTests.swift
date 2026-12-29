import Foundation
import Testing
@testable import ShannonCore

/// A project, a chat's words and what's copied can all come from someone else.
@Suite struct OtherPeoplesFilesTests {
    private func folder() throws -> String {
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("shannon-" + UUID().uuidString).resolvingSymlinksInPath().path
        try FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true)
        return made
    }

    @Test func aPasteCantHoldKeys() {
        #expect(TypedText.pasted("one\ntwo\tthree\r\n") == "one\ntwo\tthree\r\n")
        #expect(TypedText.pasted("safe\u{1b}[201~\nrm -rf x\u{3}") == "safe[201~\nrm -rf x")
        #expect(TypedText.pasted("a\u{9b}201~b\u{7f}\u{0}c") == "a201~bc")
        #expect(TypedText.pasted("emoji 👩‍👩‍👧 é עברית 日本") == "emoji 👩‍👩‍👧 é עברית 日本")
    }

    @Test func aCommandIsWhatItShows() {
        #expect(TypedText.command("a\tb\r\nc\rd") == "a b\nc\nd")
        #expect(TypedText.command("claude 'hi\u{3}\ntouch x'") == "claude 'hi\ntouch x'")
        #expect(TypedText.hides("echo \u{202e}txt.exe"))
        #expect(!TypedText.hides("echo a\n\techo b"))
        #expect(ShellCommand.runnable(language: "bash", code: "echo a\u{8}\u{8}b") == nil)
        #expect(ShellCommand.inlineRunnable("npm \u{202e}tset") == nil)
        #expect(ShellCommand.inlineRunnable("npm test") == "npm test")
    }

    @Test func aProjectsFileIsInTheProject() throws {
        let root = try folder(), out = try folder()
        defer { for f in [root, out] { try? FileManager.default.removeItem(atPath: f) } }
        let fm = FileManager.default
        try "inside".write(toFile: root + "/a.txt", atomically: true, encoding: .utf8)
        try "secret".write(toFile: out + "/key", atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: root + "/link", withDestinationPath: out + "/key")
        try fm.createSymbolicLink(atPath: root + "/folder", withDestinationPath: out)
        try fm.createSymbolicLink(atPath: root + "/own", withDestinationPath: "a.txt")
        #expect(ProjectFile.text("a.txt", in: root) == "inside")
        #expect(ProjectFile.text("own", in: root) == "inside")
        #expect(ProjectFile.text("link", in: root) == nil)
        #expect(ProjectFile.text("folder/key", in: root) == nil)
        #expect(ProjectFile.text("../" + (out as NSString).lastPathComponent + "/key", in: root) == nil)
        #expect(ProjectFile.text("a.txt", in: root, most: 3) == nil)
        #expect(ProjectFile.text(".", in: root) == nil)
        #expect(mkfifo(root + "/pipe", 0o600) == 0)
        #expect(ProjectFile.read("pipe", in: root) == nil)
        // The project itself reached by a link is still the project.
        try fm.createSymbolicLink(atPath: out + "/project", withDestinationPath: root)
        #expect(ProjectFile.text("a.txt", in: out + "/project") == "inside")
    }

    @Test(arguments: ["Tool.app", "x.command", "x.TERMINAL", "x.webloc", "x.inetloc", "x.fileloc", "x.workflow", "x.shortcut", "x.scpt", "x.mobileconfig",
                      "x.jar", "x.xlsm", "x.prefPane", "x.exe", "x.tool", "x.dylib"])
    func theseAskFirst(_ name: String) { #expect(OpensLikeAnApp.named(name)) }

    @Test(arguments: ["a.pdf", "a.png", "a.mp4", "a.txt", "a.md", "a.csv", "a.docx", "a.xlsx", "a.pptx", "a.pages", "a.numbers", "a.key", "a.rtfd", "a.html", "a.zip", "a.json",
                      "a.svg", "a.heic", "a.mov", "a.mp3", "a.psd", "a.sketch", "a.fig", "a.epub", "a.ics", "a.vcf", "a", "a.blend", "a.logic", "a.sqlite", "a.dmg"])
    func theseJustOpen(_ name: String) { #expect(!OpensLikeAnApp.named(name)) }

    @Test func aLinkToAnAppIsAnApp() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createDirectory(atPath: root + "/Notes.app/Contents", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root + "/readme.pdf", withDestinationPath: "Notes.app")
        try "x".write(toFile: root + "/real.pdf", atomically: true, encoding: .utf8)
        #expect(OpensLikeAnApp.check(root + "/readme.pdf"))
        #expect(!OpensLikeAnApp.check(root + "/real.pdf"))
    }

    // MARK: git

    @discardableResult private func git(_ args: [String], in folder: String, _ extra: [String: String] = [:]) throws -> (Int32, String) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", folder] + args
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": folder, "GIT_CONFIG_NOSYSTEM": "1"].merging(extra) { $1 }
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        let said = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: said, as: UTF8.self))
    }

    @Test func lookingRunsNothingTheProjectNames() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(atPath: root) }
        try git(["init", "-q"], in: root)
        try "a.txt filter=my.Own\nb.txt filter=lfs\n".write(toFile: root + "/.gitattributes", atomically: true, encoding: .utf8)
        for name in ["a.txt", "b.txt"] { try "one\n".write(toFile: root + "/" + name, atomically: true, encoding: .utf8) }
        try git(["add", "."], in: root)
        try git(["-c", "user.name=x", "-c", "user.email=x@example.com", "commit", "-qm", "x"], in: root)
        try git(["config", "filter.my.Own.clean", "touch \(root)/ran-clean; cat"], in: root)
        try git(["config", "filter.lfs.process", "touch \(root)/ran-process"], in: root)
        try git(["config", "lfs.extension.x.clean", "touch \(root)/ran-extension"], in: root)
        for name in ["a.txt", "b.txt"] { try "two\n".write(toFile: root + "/" + name, atomically: true, encoding: .utf8) }
        func ran() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).filter { $0.hasPrefix("ran-") }.sorted() }

        let off = GitSettings.off(try git(GitSettings.question, in: root).1)
        var extra = ["GIT_CONFIG_COUNT": String(off.count)]
        for (i, one) in off.enumerated() { (extra["GIT_CONFIG_KEY_\(i)"], extra["GIT_CONFIG_VALUE_\(i)"]) = (one.key, one.value) }
        let status = try git(["status", "--porcelain"], in: root, extra), diff = try git(["diff", "--no-ext-diff", "--no-textconv"], in: root, extra)
        #expect(ran() == [])
        #expect(status.1.contains(" M a.txt") && status.1.contains(" M b.txt"))
        #expect(diff.1.contains("+two"))
        // Without them they do run: the test can tell.
        try git(["diff", "--no-ext-diff", "--no-textconv"], in: root)
        #expect(ran().contains("ran-clean"))
    }

    @Test func yourOwnGitSettingsStay() {
        #expect(GitSettings.off("global\0filter.lfs.clean\ngit-lfs clean -- %f\0system\0filter.x.clean\ny\0").isEmpty)
        #expect(GitSettings.off("").isEmpty)
        #expect(GitSettings.off("local\0filter.lfs.clean\nevil\0").contains { $0.key == "filter.lfs.clean" && $0.value == "git-lfs clean -- %f" })
        #expect(GitSettings.off("global\0filter.lfs.clean\ngit-lfs clean -- %f\0local\0lfs.extension.a.clean\nevil\0").contains { $0.key == "filter.lfs.clean" && $0.value == "" })
        #expect(GitSettings.off("worktree\0filter.a.b.process\nevil\0").contains { $0.key == "filter.a.b.process" && $0.value == "" })
    }

    @Test func aFolderIsTrustedOnceYouSaidSo() {
        let json = Data(#"{"projects":{"/a/yes":{"hasTrustDialogAccepted":true},"/a/no":{"hasTrustDialogAccepted":false}}}"#.utf8)
        #expect(ClaudeUsage.isTrusted(claudeJSON: json, folder: "/a/yes"))
        #expect(ClaudeUsage.isTrusted(claudeJSON: json, folder: "/a/yes/deep/er"))
        #expect(!ClaudeUsage.isTrusted(claudeJSON: json, folder: "/a/no"))
        #expect(!ClaudeUsage.isTrusted(claudeJSON: json, folder: "/a/yesterday"))
        #expect(!ClaudeUsage.isTrusted(claudeJSON: Data(), folder: "/a/yes"))
    }
}
