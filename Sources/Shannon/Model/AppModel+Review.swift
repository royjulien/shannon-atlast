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
