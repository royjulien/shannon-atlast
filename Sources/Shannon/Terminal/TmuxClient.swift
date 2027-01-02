import Foundation
import ShannonCore

/// The tmux in front in a terminal, and which of its panes it shows: an AI in there is followed like any other. tmux is
/// asked in the background, about once a second while something looks.
@MainActor
final class TmuxClient {
    /// The last one it said. One failed answer, as while you switch sessions, doesn't change it.
    private(set) var pane: TmuxPane?
    /// The options that name its server, when it isn't the usual one.
    private(set) var server: [String] = []
    var changed: () -> Void = {}

    private var client: MacProcess?
    private var question: Task<Void, Never>?
    private var next = ContinuousClock.now

    /// `client` is in front, in the terminal called `terminal`.
    func follow(_ client: MacProcess, in terminal: String) {
        if client != self.client {
            forget()
            self.client = client
            server = TmuxSessionRef.server(in: client.arguments ?? [])
        }
        guard question == nil, next <= .now, let tmux = Shell.path(of: "tmux") else { return }
        next = .now + .milliseconds(900)
        let words = server + ["list-clients", "-F", TmuxPane.format]
        question = Task { [weak self] in
            let answer = await Task.detached(priority: .utility) {
                Shell.run(tmux, words).flatMap { TmuxPane(answer: $0, tty: terminal) }
            }.value
            guard let self else { return }
            question = nil
            guard client == self.client, let answer, answer != pane else { return }
            pane = answer
            changed()
        }
    }

    /// There's no tmux in front any more.
    func forget() { (client, pane, server) = (nil, nil, []) }

    /// Whether the session of exactly that name is still there.
    nonisolated static func has(_ session: TmuxSessionRef) -> Bool {
        Shell.path(of: "tmux").flatMap { Shell.run($0, session.socketArgs + ["has-session", "-t", "=\(session.session)"]) } != nil
    }
}
