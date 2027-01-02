import Foundation
import Testing
@testable import ShannonCore

@Suite struct KeptNotesTests {
    private static func at(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + s) }
    private static func note(_ text: String, _ s: Double) -> String { AIMirror(ai: .openai).notice(.init(text, isError: true), at: at(s)) }
    private static func line(_ text: String, _ s: Double) -> String {
        AIMirror.json(["type": "user", "timestamp": AIMirror.iso(at(s)), "message": ["role": "user", "content": text]])
    }

    /// The chat is read anew from a file that never had them: each goes back where it was.
    @Test func goBackWhereTheyWere() {
        let limit = Self.note("You've hit your usage limit", 15), late = Self.note("ChatGPT couldn’t update", 90)
        var notes = KeptNotes([late, limit].joined(separator: "\n") + "\n")
        let first = [Self.line("one", 0), Self.line("two", 10)], next = [Self.line("three", 20), Self.line("four", 30)]
        #expect(notes.placed(among: first) == first)
        #expect(notes.placed(among: next) == [limit] + next)
        #expect(!notes.isEmpty)
        #expect(notes.rest() == [late] && notes.isEmpty && notes.rest().isEmpty)
        #expect(notes.placed(among: first) == first)
    }

    @Test func noneAndBrokenOnes() {
        var none = KeptNotes()
        #expect(none.isEmpty && none.placed(among: ["x"]) == ["x"])
        // Cut off mid-write.
        #expect(KeptNotes("{\"type\":\"system\",\"subt\n\n").isEmpty)
        // A line without a time keeps its place.
        let note = Self.note("n", 5), later = Self.line("later", 9)
        var notes = KeptNotes(note)
        #expect(notes.placed(among: ["no time", later]) == ["no time", note, later])
    }
}
