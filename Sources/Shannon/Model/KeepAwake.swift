import Foundation
import Observation
import ShannonCore

/// Keeps the Mac awake while an AI works (`StayAwake`): macOS stops everything when it goes to sleep by
/// itself, minutes after you last touched it, on battery sooner. The screen still turns off.
@MainActor
@Observable
final class KeepAwake {
    static let shared = KeepAwake()

    /// Chats at work, and whether a command you ran from Chat is.
    private(set) var chats = 0
    private(set) var runsCommand = false
    private(set) var holds = false

    var choice = StayAwake.Choice(rawValue: UserDefaults.standard.string(forKey: "keepAwake") ?? "") ?? .working {
        didSet {
            UserDefaults.standard.set(choice.rawValue, forKey: "keepAwake")
            look()
        }
    }

    @ObservationIgnored private var state = StayAwake()
    /// What macOS holds the Mac awake by. It ends with the app, however that ends.
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private weak var model: AppModel?

    func start(_ model: AppModel) {
        self.model = model
        // Often enough: the shortest a Mac waits before it sleeps is a minute.
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
            MainActor.assumeIsolated { KeepAwake.shared.look() }
        }
        look()
    }

    private func look() {
        guard let model else { return }
        let working = model.agents.filter { pane, agent in
            let serves = agent.hasOnlyShells && (model.sessions.existing(pane)?.onlyServes ?? false)
            return agent.works(onlyServes: serves)
        }.count
        let command = model.commandRuns.values.contains { $0.state == .running }
        if working != chats { chats = working }
        if command != runsCommand { runsCommand = command }
        state.note(working: working > 0 || command, choice: choice)
        guard state.holds != holds else { return }
        holds = state.holds
        if holds {
            // Also keeps macOS from slowing Shannon down while it's behind other windows.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Shannon keeps this Mac awake for work that goes on")
        } else if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        DebugLog.write("keep awake: \(holds) (\(choice.rawValue), \(working) chats, command \(command))")
    }

    /// Why it's awake now, for Settings.
    var now: String? {
        guard holds, choice != .never else { return nil }
        if chats > 0 { return chats == 1 ? "Awake now: a chat is working." : "Awake now: \(chats) chats are working." }
        return runsCommand ? "Awake now: a command is running." : nil
    }
}
