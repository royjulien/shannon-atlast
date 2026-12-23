import Foundation
import AtlastKit
import ShannonCore

/// A page kept beside a chat (a design you're talking about, the site you're building): pick the chat and its
/// page comes up in the browser; pick the page and its chat comes up. When the chat finishes a turn, the page
/// reloads to show what changed. Linked by address, so it holds across launches.
extension AppModel {
    func linkedPage(of tabID: UUID) -> URL? {
        layout.windows.lazy.compactMap { $0.tab(tabID) }.first?.linkedPage.flatMap(URL.init(string:))
    }

    /// Keeps `url` with the chat, or nothing (`nil`).
    func link(_ tabID: UUID, to url: URL?) {
        guard let wid = windowID(containingTab: tabID) else { return }
        update(wid) { $0.updateTab(tabID) { $0.linkedPage = url?.absoluteString } }
    }

    /// The chat was picked: its page goes to the front of the browser, beside it if the page shows.
    func followLink(ofChat tabID: UUID) {
        guard let url = linkedPage(of: tabID), let wid = windowID(containingTab: tabID) else { return }
        let browser = atlast(wid)
        guard !AtlastWindow.samePage(browser.shownTab?.address, url) else { return }
        browser.bringUp(url)
    }

    /// A web tab was picked while the page shows: the chat it's kept with comes up beside it.
    func followLink(ofPageIn windowID: UUID) {
        let stage = stage(windowID)
        guard stage.showsPage, stage.place == nil, let address = atlast(windowID).shownTab?.address,
              let window = window(windowID) else { return }
        if let active = window.activeTab, AtlastWindow.samePage(active.linkedPage.flatMap(URL.init(string:)), address) { return }
        guard let chat = window.tabs.first(where: { AtlastWindow.samePage($0.linkedPage.flatMap(URL.init(string:)), address) }) else { return }
        update(windowID) { $0.select(chat.id) }
        if stage.chatOnScreen { clearIndicators(chat.id) }
    }

    /// The chat finished a turn: the page it's kept with shows what changed.
    func reloadLinkedPage(ofPane paneID: UUID) {
        guard let (wid, tab) = layout.location(ofPane: paneID), let url = tab.linkedPage.flatMap(URL.init(string:)),
              stage(wid).showsPage else { return }
        atlast(wid).reloadIfShown(url)
    }

    /// From the Library: the design beside the chat that made it, kept together, side by side.
    func openBeside(in windowID: UUID) {
        guard let viewed = viewing.removeValue(forKey: windowID) else { return }
        let thing = viewed.thing
        guard let chat = openChat(session: thing.session, folder: thing.folder, in: windowID) else { return viewed.page.close() }
        link(chat, to: thing.url)
        viewed.page.moveToTabs()
        pick(stage(windowID).pair, in: windowID)
        use(.chat, in: windowID)
    }
}
