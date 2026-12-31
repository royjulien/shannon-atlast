import AppKit
import ShannonCore

/// Keeps Shannon where it is while you work in another app: a page a chat opens doesn't take you away from it.
@MainActor
final class FrontKeeper {
    static let shared = FrontKeeper()
    private var rule = StaysBehind()
    /// The app you were in last, other than Shannon.
    private var other: NSRunningApplication?
    private var watches: [Any] = []

    func start() {
        let me = getpid()
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != me { other = front }
        watches.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app.processIdentifier != me else { return }
            MainActor.assumeIsolated { self?.other = app }
        })
        watches.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.rule.cameForward(byHand: Self.clickedOnShannon, now: Date()) { self.goBack() }
            }
        })
        watches.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rule.wentBehind() }
        })
        if let clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.rule.used() }
            return event
        }) { watches.append(clicks) }
    }

    /// Its Dock icon was clicked, or a notification.
    func broughtByHand() { rule.used() }

    /// A program in a chat opened a page through macOS.
    func pageFromChat() { if rule.pageFromChat(now: Date()) { goBack() } }

    private func goBack() {
        guard NSApp.isActive, let other, !other.isTerminated, !other.isHidden else { return }
        DebugLog.write("a chat's page brought Shannon forward: back to \(other.bundleIdentifier ?? "the app before")")
        NSApp.yieldActivation(to: other)
        other.activate(from: .current)
    }

    /// The click that brought it forward is on one of its windows.
    private static var clickedOnShannon: Bool {
        guard CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) < 0.4 else { return false }
        let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        return NSApp.windows.contains { $0.windowNumber == number }
    }
}
