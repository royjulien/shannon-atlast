import Testing
@testable import ShannonCore

struct AIPermissionsTests {
    @Test func claudeModeIsReadUnderItsMessageBox() {
        let box = ["  Some answer mentioning plan mode on purpose", "────────────", "❯ ", "────────────"]
        #expect(AIProvider.claude.permissionOnScreen(box + ["  ? for shortcuts"]) == "default")
        #expect(AIProvider.claude.permissionOnScreen(box + ["  ⏵⏵ accept edits on (shift+tab to cycle)"]) == "acceptEdits")
        #expect(AIProvider.claude.permissionOnScreen(box + ["  ⏸ plan mode on (shift+tab to cycle)"]) == "plan")
        #expect(AIProvider.claude.permissionOnScreen(box + ["  ⏵⏵ bypass permissions on (shift+tab to cycle)"]) == "bypassPermissions")
        #expect(AIProvider.claude.permissionOnScreen(["Do you want to proceed?", "❯ 1. Yes"]) == nil)
    }

    @Test func geminiModeIsReadOffItsFooter() {
        #expect(AIProvider.google.permissionOnScreen(["> ", "shift+tab to accept edits"]) == "default")
        #expect(AIProvider.google.permissionOnScreen(["> ", "auto-accept edits shift+tab to plan"]) == "autoEdit")
        #expect(AIProvider.google.permissionOnScreen(["> ", "plan shift+tab to manual"]) == "plan")
        #expect(AIProvider.google.permissionOnScreen(["> ", "YOLO ctrl+y"]) == "yolo")
        #expect(AIProvider.google.permissionKey(from: "default", to: "yolo") == "\u{19}")
        #expect(AIProvider.google.permissionKey(from: "default", to: "plan") == "\u{1b}[Z")
    }

    @Test func codexAndGrokTakeCommands() {
        #expect(AIProvider.openai.permissionCommand("auto-review", from: "ask") == "/permissions :workspace --approval-policy=on-request --reviewer=auto_review")
        #expect(AIProvider.grok.permissionCommand("ask", from: "auto-review") == "/auto-review")
        #expect(AIProvider.grok.permissionCommand("ask", from: "always-approve") == "/always-approve off")
        #expect(AIProvider.codexPermission(profile: ":workspace", reviewer: "auto_review") == "auto-review")
        #expect(AIProvider.codexPermission(profile: ":danger-full-access", reviewer: "user") == "full-access")
        var mirror = AIMirror(ai: .openai)
        let out = mirror.lines(from: #"{"timestamp":"2026-12-19T10:01:00.000Z","type":"event_msg","payload":{"type":"thread_settings_applied","thread_settings":{"model":"gpt-y","active_permission_profile":{"id":":read-only"},"approvals_reviewer":"user"}}}"#)
        #expect(mirror.permission == "read-only" && out.count == 1 && out[0].contains(#""permissionMode":"read-only""#))
        var conversation = Conversation()
        out.forEach { conversation.ingest(line: $0) }
        #expect(conversation.permissionMode == "read-only")
    }
}
