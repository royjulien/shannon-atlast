import Foundation
import Testing
@testable import ShannonCore

struct NamedFileTests {
    private func chat(_ lines: [[String: Any]]) throws -> String {
        let file = FileManager.default.temporaryDirectory.appending(path: "named-\(UUID().uuidString).jsonl")
        try lines.map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined(separator: "\n").appending("\n").write(to: file, atomically: true, encoding: .utf8)
        return file.path
    }
    private func said(_ text: String, type: String = "assistant", side: Bool = false) -> [String: Any] {
        ["type": type, "isSidechain": side, "message": ["content": [["type": "text", "text": text]]]]
    }

    @Test(arguments: [
        ("/Users/ana/video/pinball.mp4", "Watch [it](/Users/ana/video/pinball.mp4)."),
        ("/Users/ana/video/pinball.mp4", "[it](file:///Users/ana/video/pinball.mp4)"),
        ("/Users/ana/My films/été 1.mp4", "[it](/Users/ana/My%20films/%C3%A9t%C3%A9%201.mp4), 100% done"),
        ("/Users/ana/My%20films/a b.mp4", "It's `/Users/ana/My films/a b.mp4`"),
        ("../launch/plan.pdf", "See ../launch/plan.pdf"),
        ("~/Desktop/notes.md", "**~/Desktop/notes.md**"),
    ])
    func whatTheAIToldYouOf(_ reference: String, _ text: String) throws {
        let path = try chat([said("Hello"), said(text)])
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(NamedFile.isNamed(reference, inChat: path))
    }

    @Test func notWhatOnlyAToolOrSomeoneElseNamed() throws {
        let file = "/Users/ana/keys.txt"
        let path = try chat([said(file, type: "user"), said(file, side: true), said("/Users/ana/keys.txt2 /old/Users/ana/keys.txt my-/Users/ana/keys.txt"),
                             ["type": "assistant", "message": ["content": [["type": "tool_use", "input": ["path": file]]]]]])
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(!NamedFile.isNamed(file, inChat: path))
        #expect(!NamedFile.isNamed("", inChat: path) && !NamedFile.isNamed("/", inChat: path) && !NamedFile.isNamed(file, inChat: "/nowhere"))
    }

    @Test func whatPlaysAsAVideo() {
        #expect(NamedFile.isVideo("/a/b.MP4") && NamedFile.isVideo("/a/b.mov") && !NamedFile.isVideo("/a/b.ts") && !NamedFile.isVideo("/a/mp4"))
    }
}
