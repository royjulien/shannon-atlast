import CryptoKit
import Foundation
import Testing
@testable import ShannonCore

struct PastChatsTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "past-\(UUID().uuidString)")
    private var claude: URL { root.appending(path: ".claude/projects") }

    private func write(_ path: String, _ lines: [String], at time: TimeInterval) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: time)], ofItemAtPath: file.path)
    }

    private func codex(_ id: String, _ text: String, source: String = "\"cli\"") -> [String] {
        [#"{"timestamp":"2026-12-20T10:00:00.000Z","type":"session_meta","payload":{"id":"\#(id)","cwd":"/work/me","source":\#(source)}}"#,
         #"{"timestamp":"2026-12-20T10:00:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"\#(text)"}]}}"#,
         #"{"timestamp":"2026-12-20T10:00:01.000Z","type":"event_msg","payload":{"type":"user_message","message":"\#(text)"}}"#]
    }

    @Test func findsEachAIsChatsTheLastUsedFirst() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(".claude/projects/-work-shop/c1.jsonl", [
            #"{"type":"user","isMeta":true,"cwd":"/work/shop","entrypoint":"cli","message":{"content":"<local-command-caveat>"}}"#,
            #"{"type":"user","cwd":"/work/shop","entrypoint":"cli","message":{"content":"Put the sale on"}}"#,
        ], at: 100)
        try write(".claude/projects/-work-shop/c2.jsonl", [
            #"{"type":"user","cwd":"/work/shop","entrypoint":"cli","message":{"content":"hello"}}"#,
            #"{"type":"ai-title","aiTitle":"Winter prices"}"#, #"{"type":"custom-title","customTitle":"Prices"}"#,
        ], at: 400)
        try write(".codex/sessions/2026/12/20/rollout-2026-12-20T10-00-00-x1.jsonl", codex("x1", "Plan my week"), at: 300)
        try write(".codex/session_index.jsonl", [#"{"id":"x1","thread_name":"Old name"}"#, #"{"id":"x1","thread_name":"Echo"}"#], at: 1)
        try write(".grok/sessions/%2Fwork%2Fme/g1/updates.jsonl", [#"{"timestamp":"2026-12-20T10:00:00Z","update":{"sessionUpdate":"user_message_chunk","content":{"type":"text","text":"Any news?"}}}"#], at: 200)
        let print = SHA256.hash(data: Data("/work/shop".utf8)).map { String(format: "%02x", $0) }.joined()
        try write(".gemini/tmp/\(print)/chats/session-1.json", [#"{"sessionId":"m1","messages":[{"id":"1","type":"user","timestamp":"2026-12-20T10:00:00Z","content":"Name this shop"}]}"#], at: 50)

        var index = PastChatIndex()
        let found = index.refresh(home: root, claude: claude, folders: ["/work/shop"])
        #expect(found.map(\.id) == ["claude/c2", "openai/x1", "grok/g1", "claude/c1", "google/m1"])
        #expect(found.map(\.title) == ["Prices", "Echo", "Any news?", "Put the sale on", "Name this shop"])
        #expect(found.map(\.folder) == ["/work/shop", "/work/me", "/work/me", "/work/shop", "/work/shop"])
        #expect(index.refresh(home: root, claude: claude, folders: ["/work/shop"]) == found)
    }

    @Test func leavesOutHelpersAndEmptyOnes() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(".claude/projects/-w/p.jsonl", [#"{"type":"user","cwd":"/w","entrypoint":"sdk-cli","message":{"content":"sum this up"}}"#], at: 1)
        try write(".claude/projects/-w/n.jsonl", [#"{"type":"mode","mode":"normal"}"#], at: 1)
        try write(".claude/projects/-w/s/subagents/a.jsonl", [#"{"type":"user","cwd":"/w","message":{"content":"look"}}"#], at: 1)
        try write(".codex/sessions/2026/12/20/rollout-2026-12-20T10-00-00-h.jsonl", codex("h", "check", source: #"{"subagent":"review"}"#), at: 1)
        var index = PastChatIndex()
        #expect(index.refresh(home: root, claude: claude).isEmpty)
    }

    @Test func readsAChatAgainOnceItChanged() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = #"{"type":"user","cwd":"/w","entrypoint":"cli","message":{"content":"one"}}"#
        try write(".claude/projects/-w/a.jsonl", [first], at: 1)
        var index = PastChatIndex()
        #expect(index.refresh(home: root, claude: claude).first?.title == "one")
        try write(".claude/projects/-w/a.jsonl", [first, #"{"type":"ai-title","aiTitle":"Two"}"#], at: 2)
        #expect(index.refresh(home: root, claude: claude).first?.title == "Two")
    }

    @Test func opensEachWithItsOwnApp() {
        let chat = PastChat(ai: .openai, session: "x1", title: "Echo", folder: "/work/me", last: Date())
        #expect(chat.reference(launch: "/bin/codex -c 'a=b'").resumeCommand == "/bin/codex -c 'a=b' resume x1")
        #expect(PastChat(ai: .claude, session: "c1", title: "", folder: "/w", last: Date()).reference(launch: nil).resumeCommand == "claude --resume c1")
    }

    @Test func oneThatStoppedIsOfferedNotStarted() throws {
        var ref = AgentSessionRef(sessionID: "x", title: nil, arguments: ["claude"])
        #expect(TabRecovery.make(agent: ref, tmux: nil) { _ in false }?.isEnded == false)
        ref.ended = true
        let kept = try JSONDecoder().decode(AgentSessionRef.self, from: JSONEncoder().encode(ref))
        #expect(TabRecovery.make(agent: kept, tmux: nil) { _ in false }?.isEnded == true)
    }
}

struct KeptDraftsTests {
    @Test func whatWasDeletedComesBack() {
        var memory = DraftMemory()
        memory.wrote("A long thought about prices")
        memory.wrote("")
        #expect(memory.cleared == "A long thought about prices")
        // Typing again and deleting that little keeps the one worth keeping.
        memory.wrote("no"); memory.wrote("")
        #expect(memory.cleared == "A long thought about prices")
        memory.sent()
        #expect(memory.cleared == nil)
    }

    @Test func wordByWordIsTheWholeOfIt() {
        var memory = DraftMemory()
        for text in ["one two three four", "one two three", "one two", "one", ""] { memory.wrote(text) }
        #expect(memory.cleared == "one two three four")
    }

    @Test func aSentMessageIsntOffered() {
        var memory = DraftMemory()
        memory.wrote("A long thought about prices")
        memory.sent(); memory.wrote("")
        #expect(memory.cleared == nil)
    }

    @Test func closedChatsKeepTheirs() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "drafts-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        var store = DraftStore()
        func closed(_ text: String, session: String?) -> ClosedDraft {
            ClosedDraft(draft: KeptDraft(text: text), chat: "Echo", session: session.map { AgentSessionRef(sessionID: $0, title: nil, arguments: []) }, ai: .openai, folder: nil, project: nil)
        }
        store.keep(closed(" ", session: "a"))
        #expect(store.closed.isEmpty)
        store.keep(closed("first", session: "a")); store.keep(closed("other", session: nil)); store.keep(closed("second", session: "a"))
        store.chats[UUID()] = KeptDraft(text: "open", unsent: ["not taken"])
        try store.save(file)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        var read = DraftStore.load(file)
        #expect(read == store)
        #expect(read.chats.values.first?.words == "not taken\n\nopen")
        #expect(read.take(session: "a")?.text == "first\n\nsecond")
        #expect(read.closed.map(\.draft.text) == ["other"])
        for i in 0..<40 { read.keep(closed("\(i)", session: nil)) }
        #expect(read.closed.count == 30 && read.closed.first?.draft.text == "39")
    }
}
