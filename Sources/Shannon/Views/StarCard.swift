import SwiftUI
import AtlastKit
import ShannonCore

/// Asks for a star on GitHub, once your AIs have done a few things for you (`StarAsk` has when). It's the app's own, so
/// it's over your account in every window's sidebar until you answer.
@MainActor @Observable
final class StarAsking {
    static let shared = StarAsking()

    enum Stage: Equatable { case none, asking, sending, thanks }
    private(set) var stage = Stage.none
    /// GitHub's own tool can add the star, signed in as you. Otherwise the page opens.
    private(set) var direct = false

    @ObservationIgnored private var looking = false
    @ObservationIgnored private var rules: StarAsk {
        get { UserDefaults.standard.data(forKey: "starAsk").flatMap { try? JSONDecoder().decode(StarAsk.self, from: $0) } ?? StarAsk() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "starAsk") }
    }
    private static let star = "user/starred" + AppDelegate.repoURL.path

    /// An AI finished what it was asked, `time` after it began.
    func finished(after time: TimeInterval, transcript: String?) {
        guard stage == .none, !looking, !rules.over, time >= StarAsk.shortest, let transcript else { return }
        looking = true
        Task {
            // Its last lines are written a moment after it says it's done.
            try? await Task.sleep(for: .seconds(2))
            let well = await Task.detached { Conversation.endedWell(transcript) }.value
            if rules.finished(after: time, well: well) { await ask() }
            looking = false
        }
    }

    /// Asks, unless GitHub says you've given one.
    private func ask() async {
        guard Onboarding.shared.tour == nil, !Onboarding.shared.going else { return }
        let said = await Task.detached { [star = Self.star] in GitTools.github(["api", star, "--silent"]) }.value
        if said.ok { return rules.star() }
        direct = said.said.contains("HTTP 404")
        stage = .asking
    }

    func give() {
        guard stage == .asking else { return }
        guard direct else { return openPage() }
        stage = .sending
        Task {
            let done = await Task.detached { [star = Self.star] in GitTools.github(["api", "-X", "PUT", star, "--silent"]) }.value
            guard done.ok else { return openPage() }
            rules.star()
            stage = .thanks
            try? await Task.sleep(for: .seconds(4))
            stage = .none
        }
    }

    private func openPage() {
        rules.star()
        stage = .none
        WebBrowser.open(AppDelegate.repoURL)
    }

    func notNow() {
        guard stage == .asking else { return }
        rules.refuse()
        stage = .none
    }

    #if DEBUG
    /// As if the third job had just ended.
    func pretend() { Task { await ask() } }
    #endif
}

/// In the sidebar, over your account.
struct StarLine: View {
    var body: some View {
        let asking = StarAsking.shared
        Group {
            if asking.stage != .none {
                StarCard(asking: asking)
                    .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
                    .overlay(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(Look.hairline)))
                    .padding(.bottom, 6)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: asking.stage)
    }
}

/// Where there's no room for it: in the folded sidebar, and beside Settings when chats are in a row at the top.
struct StarTile: View {
    var box: CGFloat = 36
    @State private var open = false

    var body: some View {
        let asking = StarAsking.shared
        if asking.stage != .none {
            LookIcon("star", "Give Shannon a star", size: 15, box: box, lit: true) { open.toggle() }
                .popover(isPresented: $open, arrowEdge: box < 32 ? .bottom : .trailing) { StarCard(asking: asking).frame(width: 260).presentationBackground(.look(Look.raised)) }
        }
    }
}

private struct StarCard: View {
    let asking: StarAsking
    @Environment(\.interfaceScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if asking.stage == .thanks {
                Label("Thank you!", systemImage: "star.fill").font(.system(size: 13 * scale, weight: .semibold)).foregroundStyle(.look(Look.text))
            } else {
                Text("Shannon Atlast is free and made by one person. A star helps others find it.")
                    .font(.system(size: 12 * scale)).foregroundStyle(.look(Look.text))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button { asking.give() } label: { Label("Star", systemImage: "star") }
                        .buttonStyle(.look(.main, height: 28))
                        .help(asking.direct ? "Adds your star on GitHub" : "Opens Shannon’s page on GitHub")
                    Button("Not now") { asking.notNow() }.buttonStyle(.look(.quiet, height: 28))
                }
                .disabled(asking.stage == .sending)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .accessibilityElement(children: .contain)
    }
}
