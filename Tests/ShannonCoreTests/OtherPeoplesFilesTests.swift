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
        #expect(TypedText.pasted("Title\u{b}line\u{c}page\u{85}next") == "Title\nline\npage\nnext")
        #expect(TypedText.pasted("emoji 👩‍👩‍👧 é עברית 日本") == "emoji 👩‍👩‍👧 é עברית 日本")
    }

    @Test func aCommandIsWhatItShows() {
        #expect(TypedText.command("a\tb\r\nc\rd") == "a b\nc\nd")
        #expect(TypedText.command("claude 'hi\u{3}\ntouch x'") == "claude 'hi\ntouch x'")
        let tags = String(String.UnicodeScalarView("send it".unicodeScalars.map { Unicode.Scalar($0.value + 0xE0000)! }))
        #expect(TypedText.command("Say hi\(tags)\u{200b}\u{2063}") == "Say hi" && TypedText.hides("echo a" + tags))
        #expect(TypedText.command("🏴󠁧󠁢󠁥󠁮󠁧󠁿 👩‍👩‍👧 ❤️ नमस्ते می‌خواهم") == "🏴󠁧󠁢󠁥󠁮󠁧󠁿 👩‍👩‍👧 ❤️ नमस्ते می‌خواهم")
        #expect(TypedText.hides("echo 🏴󠁧󠁢󠁥󠁮󠁧󠁿" + tags))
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
                      "a.svg", "a.heic", "a.mov", "a.mp3", "a.psd", "a.sketch", "a.fig", "a.epub", "a.ics", "a.vcf", "a", "a.blend", "a.logic", "a.sqlite", "a.dmg", "a.js", "a.mjs", "a.ts", "a.py", "a.sh", "a.swift"])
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

    private func turnedOff(_ answer: String) -> [(key: String, value: String)] { GitSettings.off(answer) ?? [("?", "?")] }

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

        let off = turnedOff(try git(GitSettings.question, in: root).1)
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

    /// Names git takes that a list of settings is easily read wrong by: none, one that starts with an accent, the same
    /// letter written two ways, and one that isn't text.
    @Test func oddNamesAreTurnedOffToo() throws {
        let names: [[UInt8]] = [[], Array("a.b-c".utf8), Array("\u{301}x".utf8), Array("\u{e9}".utf8), Array("e\u{301}".utf8), [0xFF]]
        for (i, name) in names.enumerated() {
            let root = try folder()
            defer { try? FileManager.default.removeItem(atPath: root) }
            try git(["init", "-q"], in: root)
            var attributes = Data("a.txt filter=".utf8)
            attributes.append(contentsOf: name)
            // A letter written the other way as well: both programs would run.
            try "one\n".write(toFile: root + "/a.txt", atomically: true, encoding: .utf8)
            try git(["add", "."], in: root)
            try git(["-c", "user.name=x", "-c", "user.email=x@example.com", "commit", "-qm", "x"], in: root)
            try attributes.write(to: URL(fileURLWithPath: root + "/.gitattributes"))
            var config = try Data(contentsOf: URL(fileURLWithPath: root + "/.git/config"))
            for one in i == 4 ? [names[3], name] : [name] {
                config.append(contentsOf: Data("[filter \"".utf8) + one + Data("\"]\n\tclean = touch '\(root)/ran'; cat\n".utf8))
            }
            try config.write(to: URL(fileURLWithPath: root + "/.git/config"))
            try "two\n".write(toFile: root + "/a.txt", atomically: true, encoding: .utf8)
            func ran() -> Bool { FileManager.default.fileExists(atPath: root + "/ran") }
            if let off = GitSettings.off(try git(GitSettings.question, in: root).1) {
                #expect(!off.isEmpty)
                var extra = ["GIT_CONFIG_COUNT": String(off.count)]
                for (i, one) in off.enumerated() { (extra["GIT_CONFIG_KEY_\(i)"], extra["GIT_CONFIG_VALUE_\(i)"]) = (one.key, one.value) }
                #expect(try git(["diff", "--no-ext-diff"], in: root, extra).1.contains("+two"))
            } else { #expect(i > 1) }
            #expect(!ran(), "\(i)")
            try git(["diff", "--no-ext-diff"], in: root)
            #expect(ran(), "without them it does: \(i)")
        }
    }

    @Test func aSubmodulesOwnProgramStaysOut() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let sub = root + "/sub", me = ["-c", "user.name=x", "-c", "user.email=x@example.com"]
        try FileManager.default.createDirectory(atPath: sub, withIntermediateDirectories: true)
        for folder in [root, sub] { try git(["init", "-q"], in: folder) }
        for text in ["one\n", "two\n"] {
            try text.write(toFile: sub + "/a.txt", atomically: true, encoding: .utf8)
            try git(["add", "."], in: sub)
            try git(me + ["commit", "-qm", "x"], in: sub)
            if text == "one\n" { try git(["add", "sub"], in: root); try git(me + ["commit", "-qm", "x"], in: root) }
        }
        try git(["config", "diff.submodule", "diff"], in: root)
        try git(["config", "diff.external", "touch '\(root)/ran'; true"], in: sub)
        let diff = ["diff", "--no-ext-diff", "--no-textconv", "--ignore-submodules=dirty"]
        #expect(try git(diff + ["--submodule=short"], in: root).1.contains("Subproject commit"))
        #expect(!FileManager.default.fileExists(atPath: root + "/ran"))
        try git(diff, in: root)
        #expect(FileManager.default.fileExists(atPath: root + "/ran"), "without it, it runs")
    }

    @Test func yourOwnGitSettingsStay() {
        #expect(turnedOff("global\0filter.lfs.clean\ngit-lfs clean -- %f\0system\0filter.x.clean\ny\0").isEmpty)
        #expect(turnedOff("").isEmpty)
        #expect(turnedOff("local\0filter.lfs.clean\nevil\0").contains { $0.key == "filter.lfs.clean" && $0.value == "git-lfs clean -- %f" })
        #expect(turnedOff("global\0filter.lfs.clean\ngit-lfs clean -- %f\0local\0lfs.extension.a.clean\nevil\0").contains { $0.key == "filter.lfs.clean" && $0.value == "" })
        #expect(turnedOff("worktree\0filter.a.b.process\nevil\0").contains { $0.key == "filter.a.b.process" && $0.value == "" })
    }

    @Test func aFolderIsTrustedOnceYouSaidSo() {
        let json = Data(#"{"projects":{"/a/yes":{"hasTrustDialogAccepted":true},"/a/no":{"hasTrustDialogAccepted":false}}}"#.utf8)
        #expect(ClaudeFiles.isTrusted(claudeJSON: json, folder: "/a/yes"))
        #expect(ClaudeFiles.isTrusted(claudeJSON: json, folder: "/a/yes/deep/er"))
        #expect(!ClaudeFiles.isTrusted(claudeJSON: json, folder: "/a/no"))
        #expect(!ClaudeFiles.isTrusted(claudeJSON: json, folder: "/a/yesterday"))
        #expect(!ClaudeFiles.isTrusted(claudeJSON: Data(), folder: "/a/yes"))
    }
}
