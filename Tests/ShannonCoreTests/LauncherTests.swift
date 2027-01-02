import Foundation
import Testing
@testable import ShannonCore

@Suite struct LauncherTests {
    private func decode(_ command: String) throws -> Launcher {
        let json = #"{"id":"\#(UUID().uuidString)","name":"Go","command":\#(String(data: try JSONEncoder().encode(command), encoding: .utf8)!)}"#
        return try JSONDecoder().decode(Launcher.self, from: Data(json.utf8))
    }

    @Test func oldButtonsThatStartAnAI() throws {
        let plain = try decode("claude")
        #expect(plain.ai == "claude" && plain.command == "")
        let after = try decode("npm install && nvm use 20 && codex")
        #expect(after.ai == "openai" && after.command == "npm install\nnvm use 20")
    }

    @Test func oldButtonsThatStayCommands() throws {
        #expect(try decode("claude --resume").ai == nil)
        #expect(try decode("npm run dev").ai == nil)
        #expect(try decode("claude --resume").command == "claude --resume")
    }

    @Test func savedAndReadBack() throws {
        let button = Launcher(name: "Dev", command: "npm run dev")
        let back = try JSONDecoder().decode(Launcher.self, from: JSONEncoder().encode(button))
        #expect(back == button) // no AI stays no AI: not read as an old button
        let ai = Launcher(name: "Gemini", command: "", ai: "google")
        #expect(try JSONDecoder().decode(Launcher.self, from: JSONEncoder().encode(ai)) == ai)
    }

    @Test func chain() {
        #expect(Launcher.chain("", then: "claude") == "claude")
        #expect(Launcher.chain("nvm use 20\n\n source .env ", then: "codex") == "nvm use 20 && source .env && codex")
    }
}
