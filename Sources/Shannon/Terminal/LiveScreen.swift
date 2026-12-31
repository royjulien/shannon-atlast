import SwiftTerm

extension Terminal {
    /// What the program sees and draws on: the last rows. `getLine` gives what the view is scrolled to, which is
    /// something older once you scroll up: read there, a question the AI asks isn't on its screen.
    func liveLines() -> [BufferLine?] {
        let top = liveTop
        return (0..<rows).map { getScrollInvariantLine(row: top + $0) }
    }

    /// The first of those rows, counted from the first line ever drawn. Only how many lines were let go is public,
    /// not how many there are: the last one is looked for.
    var liveTop: Int {
        let first = buffer.totalLinesTrimmed
        var there = rows - 1, gone = rows
        while getScrollInvariantLine(row: first + gone) != nil { there = gone; gone *= 2 }
        while gone - there > 1 {
            let middle = (there + gone) / 2
            if getScrollInvariantLine(row: first + middle) != nil { there = middle } else { gone = middle }
        }
        return first + there + 1 - rows
    }
}
