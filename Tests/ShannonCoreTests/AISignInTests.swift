import Foundation
import Testing
@testable import ShannonCore

/// The first screens of ChatGPT's and Gemini's apps, as they draw them (codex-rs/tui 0.180.0, gemini-cli 0.74).
@Suite struct AISignInTests {
    private func asked(_ rows: [String], _ ai: AIProvider) -> ClaudeAsk? { ClaudeAsk(rows: Array(rows[AIScreen.read(rows, by: ai).rows]), by: ai) }

    let codexLogin = [
        "                 ⢀⣠⣴⣶⣿⣿⣷⣶⣤⣀⣀⣀⣀⣀⡀", "                ⣰⣿⣿⠟⠛⠉⣩⣭⣿⣿⣿⠿⠿⠿⣿⣿⣷⣄", "             ⣀⣤⣶⣿⣿⠃⢠⣶⣿⡿⠟⠋⣁⣤⣶⣦⣄⡀⠙⣿⣿⣧", "",
        "  Welcome to Codex, OpenAI's command-line coding agent", "",
        "  Choose how you want to use Codex.", "",
        "> 1. Sign in with ChatGPT", "     Usage included with Plus, Pro, Business, and Enterprise plans", "",
        "  2. Sign in with Device Code", "     Sign in from another device with a one-time code", "",
        "  3. Sign in another way", "     Use an API key or another provider", "",
        "  Press enter to continue",
    ]

    /// Its logo, in dots, was the title of the question, in the sidebar and in the chat.
    @Test func aLogoIsNotAQuestion() throws {
        #expect(AIProvider.openai.question(onScreen: codexLogin) == "Choose how you want to use Codex.")
        let ask = try #require(asked(codexLogin, .openai))
        #expect(ask.title == "Choose how you want to use Codex.")
        #expect(ask.note == "Welcome to Codex, OpenAI's command-line coding agent")
        #expect(ask.options.map(\.label) == ["Sign in with ChatGPT", "Sign in with Device Code", "Sign in another way"])
        #expect(ask.details[1] == "Usage included with Plus, Pro, Business, and Enterprise plans" && ask.details[3] == "Use an API key or another provider")
        #expect(ask.isSimple)
    }

    /// What went wrong is under the answers there.
    @Test func whatWentWrongIsSaid() throws {
        let ask = try #require(asked(codexLogin + ["", "  Sign-in could not be completed: the code expired"], .openai))
        #expect(ask.note?.contains("the code expired") == true)
        #expect(ask.title == "Choose how you want to use Codex.")
    }

