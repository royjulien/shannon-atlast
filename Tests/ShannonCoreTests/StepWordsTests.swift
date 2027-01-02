import Testing
@testable import ShannonCore

struct StepWordsTests {
    private func call(_ name: String, _ summary: String, about: String? = nil, path: String? = nil) -> Conversation.ToolCall {
        var call = Conversation.ToolCall(id: summary, name: name, summary: summary)
        call.about = about
        call.path = path
        return call
    }

    @Test func aCommandIsSaidByWhatItsFor() {
        #expect(StepWords.doing(call("Bash", "npm test")) == "Running the tests")
        #expect(StepWords.did(call("Bash", "cd shop && pnpm run test -- cart")) == "Ran the tests")
        #expect(StepWords.doing(call("Bash", "node make.js", about: "Build and run the app")) == "Building and running the app")
        #expect(StepWords.did(call("Bash", "node make.js", about: "Build and run the app.")) == "Built and ran the app")
        #expect(StepWords.did(call("Bash", "node x.js", about: "Copy the photos")) == "Copied the photos")
        #expect(StepWords.did(call("Bash", "git push -u origin main")) == "Sent the changes to GitHub")
        #expect(StepWords.doing(call("Bash", "ls -la src")) == "Looking through the files")
        // Nothing it knows: no made-up words.
        #expect(StepWords.doing(call("Bash", "./x", about: "Flurble the widget")) == "Running a command")
    }

    @Test func filesAreSaidByTheirName() {
        #expect(StepWords.did(call("Edit", "src/cart/total.ts", path: "/repo/src/cart/total.ts")) == "Changed total.ts")
        #expect(StepWords.doing(call("Read", "/repo/a b.txt")) == "Reading a b.txt")
        #expect(StepWords.did(call("Write", "codes.ts")) == "Wrote codes.ts")
    }

    @Test func otherToolsHaveNoCodeNames() {
        #expect(StepWords.doing(call("mcp__atlast__tab_open", "")) == "Opening a page")
        #expect(StepWords.did(call("mcp__claude_ai_Google_Drive__read_file", "")) == "Used Google Drive")
        #expect(StepWords.did(call("SomethingNew", "x")) == "Did one more step")
        #expect(StepWords.doing(call("WebFetch", "https://www.example.com/a")) == "Reading example.com")
    }

    @Test func everyVerbTurnsBothWays() {
        for (verb, doing, done) in [("run", "running", "ran"), ("stop", "stopping", "stopped"), ("make", "making", "made"), ("copy", "copying", "copied"),
                                    ("play", "playing", "played"), ("write", "writing", "wrote"), ("Check", "checking", "checked"), ("see", "seeing", "saw")] {
            #expect(StepWords.turned(verb: verb, done: false) == doing)
            #expect(StepWords.turned(verb: verb, done: true) == done)
        }
        #expect(StepWords.turned(verb: "purple", done: true) == nil)
    }

    @Test func timeInWords() {
        #expect(StepWords.time(50.4) == "50 s" && StepWords.time(125) == "2 min" && StepWords.time(3900) == "1 h 5 min" && StepWords.time(7200) == "2 h")
        #expect(StepWords.clock(3) == "0:03" && StepWords.clock(250) == "4:10" && StepWords.clock(3730) == "1:02:10")
    }

    private func turn(_ steps: [Conversation.Step]) -> Conversation.Turn {
        var turn = Conversation.Turn(id: 1, kind: .prompt("go"))
        turn.steps = steps
        return turn
    }

    @Test func aTurnCutShort() {
        var refused = call("Bash", "rm x")
        refused.isError = true
        refused.result = "The user doesn't want to proceed with this tool use."
        #expect(turn([.tool(refused), .notice(Conversation.stopped)]).cutShort == .refused)
        #expect(turn([.tool(call("Bash", "ls")), .notice(Conversation.stopped)]).cutShort == .stopped)
        #expect(turn([.text("Done.")]).cutShort == nil)
    }

    @Test func onlySaysWhatWasDone() {
        func ended(_ name: String, _ summary: String, _ result: String, error: Bool = false) -> Conversation.ToolCall {
            var call = call(name, summary)
            call.result = result
            call.isError = error
            return call
        }
        let edit = ended("Edit", "a.ts", "ok"), waiting = call("Bash", "rm -rf build", about: "Remove the build")
        let refused = ended("Bash", "rm x", "The user doesn't want to proceed with this tool use.", error: true)
        #expect(refused.refused && !refused.happened && !waiting.happened && edit.happened)
        // What waits for a yes hasn't been done, and what you said no to never was.
        #expect(turn([.tool(edit), .tool(waiting), .text("x")]).workSummary == "Changed 1 file")
        #expect(turn([.tool(edit), .tool(refused), .text("x")]).workSummary == "Changed 1 file")
        #expect(turn([.tool(waiting), .text("x")]).workSummary == "1 step, not done yet")
        #expect(turn([.tool(refused), .text("x")]).workSummary == "1 step, not done")
        // A command that failed ran, and nothing says it did what it's for. Tests that fail did run.
        #expect(turn([.tool(ended("Bash", "git push", "no", error: true)), .text("x")]).workSummary == "Ran 1 command")
        #expect(turn([.tool(ended("Bash", "npm test", "1 failed", error: true)), .text("x")]).workSummary == "Ran the tests")
        #expect(turn([.tool(ended("Edit", "b.ts", "not found", error: true)), .text("x")]).workSummary == "1 step, not done")
        // A chat that just began, waiting for a yes: nothing to sum up yet.
        #expect(turn([.tool(waiting)]).nothingDoneYet && !turn([.tool(edit), .tool(waiting)]).nothingDoneYet && !turn([.text("Done.")]).nothingDoneYet)
    }

    @Test func whatItSaidBeforeAsking() {
        var done = call("Bash", "npm test")
        done.result = "ok"
        let push = call("Bash", "git push"), other = call("Bash", "npm publish"), ask = call("AskUserQuestion", "")
        #expect(turn([.text("Let me look."), .tool(done), .text("It’s ready."), .tool(push)]).saidLast == ["It’s ready."])
        #expect(turn([.text("Both now."), .tool(push), .tool(other)]).saidLast == ["Both now."])
        #expect(turn([.text("Let me look."), .tool(done), .tool(push)]).saidLast == [], "said about something else")
        #expect(turn([.text("Which?"), .tool(ask)]).saidLast == [] && turn([.text("Done.")]).saidLast == [])
    }

    @Test func whatItDoesNow() {
        var done = call("Bash", "ls")
        done.result = "a"
        #expect(turn([.tool(done), .tool(call("Edit", "a.ts"))]).doingNow == "Changing a.ts")
        #expect(turn([.tool(done)]).doingNow == nil)
        #expect(turn([.tool(call("Bash", "npm test")), .text("Hm")]).doingNow == nil)
    }
}
