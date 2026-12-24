import AppKit
import ShannonCore

/// Follows what's done or needs you in every window, and where you are, for the card that tells it (`NewsCard` has
/// the rules, `ElsewhereCard` draws it).
@MainActor @Observable
final class NewsWatch {
    struct Card: Equatable { let window: UUID, item: NewsCard.Item }
    /// The card that's open. There's one at most, in the window you're in.
    private(set) var card: Card?
    /// What there is, the newest first.
    private(set) var news: [NewsCard.Item] = []
    /// The windows whose circle pulses: you haven't noticed it yet.
    private(set) var pulsing: Set<UUID> = []
    /// Where each window's circle is, from the window's top left. The card opens from it.
    var places: [UUID: CGRect] = [:]

    /// What the pointer is on.
    enum Spot: Hashable { case circle, card }

    @ObservationIgnored private var rules = NewsCard()
    @ObservationIgnored private var pointer: Set<Spot> = []
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var next: Task<Void, Never>?
    @ObservationIgnored private var watches: [NSObjectProtocol] = []

    func start(_ model: AppModel) {
        self.model = model
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            // Once it has settled: between two windows there's none for a moment.
            watches.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { self?.look() }
            })
        }
        follow()
    }

    func elsewhere(than window: UUID) -> [NewsCard.Item] {
        let others = news.filter { $0.window != window }
        return others.filter(\.asking) + others.filter { !$0.asking }
    }

    /// Its card shows (or is about to) in the window you're in: macOS's own notification would say it twice.
    func tells(ofWindow window: UUID) -> Bool {
        guard let front, model?.launching == false else { return false }
        return front != window && model?.windows?.isOpen(window) == true
    }

    func pointer(on spot: Spot, _ isOn: Bool, in window: UUID) {
        if isOn {
            pointer.insert(spot)
            rules.rest(in: window)
        } else {
            guard pointer.remove(spot) != nil, pointer.isEmpty else { return }
            rules.leave()
        }
        look()
    }

    func went(to chat: UUID) {
        rules.went(to: chat)
        look()
    }

    // MARK: Looking

    /// Looks again whenever a chat's status changes, a few times a second at most.
    private func follow() {
        var now: [NewsCard.Item]?
        withObservationTracking {
            now = found()
        } onChange: { [weak self] in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(100))
                self?.follow()
            }
        }
        look(at: now)
    }

    private func found() -> [NewsCard.Item]? {
        // Chats coming back as Shannon opens aren't news.
        guard let model, !model.launching else { return nil }
        return model.layout.windows.filter { model.windows?.isOpen($0.id) != false }.flatMap { window in
            window.tabs.compactMap { tab in
                let status = model.status(ofTab: tab)
                return status == .finished || status == .needsYou ? NewsCard.Item(chat: tab.id, window: window.id, asking: status == .needsYou) : nil
            }
        }
    }

    private func look() { look(at: found()) }

    private func look(at found: [NewsCard.Item]?) {
        next?.cancel()
        guard let found else { return }
        let again = rules.look(found, front: front, at: ProcessInfo.processInfo.systemUptime)
        // Only what changed, so nothing is drawn again for nothing.
        let card = rules.open.map { Card(window: $0.window, item: $0.item) }
        if card == nil { pointer.remove(.card) }
        if card != self.card { self.card = card }
        if news != rules.news { news = rules.news }
        let pulsing = Set((model?.layout.windows ?? []).map(\.id).filter(rules.pulses))
        if pulsing != self.pulsing { self.pulsing = pulsing }
        next = again.map { wait in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                if !Task.isCancelled { self?.look() }
            }
        }
    }

    /// The window you're in; nil while you're in another app.
    private var front: UUID? {
        #if DEBUG
        // Never in front: its window counts as the one you're in.
        if BackgroundCopy.on { return NSApp.orderedWindows.lazy.compactMap { $0 as? TerminalWindow }.first { $0.isVisible }?.windowID }
        #endif
        return NSApp.isActive ? (NSApp.keyWindow as? TerminalWindow)?.windowID : nil
    }
}