    @Test func aLongAnswerIsStillOne() throws {
        let ask = try #require(asked([
            "  Would you like to run the following command?", "", "  $ git push", "", "› 1. Yes, proceed (y)",
            "  2. Yes, and don't ask again for commands", "     that start with `git push` (p)", "  3. No (esc)", "", "  Press enter to confirm or esc",
        ], .openai))
        #expect(ask.options[1].label == "Yes, and don't ask again for commands that start with `git push`")
    }

    /// A command keeps what it draws.
    @Test func aCommandStaysAsItIs() throws {
        let ask = try #require(asked(["  Would you like to run the following command?", "", "  $ echo '███ done'", "", "› 1. Yes, proceed (y)", "  2. No (esc)", "",
                                      "  Press enter to confirm or esc to cancel"], .openai))
        #expect(ask.subject == "echo '███ done'")
    }

    @Test func whatItAsksIsTheTitle() throws {
        let ask = try #require(asked([
            "  Would you like to make the following edits?", "", "  Description: command failed; retry without sandbox?", "  Destination: /tmp/lamp/lamp.js", "", "",
            "› 1. Yes, proceed (y)", "  2. No, and tell Codex what to do differently (esc)", "", "  Press enter to confirm or esc to cancel",
        ], .openai))
        #expect(ask.title == "Would you like to make the following edits?")
        #expect(ask.note?.contains("retry without sandbox?") == true && ask.note?.contains("/tmp/lamp/lamp.js") == true)
    }

    private func boxed(_ lines: [String], width: Int = 78) -> [String] {
        ["╭" + String(repeating: "─", count: width) + "╮"] + lines.map { "│ " + $0.padding(toLength: width - 1, withPad: " ", startingAt: 0) + "│" }
            + ["╰" + String(repeating: "─", count: width) + "╯"]
    }

    /// The edge of Gemini's box went over the words, as lines of its question.
    @Test func aBoxHasNoEdgeInTheWords() throws {
        let ask = try #require(asked(boxed([
            "", "Do you trust the files in this folder?", "", "Trusting a folder allows Gemini CLI to load its local configurations,",
            "including custom commands and hooks.", "", "● 1. Trust folder (lamp)", "  2. Trust parent folder (home)", "  3. Don't trust", "",
        ]), .google))
        #expect(ask.title == "Do you trust the files in this folder?")
        #expect(ask.note == "Trusting a folder allows Gemini CLI to load its local configurations, including custom commands and hooks.")
    }

    private func geminiAuth(_ error: [String]) -> [String] {
        boxed(["", "? Get started", "", "  How would you like to authenticate for this project?", "", "  ● 1. Sign in with Google", "    2. Use Gemini API Key",
               "    3. Vertex AI", ""] + error.map { "  " + $0 } + (error.isEmpty ? [] : [""])
            + ["  (Use Enter to select)", "", "  Terms of Services and Privacy Notice for Gemini CLI", "", "  https://geminicli.com/docs/resources/tos-privacy/", ""])
    }
    private func signIn(_ rows: [String]) -> GeminiSignIn? { GeminiSignIn(rows: Array(rows[AIScreen.read(rows, by: .google).rows]), by: .google) }

    @Test func geminiAsksHowToSignIn() throws {
        for error in [[], ["No authentication method selected."]] {
            let rows = geminiAuth(error), ask = try #require(signIn(rows))
            #expect(!ask.refusedPersonal && ask.problem == nil)
            #expect(ask.google?.number == 1 && ask.vertex?.number == 3 && ask.current == 1)
            #expect(AIProvider.google.question(onScreen: rows) == GeminiSignIn.asks)
        }
    }

    @Test func googleTurnsAPersonalAccountAway() throws {
        let ask = try #require(signIn(geminiAuth([
            "Failed to sign in. Message: This client is no longer supported for Gemini", "Code Assist for individuals. To continue using Gemini, please migrate to",
            "the Antigravity suite of products: https://antigravity.google", "", "If you are using a Google Cloud or Enterprise account, ensure the",
            "GOOGLE_CLOUD_PROJECT environment variable is set.",
        ])))
        #expect(ask.refusedPersonal && ask.problem == nil && ask.google != nil)
        let other = try #require(signIn(geminiAuth(["Failed to sign in. Message: no connection to the server"])))
        #expect(!other.refusedPersonal && other.problem == "Failed to sign in. Message: no connection to the server")
    }

    @Test func otherQuestionsOfGeminisStayTheirs() {
        #expect(signIn(boxed(["Allow execution of: 'ls'?", "", "● 1. Allow once", "  2. No (esc)"])) == nil)
        #expect(GeminiSignIn(rows: geminiAuth([]), by: .openai) == nil)
    }

    /// You add a key after Google turned your account away: the key is what it uses from then on.
    @Test func aKeyJustAddedIsUsed() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "gemini-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appending(path: ".gemini/settings.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        func after(_ text: String, now: Bool) throws -> (done: Bool, text: String) {
            try text.write(to: file, atomically: true, encoding: .utf8)
            let done = AIProvider.geminiUsesItsKey(home: home, now: now)
            return (done, try String(contentsOf: file, encoding: .utf8))
        }
        let account = #"{"ui": {"theme": "a"}, "security": {"folderTrust": {"enabled": true}, "auth": {"selectedType": "oauth-personal", "x": 1}}}"#
        #expect(try after(account, now: false) == (false, account))
        #expect(try after(account, now: true) == (true, account.replacingOccurrences(of: "oauth-personal", with: "gemini-api-key")))
        for text in [#"{"security": {}}"#, #"{"security": {"auth": {}}}"#, #"{"security": {"auth": {"useExternal": false}, "b": 2}}"#, #"{"a": 1}"#, "{}"] {
            let (done, new) = try after(text, now: true)
            let auth = ((try JSONSerialization.jsonObject(with: Data(new.utf8)) as? [String: Any])?["security"] as? [String: Any])?["auth"] as? [String: Any]
            #expect(done && auth?["selectedType"] as? String == "gemini-api-key", "\(text)")
        }
        #expect(try !after("{ // mine\n}", now: true).done)
    }
}
