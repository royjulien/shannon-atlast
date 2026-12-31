import Foundation
import Testing
@testable import ShannonCore

/// The files ChatGPT and Grok change are in Chat like Claude's: only Claude's and Gemini's were.
@Suite struct AIEditsTests {
    private func calls(_ mirror: inout AIMirror, _ lines: [String]) -> [Conversation.ToolCall] {
        for line in lines { all += mirror.lines(from: line) }
        var c = Conversation()
        all.forEach { c.ingest(line: $0) }
        return c.turns.flatMap(\.steps).compactMap { if case .tool(let call) = $0, call.name == "Edit" { call } else { nil } }
    }
    private var all: [String] { get { box.lines } nonmutating set { box.lines = newValue } }
    private final class Box: @unchecked Sendable { var lines: [String] = [] }
    private let box = Box()

    private func line(_ type: String, _ payload: [String: Any]) -> String {
        AIMirror.json(["timestamp": "2026-12-31T10:00:01.000Z", "type": type, "payload": payload])
    }
    private var start: [String] {
        [line("session_meta", ["id": "s", "cwd": "/shop"]), line("event_msg", ["type": "task_started", "turn_id": "t"]),
         line("event_msg", ["type": "item_completed", "item": ["type": "UserMessage", "client_id": "u", "content": [["type": "text", "text": "Fix the lamp"]]]])]
    }
    private func changed(_ changes: [String: [String: Any]], id: String = "exec-1", status: String = "completed") -> String {
        line("event_msg", ["type": "item_completed", "item": ["type": "FileChange", "id": id, "status": status, "changes": changes]])
    }

    @Test func whatCodexSaysItChanged() {
        var mirror = AIMirror(ai: .openai)
        let found = calls(&mirror, start + [
            line("response_item", ["type": "custom_tool_call", "name": "exec", "call_id": "c1", "input": "await go()"]),
            changed(["/shop/lamp.js": ["type": "update", "unified_diff": "@@ -3,3 +3,4 @@ function click()\n a\n-on\n+off\n+-- on\n b\n", "move_path": NSNull()],
                     "/shop/new.js": ["type": "add", "content": "one\ntwo\n"], "/shop/old.js": ["type": "delete", "content": "gone"]]),
            line("response_item", ["type": "custom_tool_call_output", "call_id": "c1", "output": "ok"]),
        ])
        #expect(found.map(\.path) == ["/shop/lamp.js", "/shop/new.js", "/shop/old.js"])
        #expect(found.map(\.added) == [2, 2, 0] && found.map(\.removed) == [1, 0, 1])
        #expect(found[0].diff.map(\.text) == ["a", "on", "off", "-- on", "b"] && found[0].diff.map(\.number) == [3, 4, 4, 5, 6])
        #expect(found.allSatisfy { $0.result != nil && !$0.isError })
    }

    /// Read off the script before it's made, for when it asks you; then it's the same edit, with its lines numbered.
    @Test func whatItWantsToChange() {
        let patch = "*** Begin Patch\n*** Update File: lamp.js\n@@\n-on\n+`off`\n*** End Patch"
        let quoted = "\"" + patch.replacingOccurrences(of: "\n", with: "\\n") + "\""
        let single = "'" + quoted.dropFirst().dropLast().replacingOccurrences(of: "\\\"", with: "\"") + "'"
        for script in ["text(await tools.apply_patch(\(quoted)))", "text(await tools.apply_patch(\(single)))",
                       "text(await tools.apply_patch(`\(patch.replacingOccurrences(of: "`", with: "\\`"))`))"] {
            box.lines = []
            var mirror = AIMirror(ai: .openai)
            var found = calls(&mirror, start + [line("response_item", ["type": "custom_tool_call", "name": "exec", "call_id": "c1", "input": script])])
            #expect(found.count == 1 && found.first?.path == "/shop/lamp.js" && found.first?.result == nil, "\(script)")
            #expect(found.first?.diff.map(\.text) == ["on", "`off`"] && found.first?.diff.allSatisfy { $0.number == nil } == true)
            found = calls(&mirror, [changed(["/shop/lamp.js": ["type": "update", "unified_diff": "@@ -9 +9 @@\n-on\n+`off`\n"]]),
                                    line("response_item", ["type": "custom_tool_call_output", "call_id": "c1", "output": "ok"])])
            #expect(found.count == 1 && found.first?.isError == false && found.first?.diff.map(\.number) == [9, 9])
        }
    }

    @Test func oneItDidntMake() {
        let script = "tools.apply_patch(String.raw`*** Begin Patch\n*** Add File: a.js\n+1\n*** End Patch`)"
        let call = line("response_item", ["type": "custom_tool_call", "name": "exec", "call_id": "c1", "input": script])
        var mirror = AIMirror(ai: .openai)
        #expect(calls(&mirror, start + [call, line("response_item", ["type": "custom_tool_call_output", "call_id": "c1", "output": "Script failed"])]).map(\.isError) == [true])
        box.lines = []
        mirror = AIMirror(ai: .openai)
        #expect(calls(&mirror, start + [call, changed(["/shop/a.js": ["type": "add", "content": "1\n"]], status: "declined")]).map(\.isError) == [true])
        // Put together as it runs: nothing to say before.
        box.lines = []
        mirror = AIMirror(ai: .openai)
        #expect(calls(&mirror, start + [line("response_item", ["type": "custom_tool_call", "name": "exec", "call_id": "c1", "input": "p(`*** Begin Patch\n*** Add File: ${n}\n+1\n*** End Patch`)"])]).isEmpty)
    }

    /// Older versions call it by itself, for several files at once.
    @Test func aPatchByItself() {
        let patch = "*** Begin Patch\n*** Update File: a.js\n*** Move to: b.js\n@@ x\n same\n-1\n+2\n@@\n-3\n*** Delete File: c.js\n*** End Patch"
        var mirror = AIMirror(ai: .openai)
        let found = calls(&mirror, start + [line("response_item", ["type": "custom_tool_call", "name": "apply_patch", "call_id": "c1", "input": patch]),
                                            line("response_item", ["type": "custom_tool_call_output", "call_id": "c1", "output": "Success"])])
        #expect(found.map(\.path) == ["/shop/b.js", "/shop/c.js"] && found.map(\.added) == [1, 0] && found.map(\.removed) == [2, 0])
        #expect(found.allSatisfy { !$0.isError && $0.result == "Success" })
    }

    @Test func groksEdits() {
        func update(_ fields: [String: Any]) -> String { AIMirror.json(["params": ["update": fields]]) }
        let old = (1...9).map(String.init).joined(separator: "\n"), new = old.replacingOccurrences(of: "5", with: "five\nand more")
        var mirror = AIMirror(ai: .grok)
        let found = calls(&mirror, [
            update(["sessionUpdate": "user_message_chunk", "content": ["type": "text", "text": "hi"]]),
            update(["sessionUpdate": "tool_call", "toolCallId": "t", "kind": "edit", "title": "Edit a.js", "rawInput": ["path": "/shop/a.js"]]),
            update(["sessionUpdate": "tool_call_update", "toolCallId": "t", "status": "completed", "content": [["type": "diff", "path": "/shop/a.js", "oldText": old, "newText": new]]]),
        ])
        #expect(found.count == 1 && found.first?.added == 2 && found.first?.removed == 1)
        #expect(found.first?.diff.map(\.number) == [2, 3, 4, 5, 5, 6, 7, 8, 9])
    }
}
