import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// A new Shannon's first minutes: the steps it opens on (Welcome.swift), the look around after them (Tour.swift), and
/// the list in the sidebar of what's left to try (GettingStarted.swift).
@MainActor @Observable
final class Onboarding {
    static let shared = Onboarding()

    // MARK: The steps

    enum Step: Int, CaseIterable { case ai, talk, browser, look, know }

    /// The step it's on, kept so it comes back there when macOS has Shannon reopen for a permission.
    private static let stepKey = "welcomeStep"
    var step = Step.ai { didSet { UserDefaults.standard.set(step.rawValue, forKey: Self.stepKey) } }
    /// You picked an AI. Until then, the one that's ready is.
    private(set) var picked = false
    /// Out getting an API key: the page is in the window, the steps wait, and this one's field is open after it.
    var gettingKey: AIProvider?
    var typingKey = false
    /// The card asking you to set your AI up is put away, until Shannon opens again.
    var notNow = false
    @ObservationIgnored private var begun = false

    /// The first time Shannon opens; and again when macOS had it reopen in the middle of it.
    func begin(in windowID: UUID, _ model: AppModel) {
        guard !begun else { return }
        begun = true
        let defaults = UserDefaults.standard, left = (defaults.object(forKey: Self.stepKey) as? Int).flatMap(Step.init(rawValue:))
        guard left != nil || !defaults.bool(forKey: "featuresShown") else { return }
        if left == nil {
            defaults.set(true, forKey: "featuresShown")
            listed = true
        }
        model.firstChat = model.window(windowID)?.activeTab?.focusedPaneID
        model.welcome(in: windowID, from: left ?? .ai)
    }

    /// The AI the steps talk about, and new chats start with.
    var ai: AIProvider {
        let accounts = AIAccounts.shared
        if picked || accounts.hasDefault { return accounts.defaultAI }
        // One that's still being asked may well be ready: the choice doesn't jump away from it and back.
        let there = AIProvider.allCases.filter { accounts.status($0) != .notInstalled }
        return FirstSteps.suggested(ready: Set(there.filter { accounts.status($0).ready || accounts.status($0) == .checking }), installed: Set(there))
    }

    func pick(_ ai: AIProvider) {
        picked = true
        typingKey = false
        AIAccounts.shared.add(ai)
        AIAccounts.shared.defaultAI = ai
    }

    /// They've begun and aren't over, also in the moment before the card is up.
    var going: Bool { UserDefaults.standard.object(forKey: Self.stepKey) != nil }

    func over() {
        pick(ai)
        gettingKey = nil
        typingKey = false
        UserDefaults.standard.removeObject(forKey: Self.stepKey)
    }

    /// You're away on a page the steps sent you to: they make room for it, and come back by themselves.
    var away: Bool { ClaudeAccount.shared.signingIn || AISetup.shared.signingIn != nil || gettingKey != nil }

    // MARK: The look around

    struct Tour: Equatable {
        let window: UUID
        let stops: [TourStop]
        var at = 0
        var stop: TourStop { stops[at] }
        var last: Bool { at == stops.count - 1 }
    }
    private(set) var tour: Tour?

    func showAround(in windowID: UUID, _ model: AppModel) {
        let stops = TourStop.allCases.filter { stop in
            switch stop {
            case .project: model.tabsOnLeft && !model.isRail(windowID) && !model.stage(windowID).narrow
            case .message: model.startInGodMode && AIAccounts.shared.ready(AIAccounts.shared.defaultAI)
            default: true
            }
        }
        tour = Tour(window: windowID, stops: stops)
        tour?.stop.prepare(windowID, model)
    }

    func next(_ model: AppModel) {
        guard let now = tour else { return }
        guard !now.last else { return endTour(model) }
        tour?.at += 1
        tour?.stop.prepare(now.window, model)
    }

    func endTour(_ model: AppModel) {
        guard let window = tour?.window else { return }
        tour = nil
        model.showChat(in: window)
        model.putKeyboardBack(in: window)
    }

    // MARK: What's left to try

    private static let doneKey = "firstSteps.done", listedKey = "firstSteps.listed"
    private(set) var steps = FirstSteps(saved: UserDefaults.standard.stringArray(forKey: Onboarding.doneKey) ?? [])
    /// Only in a Shannon that opened for the first time, until you hide it.
    private(set) var listed = UserDefaults.standard.bool(forKey: Onboarding.listedKey) {
        didSet { UserDefaults.standard.set(listed, forKey: Self.listedKey) }
    }
    @ObservationIgnored private var watch: Timer?
    /// What's on the list, for the AI your chats start with.
    var list: [FirstSteps.Step] { FirstSteps.listed(opensSites: AIAccounts.shared.opensSites(ai)) }

