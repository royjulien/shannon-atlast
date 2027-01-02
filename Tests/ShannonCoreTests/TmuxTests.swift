import Foundation
import Testing
@testable import ShannonCore

@Suite("Chats in tmux") struct TmuxTests {
    private let work = TmuxSessionRef(session: "my work", socketArgs: ["-L", "w"])
    private let shop = TmuxSessionRef(session: "shop")

    @Test("which pane a terminal shows, from what tmux says of all its clients") func panes() {
        func pane(_ answer: String, _ tty: String) -> TmuxPane? { TmuxPane(answer: answer, tty: tty) }
        let answer = ["/dev/ttys018\t501\tgarden\t◐ Plant the beans", "/dev/ttys01\t502\tshop\t✳ A cart\tthat works", "/dev/ttys02\t503\tbare", "/dev/ttys03\tsoon\tx\ty"]
            .joined(separator: "\n") + "\n"
        #expect(pane(answer, "/dev/ttys018") == TmuxPane(session: "garden", pid: 501, title: "◐ Plant the beans"))
        #expect(pane(answer, "/dev/ttys01") == TmuxPane(session: "shop", pid: 502, title: "✳ A cart\tthat works"))
        #expect(pane(answer, "/dev/ttys02")?.title == "")
        #expect(pane(answer, "/dev/ttys03") == nil && pane(answer, "/dev/ttys0") == nil && pane("", "/dev/ttys01") == nil)
    }

    @Test("which server, from the command a client was started with", arguments: [
        ("tmux attach -t x", []), ("tmux -L work attach -t x", ["-L", "work"]), ("tmux -S/tmp/sock a", ["-S", "/tmp/sock"]),
        ("tmux -2 -u -L w new -s x", ["-L", "w"]), ("tmux -2uL w", ["-L", "w"]), ("tmux -f my.conf -Lw", ["-L", "w"]),
        ("tmux new -L x", []), // the command's own option
    ])
    func servers(command: String, server: [String]) {
        #expect(TmuxSessionRef.server(in: command.components(separatedBy: " ")) == server)
    }

    @Test("the commands that go back into a session, or make it again") func commands() {
        #expect(shop.attach == "tmux attach -t shop" && work.attach == "tmux -L w attach -t 'my work'")
        #expect(shop.recreate(in: nil, running: nil) == "tmux new-session -d -s shop && tmux attach -t shop")
        #expect(work.recreate(in: "/p/my shop", running: "claude --resume 'x y'").components(separatedBy: " && ") == [
            "tmux -L w new-session -d -s 'my work' -c '/p/my shop'",
            #"tmux -L w send-keys -t 'my work' 'claude --resume '\''x y'\''' Enter"#,
            "tmux -L w attach -t 'my work'",
        ])
    }

    @Test("what a terminal gets back, after a restart") func recovery() throws {
        let chat = AgentSessionRef(sessionID: "9b4e", title: nil, arguments: ["claude"], cwd: "/p/chat")
        func back(_ agent: AgentSessionRef?, _ tmux: TmuxSessionRef?, runs: Bool = false) -> TabRecovery? { TabRecovery(agent: agent, tmux: tmux) { _ in runs } }
        #expect(back(nil, nil) == nil)
        let alone = try #require(back(chat, nil))
        #expect(alone.tmux == nil && alone.command(in: "/p") == "claude --resume 9b4e")
        // Still running, whatever was in it is too.
        let running = try #require(back(chat, shop, runs: true))
        #expect(running.tmux == .running(shop) && running.agent == chat && running.command(in: "/p") == shop.attach)
        // Gone: in the chat's folder, where Claude finds it, and else the terminal's.
        #expect(back(chat, shop)?.command(in: "/p") == shop.recreate(in: "/p/chat", running: "claude --resume 9b4e"))
        let bare = try #require(back(nil, shop))
        #expect(bare.tmux == .gone(shop) && bare.command(in: "/p") == shop.recreate(in: "/p", running: nil))
    }

    @Test("saved with its terminal, and terminals saved before it was") func saved() throws {
        func read(_ data: Data) throws -> TerminalTab { try JSONDecoder().decode(TerminalTab.self, from: data) }
        var tab = try read(Data(#"{"id":"\#(UUID())","autoTitle":"x","agentSession":{"sessionID":"a","arguments":["claude"]}}"#.utf8))
        #expect(tab.agentSession?.sessionID == "a" && tab.agentSession?.cwd == nil && tab.tmuxSession == nil)
        tab.tmuxSession = work
        #expect(try read(JSONEncoder().encode(tab)) == tab)
    }
}
