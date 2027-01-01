import Foundation
import PhoneLink

/// A chat as the phone shows it: the same turns as Chat's, in the same order, with the steps folded.
public enum PhoneTalk {
    static let mostSteps = 60
    static let mostWords = 160

    /// - Parameters:
    ///   - working: the AI is at the last turn now.
    ///   - asks: it waits for your answer.
    public static func parts(_ rows: [QuietChat.Row], latest: Int?, working: Bool, asks: Bool) -> [Talk.Part] {
        rows.flatMap { row in
            let current = row.isCurrent(latest)
            return parts(row, live: working && current, asks: asks && current, isLast: row.id == rows.last?.id)
        }
    }

    private static func parts(_ row: QuietChat.Row, live: Bool, asks: Bool, isLast: Bool) -> [Talk.Part] {
        let turn = row.turn
        var parts: [Talk.Part] = []
        func add(_ name: String, _ kind: Talk.Kind) { parts.append(Talk.Part(id: "\(turn.id)-\(name)", kind)) }

        switch turn.kind {
        case .prompt(let text): add("you", yours((turn.sender?.name.map { $0 + ": " } ?? "") + text, pictures: max(turn.images, turn.imagePaths.count), at: turn.startedAt))
        case .notice: if !row.news.isEmpty { add("news", .news(QuietChat.oneLine(row.news), isTrouble: row.news.contains(where: QuietChat.isTrouble))) }
        case .compacted: if !turn.byItself { add("summed", .summedUp) }
        }

        let hasSteps = turn.work.contains { switch $0 { case .tool, .text: true; default: false } }
        let first = live || asks
        func work() { if hasSteps, !(isLast && turn.nothingDoneYet) { add("work", .work(turn.workSummary, steps: turn.work.suffix(mostSteps).compactMap(step))) } }
        if first { work() }
        let files = changed(turn.steps)
        if !files.isEmpty { add("files", .files(files)) }
        for asked in turn.asked {
            for (i, text) in asked.text.enumerated() { add("asked-\(asked.id)-\(i)", said(text)) }
            if !asked.answers.isEmpty { add("answered-\(asked.id)", .asked(asked.answers.map { .init(question: $0.question, answer: $0.answer) })) }
        }
        for (i, message) in turn.messagesWithImages.enumerated() { add("then-\(i)", yours(message.text, pictures: message.images.count, at: nil)) }
        if asks { for (i, text) in turn.saidLast.enumerated() { add("before-\(i)", said(text)) } }
        for (i, text) in turn.answer.enumerated() { add("said-\(i)", said(text)) }
        for (i, note) in turn.notes.enumerated() { add("note-\(i)", .note(note.text, isError: note.isError)) }
        if !first { work() }
        if !live, let cut = turn.cutShort { add("cut", .end(cut == .refused ? "You said no." : "You stopped it here.")) }
        if !live, let took = turn.duration { add("took", .end("Took " + StepWords.time(took))) }
        return parts
    }

    private static func said(_ text: String) -> Talk.Kind {
        var commands: [Talk.Command] = []
        for case .code(let language, let code) in MarkdownBlock.parse(text) {
            guard let command = ShellCommand.runnable(language: language, code: code), !commands.contains(where: { $0.code == code }) else { continue }
            commands.append(.init(code: code, command: command, asks: ShellCommand.expectsYou(code)))
        }
        return .said(text, commands: commands)
    }

    private static func step(_ step: Conversation.Step) -> Talk.Step? {
        switch step {
        case .text(let text): return .init(short(text))
        case .notice(let text): return .init(short(text))
        case .message, .note: return nil // shown on their own
        case .tool(let call): return .init(short(call.happened ? StepWords.did(call) : StepWords.doing(call)), failed: call.isError && !call.refused)
        }
    }

    private static func changed(_ steps: some Sequence<Conversation.Step>) -> [Talk.Changed] {
        var order: [String] = [], files: [String: Talk.Changed] = [:]
        for case .tool(let call) in steps where ToolKind(call.name) == .edit && call.added + call.removed > 0 && call.happened {
            let path = call.path ?? call.summary
            if files[path] == nil { order.append(path); files[path] = .init(name: (path as NSString).lastPathComponent, added: 0, removed: 0) }
            files[path]?.added += call.added
            files[path]?.removed += call.removed
        }
        return order.compactMap { files[$0] }
    }

    /// Without "[Image #1]": the phone says how many there are.
    /// Your message; a command's result, which Shannon wrote for you, in a line. Files go by their names: their folders
    /// are the Mac's. Photos from the phone are photos.
    private static func yours(_ text: String, pictures: Int, at: Date?) -> Talk.Kind {
        if let report = RunReport(text) {
            let command = "“" + short(report.command) + "” "
            return switch report.outcome {
            case .worked: .news(command + "worked", isTrouble: false)
            case .failed: .news(command + "failed", isTrouble: true)
            case .stillRunning: .news(command + "still runs", isTrouble: false)
            case .stopped: .news(command + "stopped before it finished", isTrouble: true)
            }
        }
        let text = plain(text), title = "Attached files:\n"
        guard let start = text.range(of: title, options: .backwards), start.lowerBound == text.startIndex || text[..<start.lowerBound].hasSuffix("\n\n") else { return .you(text, pictures: pictures, at: at) }
        let paths = text[start.upperBound...].components(separatedBy: "\n")
        guard paths.allSatisfy({ $0.hasPrefix("- /") }) else { return .you(text, pictures: pictures, at: at) }
        let others = paths.filter { !$0.contains("/" + photosFolder + "/") }.map { "- " + ($0 as NSString).lastPathComponent }
        let words = text[..<start.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return .you(([words] + (others.isEmpty ? [] : [title + others.joined(separator: "\n")])).filter { !$0.isEmpty }.joined(separator: "\n\n"), pictures: pictures + paths.count - others.count, at: at)
    }

    /// Where photos from the phone are kept.
    public static let photosFolder = "From iPhone"

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"\[Image #\d+\]\s?"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func short(_ text: String) -> String {
        let one = text.replacingOccurrences(of: "\n", with: " ")
        return one.count > mostWords ? one.prefix(mostWords - 1).trimmingCharacters(in: .whitespaces) + "…" : one
    }

    /// The end of it that fits: a page has to be small enough to send every few seconds.
    public static func fitting(_ parts: [Talk.Part], most: Int = 600_000) -> (parts: [Talk.Part], cut: Bool) {
        var left = most, start = parts.count
        while start > 0 {
            left -= size(parts[start - 1])
            // The last one goes whatever its size.
            if left < 0, start < parts.count { break }
            start -= 1
        }
        return (Array(parts[start...]), start > 0)
    }

    private static func size(_ part: Talk.Part) -> Int {
        switch part.kind {
        case .you(let text, _, _), .note(let text, _), .news(let text, _), .end(let text): text.utf8.count + 80
        case .said(let text, let commands): text.utf8.count + commands.reduce(80) { $0 + $1.code.utf8.count * 2 }
        case .work(let words, let steps): words.utf8.count + steps.reduce(80) { $0 + $1.words.utf8.count + 30 }
        case .asked(let all): all.reduce(80) { $0 + $1.question.utf8.count + $1.answer.utf8.count }
        case .files(let files): files.reduce(80) { $0 + $1.name.utf8.count + 40 }
        case .summedUp: 80
        }
    }
}
