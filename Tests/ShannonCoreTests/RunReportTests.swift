import Foundation
import Testing
@testable import ShannonCore

struct RunReportTests {
    @Test func readsAWorkedRunWithItsOutputAndLog() throws {
        let text = """
        I ran this in a terminal and it worked (exit code 0, 3 s):

        ```
        cd /tmp && ls
        ```

        Its output:

        ```
        a
        b
        c
        d
        ```

        Full log: /tmp/run.log
        """
        let r = try #require(RunReport(text))
        #expect(r.outcome == .worked)
        #expect(r.headline == "I ran this in a terminal and it worked (exit code 0, 3 s)")
        #expect(r.command == "cd /tmp && ls")
        #expect(r.outputLabel == "Its output:")
        #expect(r.output == ["a", "b", "c", "d"])
        #expect(r.notes == ["Full log: /tmp/run.log"])
    }

    @Test func readsAFailedRunThatPrintedNothing() throws {
        let text = """
        I ran this in a terminal and it failed (exit code 2, 1 s):

        ```
        make
        ```

        It printed nothing.

        Please fix it and give me the corrected command to run.
        """
        let r = try #require(RunReport(text))
        #expect(r.outcome == .failed)
        #expect(r.output.isEmpty)
        #expect(r.outputLabel == nil)
        #expect(r.notes == ["Please fix it and give me the corrected command to run."])
    }

    @Test func leavesOtherMessagesAlone() {
        #expect(RunReport("fix the build please") == nil)
        #expect(RunReport("I ran this in a terminal and it worked") == nil)
    }
}
