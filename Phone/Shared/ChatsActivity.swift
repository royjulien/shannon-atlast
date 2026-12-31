import ActivityKit
import AppIntents
import Foundation

/// What the Dynamic Island and the Lock Screen show while you're out of the app: how many chats need you or work, and
/// the question of the first one, with its answers.
struct ChatsActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// A profile's letter on its color.
        struct Badge: Codable, Hashable { var letter: String, color: UInt32 }
        /// `label` as the Mac knows it: it only takes that one. `short` is for the button.
        struct Answer: Codable, Hashable, Identifiable { var id: Int, label: String, short: String, isMain: Bool }
        struct Ask: Codable, Hashable {
            var chat: UUID, title: String, place: String
            var question: UUID?, words: String, code: String?
            /// Only with all of what you'd say yes to in sight.
            var answers: [Answer]
        }
        var needsYou = 0, working = 0
        /// The profiles of the chats that need you, when there are several.
        var badges: [Badge] = []
        /// Nothing of a chat when the app asks for Face ID.
        var ask: Ask?
    }
}

/// An answer, given from there. It's done by the app, which iOS wakes for it.
struct AnswerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Answer a chat"
    static let isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    /// Set by the app as it starts.
    @MainActor static var give: (_ chat: UUID, _ question: UUID, _ option: Int, _ label: String) async -> Void = { _, _, _, _ in }

    @Parameter(title: "Chat") var chat: String
    @Parameter(title: "Question") var question: String
    @Parameter(title: "Option") var option: Int
    @Parameter(title: "Answer") var label: String

    init() {}
    init(chat: UUID, question: UUID, _ answer: ChatsActivity.ContentState.Answer) {
        (self.chat, self.question, option, label) = (chat.uuidString, question.uuidString, answer.id, answer.label)
    }

    @MainActor func perform() async throws -> some IntentResult {
        if let chat = UUID(uuidString: chat), let question = UUID(uuidString: question) { await Self.give(chat, question, option, label) }
        return .result()
    }
}
