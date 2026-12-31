import Foundation

/// Gemini CLI asking how to sign in, or saying that it didn't work. Google stopped taking personal accounts there in
/// June 2026, and its app still offers them first: Shannon says what works instead of passing the list on.
public struct GeminiSignIn: Equatable, Sendable {
    static let itsWords = "How would you like to authenticate"
    /// The same, in the sidebar, in a notification and on the phone.
    public static let asks = "How do you want to sign in?"

    /// Google turned a personal account away.
    public let refusedPersonal: Bool
    /// Anything else that went wrong, in its words.
    public let problem: String?
    /// Its answers for an account and for Google Cloud, where it has them.
    public let google: DialogOption?
    public let vertex: DialogOption?
    /// The answer its mark is on.
    public let current: Int

    public init?(rows: [String], by ai: AIProvider) {
        guard ai == .google, rows.contains(where: { $0.contains(Self.itsWords) }),
              let ask = ClaudeAsk(rows: rows, by: ai) else { return nil }
        google = ask.options.first { $0.label.hasPrefix("Sign in with Google") || $0.label.hasPrefix("Login with Google") }
        vertex = ask.options.first { $0.label.hasPrefix("Vertex AI") }
        current = ask.current
        let said = (ask.note ?? "").components(separatedBy: "\n\n").filter { $0 != "Get started" && $0 != "? Get started" }.joined(separator: "\n\n")
        refusedPersonal = said.contains("no longer supported for Gemini Code Assist for individuals") || said.contains("Antigravity")
        // Before you picked anything it says that too, as an error.
        let nothingYet = said.isEmpty || said.hasPrefix("No authentication method selected") || said.hasPrefix("You must select an auth method") || said.hasPrefix("Existing API key detected")
        problem = nothingYet || refusedPersonal ? nil : said
    }
}
