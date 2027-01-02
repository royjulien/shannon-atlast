import Foundation
import Testing
@testable import ShannonCore

@Suite struct AIProviderTests {
    @Test func aCommandLineSaysWhichAI() {
        #expect(AIProvider.of(command: "grok -m grok-4.7") == .grok)
        #expect(AIProvider.of(command: "/opt/homebrew/bin/codex") == .openai)
        #expect(AIProvider.of(command: "claude --resume abc") == .claude)
        #expect(AIProvider.of(command: "gemini -i 'hi'") == .google)
        #expect(AIProvider.of(command: "ls -la") == nil)
    }

    @Test func startingWithAModelAndEffort() {
        #expect(AIProvider.grok.startCommand(model: "grok-4.7", effort: "high") == "grok -m grok-4.7 --effort high")
        #expect(AIProvider.openai.startCommand(model: "", effort: "low") == "codex -c model_reasoning_effort=low")
        #expect(AIProvider.claude.startCommand(model: "opus", effort: nil) == "claude --model opus")
        #expect(AIProvider.google.startCommand() == "gemini")
        // Where Shannon installs them there's a space in the way: quoted once, or no terminal finds it.
        #expect(AIProvider.openai.startCommand(program: "/Users/me/Library/Application Support/Shannon/ai/bin/codex") == "'/Users/me/Library/Application Support/Shannon/ai/bin/codex'")
    }

    @Test func grokModelsComeFromItsOwnList() throws {
        let json = #"{"models":{"grok-4.7":{"info":{"id":"grok-4.7","name":"Grok 4.7","hidden":false,"reasoning_efforts":[{"value":"xhigh","label":"Extra High"},{"value":"high","label":"High","default":true},{"value":"low","label":"Low"}]}},"old":{"info":{"id":"old","name":"Old","hidden":true}}}}"#
        let models = try #require(AIProvider.grokModels(Data(json.utf8)))
        #expect(models.map(\.id) == ["grok-4.7"])
        #expect(models[0].efforts.map(\.id) == ["low", "high", "xhigh"])
        #expect(models[0].defaultEffort == "high")
    }
}

@Suite struct PaneAITests {
    @Test func aTabRemembersTheAIStartedInIt() throws {
        var tab = TerminalTab(cwd: "/tmp")
        tab.updatePane(tab.id) { $0.ai = .grok }
        #expect(tab.pane(tab.id)?.ai == .grok)
        let back = try JSONDecoder().decode(TerminalTab.self, from: JSONEncoder().encode(tab))
        #expect(back.pane(back.id)?.ai == .grok)
    }

    /// Gemini as Shannon installs it, with a key: its own folder goes first on the PATH, in front of the program.
    @Test(arguments: ["zsh", "bash"]) func anAIShannonInstalledStartsWithItsKey(shell: String) throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "key runner \(UUID().uuidString)"), bin = home.appending(path: "ai/bin")
        defer { try? FileManager.default.removeItem(at: home) }
        for folder in [bin, home.appending(path: "keys")] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        func put(_ text: String, _ path: String) throws {
            FileManager.default.createFile(atPath: home.appending(path: path).path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o755])
        }
        try put(AIProvider.keyRunner(keys: home.appending(path: "keys").path), "ai-run")
        try put("export GEMINI_API_KEY='made-up'\n", "keys/google.env")
        try put("#!/usr/bin/env helper\n", "ai/bin/gemini")
        try put("#!/bin/sh\nshift\necho \"$GEMINI_API_KEY|$*\"\n", "ai/bin/helper")
        func run(_ command: String) throws -> String {
            let process = Process(), out = Pipe()
            (process.executableURL, process.arguments) = (URL(fileURLWithPath: "/bin/\(shell)"), shell == "zsh" ? ["-fc", command] : ["-c", command])
            process.standardOutput = out
            try process.run()
            let said = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: said, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let runner = "'\(home.path)/ai-run' google ", program = "'\(bin.path)/gemini'"
        #expect(try run(runner + "PATH='\(bin.path)':\"$PATH\" " + program + " -i 'two words'") == "made-up|-i two words")
        // One of yours, with nothing in front.
        #expect(try run("PATH='\(bin.path)':\"$PATH\"; " + runner + program + " --resume x") == "made-up|--resume x")
    }

    @Test func geminiIsToldItHasAKey() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "gemini-\(UUID().uuidString)"), file = home.appending(path: ".gemini/settings.json")
        defer { try? FileManager.default.removeItem(at: home) }
        func choice() -> String? {
            ((((try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any])?["security"] as? [String: Any])
                .flatMap { $0["auth"] as? [String: Any] }?["selectedType"] as? String
        }
        #expect(AIProvider.geminiUsesItsKey(home: home) && choice() == "gemini-api-key")
        #expect(!AIProvider.geminiUsesItsKey(home: home)) // once
        let mine = "{\n  \"mcpServers\": { \"b\": {}, \"a\": {} }\n}\n"
        try Data(mine.utf8).write(to: file)
        #expect(AIProvider.geminiUsesItsKey(home: home) && choice() == "gemini-api-key")
        #expect(try String(contentsOf: file, encoding: .utf8).hasSuffix(String(mine.dropFirst())))
        try Data("{}".utf8).write(to: file)
        #expect(AIProvider.geminiUsesItsKey(home: home) && choice() == "gemini-api-key")
        // Another choice of yours, or a file with a comment in it, stays as it is.
        for kept in [#"{"security": {"auth": {"selectedType": "vertex-ai"}}}"#, "{ // mine\n}"] {
            try Data(kept.utf8).write(to: file)
            #expect(!AIProvider.geminiUsesItsKey(home: home))
            #expect(try String(contentsOf: file, encoding: .utf8) == kept)
        }
    }
}
