import Testing
@testable import ShannonCore

struct DialogOptionTests {
    @Test func questionOptionsAndTheirDescriptions() {
        let rows = [
            "  Ask · Color",
            "",
            "  Which color do you prefer?",
            "    1. Red",
            "       The color red",
            "  ❯ 2. Green",
            "       The color green",
            "    3. Type something else",
            "",
            "  enter to select · esc to cancel",
        ]
        let parsed = DialogOption.parse(rows)
        #expect(parsed.map { $0?.number } == [nil, nil, nil, 1, 1, 2, 2, 3, nil, nil])
        #expect(parsed[5]?.selected == true)
        #expect(parsed[3]?.label == "Red")
        #expect(parsed[3]?.submits == true)
        #expect(parsed[7]?.submits == false)
    }

    @Test func permissionPrompt() {
        let rows = [
            " Do you want to proceed?",
            " ❯ 1. Yes",
            "   2. Yes, and don't ask again for git commands in /repo",
            "   3. No, and tell Claude what to do differently (esc)",
        ]
        #expect(DialogOption.parse(rows).map { $0?.number } == [nil, 1, 2, 3])
    }

    @Test func numberedTextAboveTheBoxIsNotAnOption() {
        let rows = [
            "⏺ Two steps:",
            "  1. Build",
            "  2. Test",
            "",
            " Continue?",
            "   ❯ 1. Yes",
            "     2. No",
        ]
        #expect(DialogOption.parse(rows).map { $0?.number } == [nil, nil, nil, nil, nil, 1, 2])
    }

    @Test func aPlansOwnStepsAreNotOptions() {
        let rows = ["   1. Move the photos", "   2. Test", "", " Would you like to proceed?", "", "   1. Yes, and auto-accept edits", " ❯ 2. Yes, and manually approve edits", "   3. No, keep planning"]
        #expect(DialogOption.parse(rows).map { $0?.number } == [nil, nil, nil, nil, nil, 1, 2, 3])
        #expect(ClaudeAsk(rows: rows)?.title == "Would you like to proceed?")
    }

    @Test func nothingSelectedNothingToClick() {
        #expect(DialogOption.parse(["  1. Build", "  2. Test"]).allSatisfy { $0 == nil })
    }
}
