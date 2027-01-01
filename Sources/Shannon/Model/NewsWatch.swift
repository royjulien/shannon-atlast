import AppKit
import ShannonCore

/// Follows what works, asks or is done in every window, and where you are, for Shannon's circle at the top of the Mac
/// (`BarNews` has the rules, `MenuBarCircle` puts it there, `BarFace` and `BarPanel` draw it).
@MainActor @Observable
final class NewsWatch {
    /// What the circle shows.
    private(set) var face = BarNews.Face(ring: .quiet)
    /// Beside it: what's asked, or what's done.
    private(set) var words: String?
    /// The chats that work, ask or are done, in every open window.
    private(set) var chats: [BarNews.Chat] = []
    /// The other profiles with a window open, for the foot of the sidebar.
    struct Neighbor: Equatable, Identifiable {
        let id: String, window: UUID, state: BarNews.State?
        /// The one that needs you or is done: where a click takes you.
        var chat: UUID?
        /// It asks something you haven't looked at yet.
        var isNew = false
    }
    private(set) var neighbors: [Neighbor] = []
    /// The profile you're in, or were in last.
    private(set) var home: String?
    /// The windows that fill the screen: macOS hides the top of the Mac there, and the circle is in them.
    private(set) var full: Set<UUID> = []

    /// What you just answered from the circle, until the chat goes on.
    struct Sent: Equatable { let ask: String, words: String, at: Date }
    private(set) var sent: [UUID: Sent] = [:]

    @ObservationIgnored private var rules = BarNews()
    @ObservationIgnored private var since: [BarNews.Item: Date] = [:]
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var next: Task<Void, Never>?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var watches: [NSObjectProtocol] = []

