import SwiftUI

/// Which AI is at work in a tab, by the name people know it by. Its mark is Shannon's to draw (`AtlastHost.onMark`).
public struct WebAI: Hashable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }

    /// The one behind a connection, from what its program calls itself ("claude-code", "codex-mcp-client").
    init?(client: String) {
        let said = client.lowercased()
        let known = [("claude", "claude", "Claude"), ("codex", "openai", "ChatGPT"), ("openai", "openai", "ChatGPT"), ("chatgpt", "openai", "ChatGPT"),
                     ("grok", "grok", "Grok"), ("gemini", "google", "Gemini")]
        guard let match = known.first(where: { said.contains($0.0) }) else { return nil }
        self.init(id: match.1, name: match.2)
    }
}

extension Session {
    /// The AI on the other end: as its program says, else the one its chat runs. Nil: another program.
    var ai: WebAI? { WebAI(client: client) ?? chat?.ai }
    var who: String { ai?.name ?? "AI" }
}

@MainActor extension [Session] {
    /// "Claude has", "ChatGPT and Claude have".
    var has: String { let names = Set(map { $0.who }).sorted(); return names.formatted() + (names.count == 1 ? " has" : " have") }
}

/// What a chat does with its tabs, as the circle, around the mark of the AI in it: with several at work, whose tabs
/// these are.
struct AIRing: View {
    let session: Session

    var body: some View {
        if let ai = session.ai, let mark = AppState.shared.markOfAI?(ai.id, 11) {
            VoiceRing(mode: session.ring, hollow: true).frame(width: 26, height: 26).background { mark }.help(ai.name)
        } else {
            VoiceRing(mode: session.ring).frame(width: 14, height: 14)
        }
    }
}

/// Its mark alone, beside words about it.
struct AIMarkView: View {
    let ai: WebAI?
    let size: CGFloat
    var body: some View { if let ai, let mark = AppState.shared.markOfAI?(ai.id, size) { mark } }
}
