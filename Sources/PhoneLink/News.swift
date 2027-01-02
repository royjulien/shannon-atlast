import Foundation

/// What a chat has to say while you're away, sealed as everything else is: iCloud's own notification only says that
/// there's something, and the iPhone puts these words in it.
public struct News: Codable, Equatable, Sendable {
    public var chat: UUID, title: String
    /// "Work, Shop": its profile when there are several, and its project.
    public var place: String
    public var isDone: Bool
    /// What it asks, when the phone can answer it.
    public var question: Talk.Question?
    /// What it asks when the phone can't, or what it answered.
    public var words: String?
    public init(chat: UUID, title: String, place: String, isDone: Bool, question: Talk.Question? = nil, words: String? = nil) {
        self.chat = chat; self.title = title; self.place = place; self.isDone = isDone; self.question = question; self.words = words
    }

    /// Under its title.
    public var body: String {
        guard question != nil else { return words ?? (isDone ? "It’s done." : "It needs you.") }
        return asked.shortened(to: Self.most)
    }
    private static let most = 400
    private var asked: String { question.map { [$0.title, $0.code, $0.more].compactMap { $0 }.joined(separator: "\n") } ?? "" }

    /// The answers there's room for under a notification: none when it doesn't show all of what you'd say yes to.
    public static let mostAnswers = 4
    public var answers: [Talk.Option] { question.map { $0.onMac || $0.options.count > Self.mostAnswers || asked.count > Self.most ? [] : $0.options } ?? [] }

    /// The Dynamic Island has less room: three side by side, under two short lines.
    public var smallAnswers: [Talk.Option] {
        guard let question, question.more == nil, answers.count <= 3, question.title.count <= 80, (question.code ?? "").count <= 80, question.code?.contains(where: \.isNewline) != true,
              question.options.allSatisfy({ $0.short.count <= 24 && ($0.detail == nil || $0.detail == $0.label) }) else { return [] }
        return answers
    }

    public init(_ isDone: Bool, _ chat: ChatList.Chat, in list: ChatList) {
        let profile = list.profiles.count > 1 ? list.profiles.first { $0.id == chat.profile }?.name : nil
        let place = [profile, list.projects.first { $0.id == chat.project }?.name].compactMap { $0 }.joined(separator: ", ")
        self.init(chat: chat.id, title: chat.title, place: place, isDone: isDone, question: isDone ? nil : chat.question, words: isDone ? chat.said : chat.asks)
    }
}

public extension String {
    /// Its first words, up to so many letters, never half a word.
    func shortened(to most: Int) -> String {
        guard count > most else { return self }
        let start = prefix(most - 1)
        let end = start.lastIndex(where: \.isWhitespace).flatMap { distance(from: startIndex, to: $0) > most / 2 ? $0 : nil } ?? start.endIndex
        return self[..<end].trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

public extension Talk.Option {
    var isNo: Bool { label == "No" || ["No,", "Don’t", "Don't"].contains { label.hasPrefix($0) } }

    /// What a small button says: without the terminal's key, and a long no is just that.
    var short: String {
        let words = label.hasSuffix("(esc)") ? String(label.dropLast(5)).trimmingCharacters(in: .whitespaces) : label
        return isNo && words.count > 20 ? "No" : words
    }
}
