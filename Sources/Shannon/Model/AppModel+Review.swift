import AppKit
import SwiftUI
import ShannonCore

/// The changes page beside the chat, opened from the right panel's files.
extension AppModel {
    /// The project of the chat on screen, once the panel or a page asked for it.
    func projectDesk(in windowID: UUID) -> ProjectDesk? {
        guard let tab = window(windowID)?.activeTab, let folder = projectFolder(ofPane: tab.focusedPaneID) else { return nil }
        return PullRequestDesk.shared.project(at: folder)
    }

    /// Where a chat's project is worked on. An AI often makes a copy of the project to work in (a git worktree), and
    /// that's where its changes and its pull request are, not in the folder the chat was started in. Nil: not known yet.
    func projectFolder(ofPane paneID: UUID) -> String? {
        guard let at = layout.location(ofPane: paneID), let start = sessions.currentDirectory(of: paneID) ?? at.tab.pane(paneID)?.cwd else { return nil }
        let desks = PullRequestDesk.shared
        // It goes to another copy while you're reading this one: what you read stays.
        if let shown = panelShows[paneID], shown.from == start, let desk = desks.project(at: shown.folder),
           reviews[at.windowID]?[desk.root] != nil || desk.viewing != nil || desk.working != nil || desk.writing { return shown.folder }
        return desks.folder(from: start, working: agents[paneID]?.workFolder)
    }

    /// The panel's look at a chat's project, every few seconds: at where the chat started and where it works.
    func lookAtProject(ofPane paneID: UUID, now: Bool = false) {
        guard let tab = layout.location(ofPane: paneID)?.tab, let start = sessions.currentDirectory(of: paneID) ?? tab.pane(paneID)?.cwd else { return }
        let folder = projectFolder(ofPane: paneID)
        PullRequestDesk.shared.find([start, agents[paneID]?.workFolder].compactMap { $0 }.filter { $0 != folder })
        guard let folder else { return }
        panelShows[paneID] = (start, folder)
        PullRequestDesk.shared.refresh(folder, now: now)
    }

    /// What the window shows of a project's changes: only over a chat of that project, and there again when you
    /// come back to one.
    func review(in windowID: UUID) -> Reviewing? {
        guard let kept = reviews[windowID], !kept.isEmpty, let desk = projectDesk(in: windowID) else { return nil }
        return kept[desk.root]
    }

    func showReview(_ path: String, of source: Reviewing.Source = .here, whole: Bool = false, in windowID: UUID, desk: ProjectDesk) {
        let review = review(in: windowID) ?? Reviewing(desk: desk, source: source)
        if let pane = window(windowID)?.activeTab?.focusedPaneID { lookAtProject(ofPane: pane) }
        if review.source != source { review.source = source; review.opened = [] }
        review.show(path, whole: whole)
        if place(of: windowID) != nil { leavePlace(in: windowID) }
        // A window with no room for the panel and the changes shows the changes.
        panelGivesWay(in: windowID)
        guard reviews[windowID]?[desk.root] !== review else { return }
        withAnimation(.snappy(duration: 0.2)) { reviews[windowID, default: [:]][desk.root] = review }
        again { $0.reviews[windowID] = $0.reviews[windowID] }
    }

    /// From a chat: what it changed in a file, beside it. False when the project's own changes don't have it (sent
    /// since, or the file isn't in a project): the chat shows its lines itself.
    func showChange(_ path: String, from pane: UUID) async -> Bool {
        guard let windowID = layout.location(ofPane: pane)?.windowID else { return false }
        let desks = PullRequestDesk.shared
        var asked: String?
        for turn in 0..<30 {
            if turn > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            guard let folder = projectFolder(ofPane: pane) else {
                if turn == 0 { lookAtProject(ofPane: pane) }
                continue
            }
            if asked != folder { asked = folder; desks.refresh(folder, now: true) }
            switch desks.place(of: folder) {
            case .nothing: return false
            case .looking: continue
            case .project(let desk):
                guard !desk.plain, let file = Self.path((path as NSString).expandingTildeInPath, in: desk.root) else { return false }
                let changes = desk.changes
                if (changes.new + changes.committed).contains(where: { $0.path == file }) {
                    // Beside a chat shows its own project: this one works in another (its folder and the terminal's can differ).
                    guard projectDesk(in: windowID) === desk else { return false }
                    // First: the window is drawn again when the changes come, and would miss what changes after them.
                    if hasRoomBeside(in: windowID) { panelMakesRoom(in: windowID) }
                    showReview(file, in: windowID, desk: desk)
                    return true
                }
                // Read a moment ago, before Claude's last edit: once more.
                if desk.local != nil, turn > 9 { return false }
            }
        }
        return false
    }

    /// The answer and what it changed fit next to each other, but not with the panel too, which lists the same files.
    private func hasRoomBeside(in windowID: UUID) -> Bool {
        guard let width = nsWindow(windowID)?.frame.width else { return false }
        let gap = WindowContentView.gap, left = tabsOnLeft ? (isRail(windowID) ? ProjectRail.width : widths(windowID).sidebar) + gap : gap
        let both = StagePanes.leastChat + StagePanes.seam(browserVibe) + StagePanes.leastPage, room = width - left - gap
        return room >= both && room - SidebarPanel.width(widths(windowID).panel) - gap < both
    }

    /// A file's place in a project, whichever way both are written ("/tmp" is "/private/tmp").
    private static func path(_ file: String, in root: String) -> String? {
        for (file, root) in [(file, root), (URL(fileURLWithPath: file).resolvingSymlinksInPath().path, URL(fileURLWithPath: root).resolvingSymlinksInPath().path)]
        where file.hasPrefix(root + "/") { return String(file.dropFirst(root.count + 1)) }
        return nil
    }

    /// Narrower, code can't be read.
    static let leastReview: CGFloat = 320

    func closeReview(in windowID: UUID) {
        guard let review = review(in: windowID) else { return }
        reviews[windowID]?[review.desk.root] = nil
        panelTakesRoomBack(in: windowID)
        again { $0.reviews[windowID] = $0.reviews[windowID] }
        if reviewHasKeyboard(in: windowID) || nsWindow(windowID)?.firstResponder === nsWindow(windowID) {
            DispatchQueue.main.async { [weak self] in self?.putKeyboardBack(in: windowID) }
        }
    }

    func reviewHasKeyboard(in windowID: UUID) -> Bool {
        // Its find field is in the same scroll view as its text.
        (nsWindow(windowID)?.firstResponder as? NSView)?.upward.contains {
            $0.identifier?.rawValue == DiffTextView.identifier || ($0 as? NSScrollView)?.documentView is DiffTextView
        } == true
    }

    /// ⌘W closes it when you're in it, or when it covers what you'd close otherwise.
    func reviewTakesClose(in windowID: UUID) -> Bool {
        guard review(in: windowID) != nil, place(of: windowID) == nil else { return false }
        return reviewHasKeyboard(in: windowID) || pageUnderReview(in: windowID)
    }
    /// The keyboard is on the page the changes cover.
    private func pageUnderReview(in windowID: UUID) -> Bool { stage(windowID).onPage }
}