    func hideList() { listed = false }

    /// Looks every other second, while the list is there and not all done, rather than redraw the sidebar with each
    /// thing it depends on.
    func start(_ model: AppModel) {
        // All done the last time: it has said so.
        if listed, steps.all(of: list) { listed = false }
        watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self, weak model] _ in
            MainActor.assumeIsolated {
                guard let self, let model, model.welcoming == nil, self.begun else { return }
                guard self.listed, !self.steps.all(of: self.list) else { self.watch?.invalidate(); return }
                var steps = self.steps
                if steps.look(Self.done(in: model)) {
                    self.steps = steps
                    UserDefaults.standard.set(steps.saved, forKey: Self.doneKey)
                }
            }
        }
    }

    private static func done(in model: AppModel) -> Set<FirstSteps.Step> {
        var done = Set<FirstSteps.Step>()
        if AIProvider.allCases.contains(where: { AIAccounts.shared.status($0).ready }) { done.insert(.ai) }
        if AtlastHost.importedProfiles > 0 && AtlastHost.bringingOver == nil || AtlastHost.broughtSafariOver { done.insert(.browser) }
        if !model.projects.isEmpty { done.insert(.project) }
        if AtlastHost.hasTabsOfAIs { done.insert(.page) }
        if model.agents.count > 1 { done.insert(.two) }
        return done
    }

    /// Does the step, or takes you where it's done.
    func go(_ step: FirstSteps.Step, in windowID: UUID, _ model: AppModel) {
        switch step {
        case .ai: SettingsPanel.shared.show(tab: "ai", model: model)
        case .browser: AtlastHost.hasChrome ? model.atlast(windowID).importFromChrome() : model.atlast(windowID).importFromSafari()
        case .project: model.newProject(in: windowID)
        case .page: model.suggest("Open wikipedia.org and tell me what’s in the news today", in: windowID)
        case .two: model.newSession(in: windowID)
        }
    }
}

extension AppModel {
    /// The first steps, in this window, once Shannon has finished opening.
    func welcome(in windowID: UUID, from step: Onboarding.Step = .ai) {
        Onboarding.shared.step = step
        Task { @MainActor [weak self] in
            while self?.launching == true { try? await Task.sleep(for: .milliseconds(200)) }
            try? await Task.sleep(for: .milliseconds(300))
            self?.welcoming = windowID // WindowContentView fades it
        }
    }

    /// `finished`: gone through to the end, not left for later.
    func endWelcome(finished: Bool = false) {
        guard let windowID = welcoming else { return }
        Onboarding.shared.over()
        welcoming = nil
        MacPermissions.shared.stopWaiting()
        if !finished { MacPermissions.shared.askNotificationsIfNew() }
        startFirstChat()
        guard finished else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450)) // the card has faded
            if let self, self.welcoming == nil { Onboarding.shared.showAround(in: windowID, self) }
        }
    }

    /// A new Shannon opens on a chat with your AI, not on a bare terminal: once the first steps are over and it's
    /// ready, and only while nothing was done in the session it opened with.
    func startFirstChat() {
        let ai = AIAccounts.shared.defaultAI
        guard let pane = firstChat, !Onboarding.shared.going, AIAccounts.shared.status(ai).ready else { return }
        firstChat = nil
        guard let (windowID, tab) = layout.location(ofPane: pane), agents[pane] == nil, let session = sessions.existing(pane),
              session.runningCommand == nil, session.screenRows().filter({ !$0.isEmpty }).count <= 3 else { return }
        session.view.send(txt: AIAccounts.shared.command(ai) + "\r")
        if ai != .claude { update(windowID) { $0.updateTab(tab.id) { $0.updatePane(pane) { $0.ai = ai } } } }
    }

    /// Puts words in the message field of the chat you're in, for you to send; in a new chat when you're in none.
    func suggest(_ words: String, in windowID: UUID) {
        showChat(in: windowID)
        if window(windowID)?.activeTab.map({ agents[$0.focusedPaneID] == nil }) ?? true { newSession(in: windowID) }
        guard let pane = window(windowID)?.activeTab?.focusedPaneID else { return }
        // In the terminal, what you'd type, without Return: once its AI is up to take it.
        Task { @MainActor [weak self] in
            for _ in 0..<60 where self?.agents[pane] == nil { try? await Task.sleep(for: .milliseconds(250)) }
            guard let self, self.agents[pane] != nil else { return }
            if self.startInGodMode {
                self.readerDrafts[pane, default: ReaderDraft()].text = words
                self.draftsGivenBack += 1
            } else {
                self.sessions.existing(pane)?.view.send(txt: words)
            }
            self.putKeyboardBack(in: windowID)
        }
    }
}
