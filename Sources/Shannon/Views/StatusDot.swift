import AtlastKit
import ShannonCore
import SwiftUI

extension AppModel.PaneStatus {
    /// The color of a name that wants something of you. The other states leave it alone.
    var callsYou: Color? {
        if self == .needsYou { return Color(Theme.amber) }
        return self == .finished ? Color(Theme.blue) : nil
    }
}

extension AgentSnapshot {
    /// What it's doing, for you to read with the pointer on its chat.
    var inWords: [String] {
        let who = (ai ?? .claude).name
        let now = switch status {
        case .busy: "is working"
        case .waiting: "needs your answer" + (waitingFor.map { ": " + $0 } ?? "")
        case .idle: "is " + (backgroundSummary ?? "waiting for you")
        }
        let request = prNumber.map { number in "Pull request #\(number)" + (prURL.map { ", \($0)" } ?? "") }
        return ["\(who) \(now)", lastPrompt.map { "You asked: " + $0.prefix(140) }, request].compactMap { $0 }
    }
}

/// The O in front of every tab and pane name (VoiceRing). Orange lines always changing shape: the AI is
/// working, and only then. Yellow, swelling slowly: needs you. Blue and still: it finished (or a shell printed
/// something) while you were elsewhere. Green, turning slowly: the chat is free and what it started (agents,
/// shells, a workflow) still runs. A grey circle: nothing new.
struct StatusDot: View {
    @Environment(\.interfaceScale) private var scale
    let status: AppModel.PaneStatus
    /// What it started still runs: an answer you haven't seen stays blue, and turns as the green O does.
    var background = false
    /// The AI in it.
    var who = "Claude"
    /// Its mark, inside the circle, with clear space all around it: no line of the circle touches it, whatever the
    /// row's color. The circle is bigger then, and takes the same room, so the names stay in line.
    var around: AIProvider?
    /// Big enough for the three lines to read.
    static let side: CGFloat = 14

    var body: some View {
        if background && (status == .finished || status == .activity) {
            ring(.done, turning: true).help("\(who) answered. What it started is still running")
        } else {
            dotForStatus
        }
    }

    @ViewBuilder private var dotForStatus: some View {
        switch status {
        case .needsYou: ring(.needsYou).help("Needs you")
        case .finished: ring(.done).help("\(who) finished")
        case .working: ring(.working).help("\(who) is working")
        case .activity: ring(.done).help("New output")
        case .background: ring(.background).help("Still running in the background")
        case .idle: ring(.quiet).help("\(who) is idle")
        case .none: ring(.quiet)
        }
    }

    private func ring(_ mode: VoiceRing.Mode, turning: Bool = false) -> some View {
        let side = around == nil ? Self.side : 26
        return VoiceRing(mode: mode, turning: turning, hollow: around != nil).frame(width: side * scale, height: side * scale)
            .background { if let around { AIBadge(ai: around, size: 11 * scale) } }
            .frame(width: Self.side * scale, height: Self.side * scale)
    }
}
