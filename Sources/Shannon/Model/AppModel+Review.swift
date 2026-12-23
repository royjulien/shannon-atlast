import AppKit
import SwiftUI
import ShannonCore

/// The changes page beside the chat, opened from the right panel's files.
extension AppModel {
    /// The project of the chat on screen, once the panel or a page asked for it.
    func projectDesk(in windowID: UUID) -> ProjectDesk? {
        guard let tab = window(windowID)?.activeTab, let folder = currentDirectory(of: tab) else { return nil }
        return PullRequestDesk.shared.project(at: folder)
    }

    /// What the window shows of a project's changes: only over a chat of that project, and there again when you
    /// come back to one.
    func review(in windowID: UUID) -> Reviewing? {
        guard let kept = reviews[windowID], !kept.isEmpty, let desk = projectDesk(in: windowID) else { return nil }
        return kept[desk.root]
    }

    func showReview(_ path: String, of source: Reviewing.Source = .here, whole: Bool = false, in windowID: UUID, desk: ProjectDesk) {
        let review = review(in: windowID) ?? Reviewing(desk: desk, source: source)
        if review.source != source { review.source = source; review.opened = [] }
        review.show(path, whole: whole)
        if place(of: windowID) != nil { leavePlace(in: windowID) }
        // A window with no room for the panel and the changes shows the changes.
        if isSidebarOpen(windowID), let width = nsWindow(windowID)?.contentView?.frame.width, width < Self.leastReview + SidebarPanel.minWidth + 60 {
            withAnimation(.snappy(duration: 0.25)) { setSidebar(windowID, open: false) }
        }
        guard reviews[windowID]?[desk.root] !== review else { return }
        withAnimation(.snappy(duration: 0.2)) { reviews[windowID, default: [:]][desk.root] = review }
    }

    /// From a chat: what it changed in a file, beside it. False when the project's own changes don't have it (sent
    /// since, or the file isn't in a project): the chat shows its lines itself.
    func showChange(_ path: String, from pane: UUID) async -> Bool {
        guard let windowID = layout.location(ofPane: pane)?.windowID, let folder = agents[pane]?.cwd else { return false }
        let desks = PullRequestDesk.shared
        desks.refresh(folder, now: true)
        for turn in 0..<30 {
            if turn > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            switch desks.place(of: folder) {
            case .nothing: return false
            case .looking: continue
            case .project(let desk):
                guard !desk.plain, let file = Self.path((path as NSString).expandingTildeInPath, in: desk.root) else { return false }
                let changes = desk.changes
                if (changes.new + changes.committed).contains(where: { $0.path == file }) {
                    showReview(file, in: windowID, desk: desk)
                    return true
                }
                // Read a moment ago, before Claude's last edit: once more.
                if desk.local != nil, turn > 9 { return false }
            }
        }
        return false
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
        if reviewHasKeyboard(in: windowID) || nsWindow(windowID)?.firstResponder === nsWindow(windowID) {
            DispatchQueue.main.async { [weak self] in self?.putKeyboardBack(in: windowID) }
        }
    }

    func reviewHasKeyboard(in windowID: UUID) -> Bool {
        var view = nsWindow(windowID)?.firstResponder as? NSView
        while let now = view {
            // Its find field is in the same scroll view as its text.
            if now.identifier?.rawValue == DiffTextView.identifier || (now as? NSScrollView)?.documentView is DiffTextView { return true }
            view = now.superview
        }
        return false
    }

    /// ⌘W closes it when you're in it, or when it covers what you'd close otherwise.
    func reviewTakesClose(in windowID: UUID) -> Bool {
        guard review(in: windowID) != nil, place(of: windowID) == nil else { return false }
        return reviewHasKeyboard(in: windowID) || pageUnderReview(in: windowID)
    }
    /// The keyboard is on the page the changes cover.
    private func pageUnderReview(in windowID: UUID) -> Bool { stage(windowID).onPage }
}
