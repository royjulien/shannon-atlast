import AppKit
import SwiftUI
import AtlastKit

/// Shannon opening again: each window shows the wordmark being written (LaunchSplash) until what you'll see
/// is back: the chats on screen have their Claude running again, and the page on screen has loaded. The
/// other chats resume behind, one after another. Never before the writing is done, never longer than
/// `longest`, so a slow site or a stuck chat can't hold it.
extension AppModel {
    static let longestLaunch: TimeInterval = 12
    /// After the chats on screen, how long before the others start, and between each.
    static let laterStart: Duration = .milliseconds(1500), laterStep: Duration = .milliseconds(400)

    /// The chats on screen resume first, so they're back soonest; the others follow, one at a time, unless you
    /// pick one first.
    func resumeAtLaunch() {
        let all = recoverablePanes
        resumingAtLaunch = all
        let first = all.filter(onScreen)
        resumingLater = all.filter { !first.contains($0) }
        first.forEach(resumeAgent)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.laterStart)
            while let self, !self.resumingLater.isEmpty {
                let pane = self.resumingLater.removeFirst()
                if self.recovery(pane) != nil { self.resumeAgent(pane) }
                try? await Task.sleep(for: Self.laterStep)
            }
        }
    }

    /// A chat still waiting its turn, picked: it resumes now.
    func resumeNow(_ tabID: UUID) {
        guard !resumingLater.isEmpty, let wid = windowID(containingTab: tabID),
              let tab = window(wid)?.tabs.first(where: { $0.id == tabID }) else { return }
        for pane in tab.paneIDs where resumingLater.contains(pane) {
            resumingLater.removeAll { $0 == pane }
            if recovery(pane) != nil { resumeAgent(pane) }
        }
    }

    /// In the chat its window shows, with the chat on screen.
    private func onScreen(_ pane: UUID) -> Bool {
        guard let (windowID, tab) = layout.location(ofPane: pane) else { return false }
        return stage(windowID).showsChat && window(windowID)?.activeTabID == tab.id
    }

    func watchLaunch() {
        Task { @MainActor [weak self] in
            // Opening the windows keeps the app busy, and the writing starts on screen when that's done: the
            // time counts from the first moment the app is free, so the end of it isn't cut.
            try? await Task.sleep(for: .milliseconds(100))
            let began = Date.now
            while let self, self.launching {
                try? await Task.sleep(for: .milliseconds(200))
                let elapsed = Date.now.timeIntervalSince(began)
                guard elapsed >= LaunchSplash.writing else { continue }
                if elapsed >= Self.longestLaunch || self.backFromLaunch {
                    self.launching = false // WindowContentView fades it
                    if NSApp.isActive, let front = (NSApp.keyWindow as? TerminalWindow)?.windowID { self.seen(windowID: front, reason: "opened") }
                }
            }
        }
    }

    /// What a window's opening waits for, and how much of it is back.
    struct LaunchProgress: Equatable {
        var chats = 0, chatsBack = 0, pages = 0, pagesBack = 0
        var total: Int { chats + pages }
        var fraction: Double { total == 0 ? 0 : Double(chatsBack + pagesBack) / Double(total) }
        var words: String {
            if chatsBack < chats { return chats == 1 ? "Bringing your session back" : "Bringing your sessions back, \(chatsBack) of \(chats)" }
            if pagesBack < pages { return pages == 1 ? "Loading the page" : "Loading the pages, \(pagesBack) of \(pages)" }
            return "Ready"
        }
    }

    func launchProgress(of windowID: UUID) -> LaunchProgress {
        var progress = LaunchProgress()
        for pane in resumingAtLaunch where layout.location(ofPane: pane)?.windowID == windowID && onScreen(pane) {
            progress.chats += 1
            if agents[pane] != nil { progress.chatsBack += 1 }
        }
        if stage(windowID).showsPage {
            progress.pages = 1
            if !atlast(windowID).pageLoading { progress.pagesBack = 1 }
        }
        return progress
    }

    /// Every chat on screen that's resuming has its Claude again, and no page on screen is loading.
    private var backFromLaunch: Bool {
        let chats = resumingAtLaunch.allSatisfy { agents[$0] != nil || !onScreen($0) }
        let pages = layout.windows.allSatisfy { window in !stage(window.id).showsPage || !atlast(window.id).pageLoading }
        return chats && pages
    }
}
