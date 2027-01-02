import Foundation
import Testing
@testable import ShannonCore

/// The videos your chats made, from chat files written the way each AI's app writes them.
struct MadeVideosTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "videos-\(UUID().uuidString)")
    private var claude: URL { root.appending(path: "claude/projects") }
    private let shop = "/Users/ana/shop"

    private func line(_ object: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self) }

    private func write(_ lines: [String], to path: String) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    private func you(_ text: String, _ time: String) -> String {
        line(["type": "user", "timestamp": time, "cwd": shop, "message": ["role": "user", "content": text]])
    }
    private func says(_ text: String, _ time: String) -> String {
        line(["type": "assistant", "timestamp": time, "cwd": shop, "message": ["content": [["type": "text", "text": text]]]])
    }
    private func runs(_ command: String, _ time: String) -> String {
        line(["type": "assistant", "timestamp": time, "cwd": shop, "message": ["content": [["type": "tool_use", "id": "t", "name": "Bash", "input": ["command": command]]]]])
    }
    private func date(_ s: String) -> Date { try! Date.ISO8601FormatStyle().parse(s) }

    /// The disk: each path, when it was made, how big.
    private func videos(_ index: VideoIndex, _ disk: [String: (born: String, size: UInt64)]) -> [MadeVideo] {
        index.videos(home: "/Users/ana") { path in disk[path].map { .init(born: date($0.born), changed: date($0.born), size: $0.size) } }
    }
    private func index() -> VideoIndex {
        var index = VideoIndex()
        index.refresh(home: root, claude: claude)
        return index
    }

    @Test func aVideoAChatMadeIsThereWithItsChat() throws {
        try write([you("Make a launch video", "2026-12-01T10:00:00Z"),
                   runs("ffmpeg -i clips/scene-1.mp4 -y out/launch.mp4", "2026-12-01T10:05:00Z"),
                   says("Done. Your video is in `out/launch.mp4`.", "2026-12-01T10:06:00Z")], to: "claude/projects/-shop/s1.jsonl")
        let all = videos(index(), ["/Users/ana/shop/out/launch.mp4": ("2026-12-01T10:05:10Z", 900), "/Users/ana/shop/clips/scene-1.mp4": ("2026-12-01T10:04:00Z", 100)])
        #expect(all.map(\.name) == ["launch", "scene-1"])
        #expect(all.map(\.finished) == [true, false])
        #expect(all.allSatisfy { $0.session == "s1" && $0.ai == .claude && $0.folder == shop })
    }

    @Test func whatWasThereBeforeOrYouGaveItIsNotMade() throws {
        try write([you("Cut this: /Users/ana/Desktop/holiday.mov", "2026-12-01T10:00:00Z"),
                   says("I read /Users/ana/Desktop/holiday.mov and /Users/ana/shop/old.mp4.", "2026-12-01T10:06:00Z"),
                   you("And /Users/ana/Desktop/second.mov", "2026-12-01T10:10:00Z")], to: "claude/projects/-shop/s1.jsonl")
        #expect(videos(index(), ["/Users/ana/Desktop/holiday.mov": ("2026-11-20T10:00:00Z", 1), "/Users/ana/shop/old.mp4": ("2026-11-01T10:00:00Z", 2),
                                 // Recorded while the chat was open, then given to it.
                                 "/Users/ana/Desktop/second.mov": ("2026-12-01T10:08:00Z", 3)]).isEmpty)
    }

    @Test func theChatThatMadeItNotOneThatSpokeOfItLater() throws {
        try write([you("Go", "2026-12-01T10:00:00Z"), says("It's in /Users/ana/shop/a.mp4", "2026-12-01T10:06:00Z")], to: "claude/projects/-shop/maker.jsonl")
        try write([you("Post it", "2026-12-02T10:00:00Z"), says("I posted /Users/ana/shop/a.mp4", "2026-12-02T10:06:00Z")], to: "claude/projects/-shop/poster.jsonl")
        #expect(videos(index(), ["/Users/ana/shop/a.mp4": ("2026-12-01T10:05:00Z", 1)]).map(\.session) == ["maker"])
    }

    @Test func aCopyIsThereOnce() throws {
        try write([you("Go", "2026-12-01T10:00:00Z"), runs("cp render/a.mp4 site/a.mp4", "2026-12-01T10:05:00Z"),
                   says("See site/a.mp4", "2026-12-01T10:06:00Z")], to: "claude/projects/-shop/s1.jsonl")
        let all = videos(index(), ["/Users/ana/shop/render/a.mp4": ("2026-12-01T10:04:00Z", 7), "/Users/ana/shop/site/a.mp4": ("2026-12-01T10:05:00Z", 7)])
        // Named alike, both count as told; the first one made stands for them.
        #expect(all.count == 1 && all[0].finished)
    }

    @Test func aHelpersVideoIsItsChats() throws {
        try write([you("Go", "2026-12-01T10:00:00Z"), says("Here it is: Spring Sale.mp4", "2026-12-01T10:09:00Z")], to: "claude/projects/-shop/s1.jsonl")
        try write([runs("ffmpeg -i x -y '/Users/ana/shop/out/Spring Sale.mp4'", "2026-12-01T10:05:00Z")], to: "claude/projects/-shop/s1/subagents/agent-1.jsonl")
        let all = videos(index(), ["/Users/ana/shop/out/Spring Sale.mp4": ("2026-12-01T10:05:30Z", 1)])
        #expect(all.map(\.session) == ["s1"] && all.first?.finished == true)
    }

    @Test func chatGPTsToo() throws {
        func item(_ payload: [String: Any], _ time: String) -> String { line(["type": "response_item", "timestamp": time, "payload": payload]) }
        try write([line(["type": "session_meta", "timestamp": "2026-12-01T10:00:00Z", "payload": ["id": "g1", "cwd": shop, "timestamp": "2026-12-01T10:00:00Z", "source": "cli"]]),
                   item(["type": "function_call", "name": "shell", "arguments": #"{"cmd":"node render.js && ls clip.mp4","workdir":"/Users/ana/film"}"#], "2026-12-01T10:02:00Z"),
                   item(["type": "function_call_output", "output": "wrote part-2.mp4"], "2026-12-01T10:03:00Z"),
                   item(["type": "message", "role": "assistant", "content": [["type": "output_text", "text": "[Watch it](/Users/ana/film/clip.mp4)"]]], "2026-12-01T10:04:00Z")],
                  to: ".codex/sessions/2026/12/01/rollout-1.jsonl")
        let all = videos(index(), ["/Users/ana/film/clip.mp4": ("2026-12-01T10:02:30Z", 5), "/Users/ana/film/part-2.mp4": ("2026-12-01T10:02:20Z", 4)])
        #expect(all.map(\.name) == ["clip", "part-2"])
        #expect(all.allSatisfy { $0.ai == .openai && $0.session == "g1" })
    }

    @Test func onlyWhatWasAddedIsReadAgain() throws {
        try write([you("Go", "2026-12-01T10:00:00Z")], to: "claude/projects/-shop/s1.jsonl")
        var index = index()
        let again = index.refresh(home: root, claude: claude)
        #expect(!again)
        let file = root.appending(path: "claude/projects/-shop/s1.jsonl")
        let more = try FileHandle(forWritingTo: file)
        try more.seekToEnd(); try more.write(contentsOf: Data((says("It's /Users/ana/shop/a.mp4", "2026-12-01T10:06:00Z") + "\n").utf8)); try more.close()
        let grew = index.refresh(home: root, claude: claude)
        #expect(grew)
        let kept = try JSONDecoder().decode(VideoIndex.self, from: JSONEncoder().encode(index))
        #expect(videos(kept, ["/Users/ana/shop/a.mp4": ("2026-12-01T10:05:00Z", 1)]).count == 1)
        // Claude Code clears old chats: what they made stays.
        try FileManager.default.removeItem(at: file)
        index.refresh(home: root, claude: claude)
        #expect(videos(index, ["/Users/ana/shop/a.mp4": ("2026-12-01T10:05:00Z", 1)]).count == 1)
    }

    @Test(arguments: [
        ("see out/a.mp4.", ["out/a.mp4"]), ("`/a b/c d.MP4`", ["d.MP4", "/a b/c d.MP4"]), ("[x](/a/b%20c.mov)", ["/a/b%20c.mov", "/a/b c.mov"]),
        (#"ffmpeg My\ Film.webm"#, ["My Film.webm"]), ("https://shop.com/film.mp4", []), ("file:///Users/ana/my%20film.mp4", ["/Users/ana/my%20film.mp4", "/Users/ana/my film.mp4"]),
        ("a.mp4v and b.mp4.part and movie", []), ("at /x/y z.m4v", ["z.m4v", "/x/y z.m4v"]), ("--out=/x/film.mp4", ["/x/film.mp4"]),
    ] as [(String, [String])])
    func namesInAText(_ text: String, _ wanted: [String]) { #expect(VideoIndex.names(in: text).flatMap(\.candidates) == wanted) }

    @Test func pathsFromFolders() {
        #expect(VideoIndex.paths("../a/./b.mp4", from: ["/x/y", "/z"]) == ["/x/a/b.mp4", "/a/b.mp4"])
        #expect(VideoIndex.paths("/x/.mp4", from: []).isEmpty)
        #expect(VideoIndex.ranIn("cd /Users/ana/film && ls a.mp4") == "/Users/ana/film")
        #expect(VideoIndex.ranIn(#"cd "/Users/ana/my film"; x"#) == "/Users/ana/my film")
    }

    @Test func someFoldersAreLeftAlone() {
        func may(_ path: String, told: Bool = false, folder: String? = nil) -> Bool { VideoIndex.mayLook(path, home: "/Users/ana", folder: folder, told: told) }
        #expect(may("/Users/ana/shop/a.mp4") && !may("/tmp/a.mp4") && may("/tmp/a.mp4", told: true))
        #expect(!may("/Users/ana/Library/Containers/x/a.mp4", told: true) && !may("/Users/ana/shop/node_modules/x/a.mp4", told: true))
        #expect(!may("/Users/ana/shop/.cache/a.mp4") && !may("/Volumes/Disk/a.mp4", told: true) && may("/Volumes/Disk/a.mp4", folder: "/Volumes/Disk/shop"))
        #expect(VideoIndex.ends("Here: Spring Sale.mp4", with: "Sale.mp4") && !VideoIndex.ends("Here: Presale.mp4", with: "sale.mp4"))
    }
}