    func start(_ model: AppModel) {
        self.model = model
        UserDefaults.standard.removeObject(forKey: "newsLog") // the list the bell had
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSWindow.didEnterFullScreenNotification, NSWindow.willExitFullScreenNotification, NSWindow.willCloseNotification] {
            // Once it has settled: between two windows there's none for a moment.
            watches.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { self?.look() }
            })
        }
        follow()
    }

    /// The circle tells it: macOS's own notification would say it twice. Not of a window that's closed, whose chats are
    /// put away, nor while nobody can see the circle.
    func tells(ofWindow window: UUID) -> Bool {
        guard let model, !model.launching, model.windows?.isOpen(window) == true else { return false }
        return MenuBarCircle.shared.isInSight || front.map(full.contains) == true
    }

    func went(to chat: UUID) {
        rules.went(to: chat)
        look()
    }

    func chat(_ id: UUID) -> BarNews.Chat? { chats.first { $0.id == id } }

    func answered(_ chat: UUID, _ ask: String, _ words: String) { sent[chat] = Sent(ask: ask, words: words, at: Date()) }
    /// It wasn't there to answer anymore.
    func notAnswered(_ chat: UUID) { sent[chat] = nil }
    /// `asks`: what it asks now. Something else, or still the same a few seconds later: it wants another answer.
    func check(_ chat: UUID, asks: String?) {
        guard let was = sent[chat], let asks, asks != was.ask || Date().timeIntervalSince(was.at) > 4 else { return }
        sent[chat] = nil
    }

    // MARK: Looking

    /// Looks again whenever a chat's status changes, a few times a second at most.
    private func follow() {
        var now: Found?
        withObservationTracking {
            now = gather()
        } onChange: { [weak self] in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100))
                self?.follow()
            }
        }
        look(at: now)
    }

    func look() { look(at: gather()) }

    private struct Found {
        var items: [BarNews.Item] = [], working: [BarNews.Chat] = []
        var visible: Set<UUID> = []
        var states: [(window: UUID, profile: String, state: BarNews.State?)] = []
    }

    private func gather() -> Found? {
        // Chats coming back as Shannon opens aren't news.
        guard let model, !model.launching else { return nil }
        var found = Found()
        for window in model.layout.windows where model.windows?.isOpen(window.id) != false {
            let profile = model.atlast(window.id).homeProfileID
            var most: BarNews.State?
            for tab in window.tabs {
                let state: BarNews.State? = switch model.status(ofTab: tab) {
                case .needsYou: .asking
                // A schedule's run that's done, and one you marked unread yourself, aren't news.
                case .finished: model.isQuietRun(tab) || model.markedUnread.contains(tab.id) ? nil : .done
                case .working: .working
                default: nil
                }
                guard let state else { continue }
                most = max(most ?? state, state)
                if state == .working { found.working.append(.init(id: tab.id, window: window.id, profile: profile, state: state, since: nil)) }
                else { found.items.append(.init(chat: tab.id, window: window.id, profile: profile, asking: state == .asking)) }
                if model.isTabVisible(tab.id) { found.visible.insert(tab.id) }
            }
            found.states.append((window.id, profile, most))
        }
        return found
    }

    /// Changes only what changed, so nothing is drawn again for nothing.
    private func look(at found: Found?) {
        next?.cancel()
        guard let model, let found else { return }
        let (items, working, visible, states) = (found.items, found.working, found.visible, found.states)
        let front = front, full = Set(model.layout.windows.map(\.id).filter(isFull))
        if full != self.full { self.full = full }
        if let front, let profile = states.first(where: { $0.window == front })?.profile, profile != home { home = profile }
        if home == nil { home = states.last?.profile }

        let first = rules.news.isEmpty && since.isEmpty
        let again = rules.look(items, from: .init(front: front, visible: visible, isOpen: MenuBarCircle.shared.isOpen && MenuBarCircle.shared.profile == nil, profile: MenuBarCircle.shared.profile), at: ProcessInfo.processInfo.systemUptime)
        for item in rules.fresh { since[item] = Date() }
        if !first { since = since.filter { items.contains($0.key) } }
        let chats = rules.news.map { BarNews.Chat(id: $0.chat, window: $0.window, profile: $0.profile, state: $0.asking ? .asking : .done, since: since[$0]) } + working
        if chats != self.chats { self.chats = chats }
        let asking = Set(items.filter(\.asking).map(\.chat))
        if sent.keys.contains(where: { !asking.contains($0) }) { sent = sent.filter { asking.contains($0.key) } }

        var neighbors: [Neighbor] = []
        for state in states {
            if let i = neighbors.firstIndex(where: { $0.id == state.profile }) {
                // Two windows in one profile: the one with more to say.
                if let new = state.state, neighbors[i].state.map({ new > $0 }) ?? true { neighbors[i] = Neighbor(id: state.profile, window: state.window, state: new, chat: rules.chat(in: state.window)) }
            } else { neighbors.append(Neighbor(id: state.profile, window: state.window, state: state.state, chat: rules.chat(in: state.window))) }
        }
        for i in neighbors.indices { neighbors[i].isNew = rules.unseen.contains { $0.asking && $0.profile == neighbors[i].id } }
        if neighbors != self.neighbors { self.neighbors = neighbors }

        let face = rules.face(working: working.count, home: home)
        if face.telling != self.face.telling { read(face.telling) }
        if face != self.face { self.face = face }
        if rules.fresh.contains(where: { !visible.contains($0.chat) && tells(ofWindow: $0.window) }) { NewsSound.play() }
        next = again.map { wait in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                if !Task.isCancelled { self?.look() }
            }
        }
    }

    /// The words of what it tells now: its chat's name until the question is on its screen, or its answer is read.
    private func read(_ item: BarNews.Item?) {
        reading?.cancel()
        guard let item, let model, let tab = model.window(item.window)?.tab(item.chat) else { words = nil; return }
        words = item.asking ? model.question(in: tab) ?? tab.displayTitle : tab.displayTitle
        reading = Task { [weak self] in
            if item.asking {
                for _ in 0..<20 where !Task.isCancelled {
                    if let asked = model.question(in: tab) { self?.words = asked.replacingOccurrences(of: "\n", with: " "); break }
                    try? await Task.sleep(for: .milliseconds(150))
                }
            } else if let said = await model.answer(in: tab), !Task.isCancelled { self?.words = said.title }
            guard !Task.isCancelled, let self else { return }
            let place = item.profile == self.home ? "" : " in \(model.atlast(item.window).homeProfileName)"
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: "\(tab.displayTitle) \(item.asking ? "needs you" : "is done")\(place). \(self.words ?? "")",
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
        }
    }

    /// The window you're in; nil while you're in another app.
    private var front: UUID? {
        #if DEBUG
        // Never in front: its window counts as the one you're in.
        if BackgroundCopy.on { return away ? nil : NSApp.orderedWindows.lazy.compactMap { $0 as? TerminalWindow }.first { $0.isVisible }?.windowID }
        #endif
        return NSApp.isActive ? (NSApp.keyWindow as? TerminalWindow)?.windowID ?? (MenuBarCircle.shared.isOpen ? (NSApp.mainWindow as? TerminalWindow)?.windowID : nil) : nil
    }
    var inShannon: Bool { front != nil }

    private func isFull(_ window: UUID) -> Bool {
        #if DEBUG
        if pretendFull { return true }
        #endif
        // Unless the top of the Mac stays there: System Settings, Menu Bar.
        return model?.nsWindow(window)?.styleMask.contains(.fullScreen) == true && !UserDefaults.standard.bool(forKey: "AppleMenuBarVisibleInFullscreen")
    }

    #if DEBUG
    /// For a test: as in another app; as in full screen.
    @ObservationIgnored var away = false { didSet { look() } }
    @ObservationIgnored var pretendFull = false { didSet { look() } }
    #endif
}

extension AppModel {
    /// You go to a chat, from the circle, the sidebar or a notification.
    func go(toChat chat: UUID) {
        news.went(to: chat)
        reveal(tabID: chat)
    }

    /// To a profile, from what says how its chats are doing: to the one that needs you or is done, if there is one.
    func go(to neighbor: NewsWatch.Neighbor) {
        if let chat = neighbor.chat { go(toChat: chat) } else { go(toWindow: neighbor.window) }
    }

    /// The window comes to you, on what it was on.
    func go(toWindow window: UUID) {
        FrontKeeper.shared.broughtByHand()
        windows?.focusWindow(for: window)
        NSApp.activate()
    }

    /// The first pane of a tab with something to say.
    func pane(of tab: TerminalTab, _ status: PaneStatus) -> UUID { tab.paneIDs.first { self.status(ofPane: $0, in: tab) == status } ?? tab.focusedPaneID }

    /// What a chat that's done answered: its first sentence, and the rest.
    func answer(in tab: TerminalTab) async -> (title: String, rest: String?)? {
        guard let path = agents[pane(of: tab, .finished)]?.transcriptPath else { return nil }
        let feed = ConversationFeed(path: path)
        await feed.open()
        return feed.conversation.turns.last(where: { !$0.answer.isEmpty }).flatMap { AnswerWords.split($0.answer) }
    }
}
