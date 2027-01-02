import SwiftUI
import WebKit

/// What Shannon sees of Atlast: one `AtlastWindow` per Shannon window, and the views that draw
/// Atlast's toolbar, tab strip and page inside it. Everything else stays inside AtlastKit.
@MainActor
public enum AtlastHost {
    /// Posted with a window whose keyboard went nowhere when something over it closed.
    public static let keyboardLost = Notification.Name("AtlastKeyboardLost")
    /// The first window's browser loads the profiles and runs the Claude server; the others share them.
    private static var primary: Browser?
    private static var keyMonitor: Any?

    /// Atlast's window state for one Shannon window, with tabs of its own.
    /// In `profileID` (the one the window was in last time), when that profile still exists, on the tabs it had
    /// there (`tabs`); otherwise in the first window's profile.
    public static func makeWindow(profileID: String? = nil, tabs: String? = nil) -> AtlastWindow {
        let browser: Browser
        if let primary {
            browser = primary.claimed || primary.closing ? Browser(profileID: primary.currentProfile.home.id) : primary
        } else {
            Moving.prepare()
            browser = Browser()
            primary = browser
            installKeyMonitor()
        }
        let window = AtlastWindow(browser: browser), app = AppState.shared
        let profile = app.profiles.first { $0.id == profileID } ?? app.profiles.first { $0 === browser.currentProfile.home } ?? app.profiles[0]
        let own = app.spaces.first { $0.id == tabs && $0.home === profile && app.window(on: $0) == nil }
        browser.switchProfile(own ?? profile, remember: false)
        if own == nil, let tabs { browser.reopenTabs(ofWindow: tabs) }
        return window
    }

    /// Once the windows open at the last quit are back, each made with its profile and tabs.
    public static func windowsAreBack() { AppState.shared.windowsAreBack() }

    /// One of the browser's pages (general, passwords, cards, history, privacy), for Shannon's Settings.
    /// `window`: the one Settings was opened from, where what it opens goes.
    public static func settingsView(_ pane: String, in window: AtlastWindow?) -> AnyView {
        guard let browser = window?.browser ?? primary else { return AnyView(Text("The browser hasn’t started yet.").foregroundStyle(.look(Look.muted))) }
        // Atlast reads its settings (the downloads folder, the pane to open) from its own defaults, not Shannon's.
        return AnyView(SettingsView(pane: pane).environment(browser).defaultAppStorage(Atlast.defaults))
    }

    /// Shannon: starts a chat with this as its first message, in the window that asks; and the name of the AI that
    /// answers, for someone who doesn't have Claude.
    public static func onAskClaude(_ name: @escaping () -> String, _ ask: @escaping (String, AtlastWindow) -> Void) {
        AppState.shared.askedName = name
        AppState.shared.askClaude = { text, browser in ask(text, AtlastWindow(existing: browser)) }
    }

    /// Shannon: draws an AI's own mark (`WebAI.id`), this big.
    public static func onMark(_ mark: @escaping (String, CGFloat) -> AnyView?) { AppState.shared.markOfAI = mark }

    /// Shannon: the chats a new tab offers to go back to, in the window that asks.
    public static func onPickUp(_ list: @escaping (AtlastWindow) -> [RecentChat]) {
        AppState.shared.pickUp = { list(AtlastWindow(existing: $0)) }
    }

    /// Shannon: whether to keep a picture of a page that loaded, and where it goes (a JPEG, 640 wide). Never asked
    /// about a private window's.
    public static func onPageToKeep(_ keep: @escaping (URL) -> ((Data) -> Void)?) { AppState.shared.keepPicture = keep }

    /// Shannon: opens a page a program in one of its chats asked for. False: it couldn't.
    public static func onOpenPage(_ open: @escaping (URL, ClaudeCaller) -> Bool) { AppState.shared.openPage = open }

    /// What Claudes are asking you in the browser, oldest first.
    public static var questions: [BrowserQuestion] { AppState.shared.sessions.compactMap(BrowserQuestion.init) }

    /// Whether a chat's Claude asks you something in the browser.
    public static func isAsking(chat: UUID) -> Bool {
        AppState.shared.sessions.contains { $0.question != nil && $0.chat?.id == chat }
    }

    /// The Claudes doing something in the browser right now.
    public static var work: [BrowserWork] {
        AppState.shared.sessions.compactMap { session in
            guard session.state == .working, session.question == nil, let tab = session.activeTab else { return nil }
            return BrowserWork(id: session.id, chat: session.chat?.id, title: session.title, doing: session.status, tab: tab.id)
        }
    }

    /// An AI has opened a page, in tabs of its own.
    public static var hasTabsOfAIs: Bool { AppState.shared.sessions.contains { $0.activeTab != nil } }

    /// Chrome is on this Mac, with at least one profile.
    public static var hasChrome: Bool { ChromeProfile.isHere }
    /// What's being brought over from Chrome right now: "Work, 1 of 3".
    public static var bringingOver: String? {
        let job = ChromeImportJob.shared
        guard job.phase == .running else { return nil }
        return (job.profile?.name ?? "it") + (job.total > 1 ? ", \(job.position) of \(job.total)" : "")
    }
    /// How many profiles were brought over from Chrome; and whether Safari's things were.
    public static var importedProfiles: Int { AppState.shared.profiles.filter { $0.chromeID != nil }.count }
    public static var broughtSafariOver: Bool { Atlast.defaults.bool(forKey: SafariImport.doneKey) }

    /// The user's tabs open now, to tell later which are new.
    public static var openTabs: Set<UUID> { Set(AppState.shared.profiles.flatMap(\.tabs).map(\.id)) }

    /// Closes the pages an AI's sign-in opened since: their job is done.
    public static func closeSignInTabs(notIn before: Set<UUID>) {
        for profile in AppState.shared.profiles {
            for tab in profile.tabs where !before.contains(tab.id) && isSignInPage(tab.url) { primary?.close(tab, in: profile, keep: false) }
        }
    }

    /// A view that belongs to the browser's half: the page or the address.
    public static func isPage(_ view: NSView) -> Bool { view is WKWebView || view is WebContainer || view is FocusingTextField }

    /// A page that's under something else (a dialog, a place) doesn't hear of the pointer: it would change its shape,
    /// and light up links you can't see.
    public static func pointer(at location: NSPoint, over view: NSView?, in window: NSWindow) {
        for tab in AppState.shared.allTabs where tab.webView.window === window {
            let page = tab.webView
            let covered = view.map { !page.isDescendant(of: $0) && !$0.isDescendant(of: page) } ?? true
            let ignore = covered && page.bounds.contains(page.convert(location, from: nil))
            if ignore != tab.leavesPointer { tab.leavesPointer = ignore; page.setPrivate("ignoresMouseMoveEvents", ignore) }
        }
    }

    static func isSignInPage(_ url: URL?) -> Bool {
        guard let url, let host = url.host() else { return false }
        // Where each one's app waits for the answer, on this Mac.
        if host == "localhost" || host == "127.0.0.1" { return ["/stand-in", "/callback", "/auth/callback", "/success"].contains(url.path()) }
        if ["auth.openai.com", "accounts.x.ai", "auth.x.ai"].contains(host) { return true }
        return AdBlocking.covers(["claude.ai", "claude.com", "anthropic.com"], host) && url.path().contains("/oauth/")
    }

    /// How Atlast opens its settings ("Manage…" under a password box): Shannon shows its own panel.
    public static func onOpenSettings(_ open: @escaping (_ pane: String) -> Void) { AppState.shared.openSettings = open }

    /// Saves every profile's tabs; call when the app quits.
    /// The processes of the AIs' pages nobody is looking at. Not one that also runs a page on show.
    public static var unseenPagesOfAIs: Set<pid_t> {
        let app = AppState.shared
        let (unseen, shown) = (app.sessions.flatMap(\.tabs).map(\.webView), app.openBrowsers.compactMap { $0.currentTab?.webView })
        return Set(unseen.filter(Offscreen.isParked).map(\.webProcess)).subtracting(shown.filter { !Offscreen.isParked($0) }.map(\.webProcess)).filter { $0 > 1 }
    }

    public static func willTerminate() {
        MediaResume.flush()
        primary?.backUpSession()
        AppState.shared.history.flush()
        AppState.shared.terminating = true
    }

    /// Makes sign-ins outlast the app: wait for it (within reason) after `willTerminate`, before the app goes.
    public static func keepSignIns() async {
        guard primary != nil else { return }
        await SignIns.keep()
    }

    /// The window's own shortcuts come before the page, as in Chrome: a page that takes ⌘R or ⌘T for itself
    /// would otherwise leave them doing nothing. ⌘K stays the page's while you type in one that has it.
    private static func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { isBrowserShortcut(event) && NSApp.mainMenu?.performKeyEquivalent(with: event) == true } ? nil : event
        }
    }

    private static func isBrowserShortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command || flags == [.command, .shift],
              let key = event.charactersIgnoringModifiers?.lowercased(), key.count == 1 else { return false }
        let reserved = flags == .command ? "twnrljy\\123456789" : "tr"
        guard reserved.contains(key) else { return false }
        var view = NSApp.keyWindow?.firstResponder as? NSView
        while let current = view {
            if current is WKWebView { return true }
            view = current.superview
        }
        return false
    }
}

/// Atlast inside one Shannon window.
@MainActor
public final class AtlastWindow {
    let browser: Browser

    init(browser: Browser) {
        self.browser = browser
        browser.claimed = true
    }

    /// The same window's, seen from inside the browser.
    init(existing browser: Browser) { self.browser = browser }

    /// Whether two are the same window's.
    public func isSame(as other: AtlastWindow) -> Bool { browser === other.browser }

    /// Whether this window shows the tab a Claude works in.
    public func isWatching(_ work: BrowserWork) -> Bool { browser.focusedClaudeTabID == work.tab }

    public func watch(_ work: BrowserWork) { watch(tab: work.tab) }
    public func showPage(of question: BrowserQuestion, at index: Int = 0) {
        guard question.pages.indices.contains(index) else { return }
        question.hold(question.pages[index].id)
        watch(tab: question.pages[index].id)
    }
    /// Whether the page on show is one it's about.
    public func isShowing(_ question: BrowserQuestion) -> Bool {
        guard browser.seen == nil, let id = browser.focusedClaudeTabID ?? browser.currentProfile.selectedTab?.id else { return false }
        return question.pages.contains { $0.id == id }
    }
    /// The page on show is one of an AI's own tabs: you can make it yours, or go back to your page.
    public var watchesAITab: Bool { browser.focusedClaudeTab != nil }
    public func takeOverWatched() { if let tab = browser.focusedClaudeTab { browser.takeOver(tab) } }
    public func backToYourPage() { browser.focusedClaudeTabID = nil }
    /// Whether that profile is the one this window is in.
    public func isIn(profile id: String) -> Bool { browser.currentProfile.home.id == id }
    private func watch(tab id: UUID) {
        if let tab = browser.sessions.lazy.flatMap(\.tabs).first(where: { $0.id == id }) { return browser.focusClaudeTab(tab) }
        showTab(id)
    }

    /// One of your tabs, by id, in whichever profile holds it.
    public func showTab(_ id: UUID) {
        guard let tab = browser.profile(holding: id)?.tabs.first(where: { $0.id == id }) else { return }
        browser.reveal(tab)
    }

    /// A page a chat opened while you were elsewhere: in its profile, out of your way (in the window showing
    /// that profile if there is one, else among that profile's tabs for later). Returns the tab.
    public func openAside(_ url: URL, for opener: PageOpener, profile id: String?) -> UUID? {
        let profile = AppState.shared.profiles.first { $0.id == id } ?? browser.currentProfile.home
        let other = browser.currentProfile.home === profile ? browser : browser.window(showing: profile)
        let tab = (other ?? browser).newTab(url: url, in: other?.currentProfile ?? profile, select: false)
        tab.opener = opener
        return tab.id
    }

    /// Called when the user picks a tab to look at (a click in the tab strip, a new tab, Claude's tab),
    /// so Shannon can bring the page forward.
    /// The window went to another profile, or to other tabs of it (`savedProfile`), to open there next time.
    public var onProfileChange: (() -> Void)? {
        get { browser.onProfileChange }
        set { browser.onProfileChange = newValue }
    }

    /// What `makeWindow` takes to come back to this window's profile and tabs; nil in private browsing.
    public var savedProfile: (profile: String, tabs: String?)? {
        let tabs = browser.currentProfile
        return tabs.isPrivate ? nil : (tabs.home.id, tabs.owner == nil ? nil : tabs.id)
    }

    /// Whether the window has nothing but its web tabs: it goes with its last one, and dragging its only one
    /// moves the window.
    public var holdsOnlyTabs: (() -> Bool)? {
        get { browser.holdsOnlyTabs }
        set { browser.holdsOnlyTabs = newValue }
    }

    /// Its last web tab is gone (closed, or dragged to another window). Returns whether the window goes too.
    public var onTabsGone: (() -> Bool)? {
        get { browser.onTabsGone }
        set { browser.onTabsGone = newValue }
    }

    /// The window has web tabs open.
    public var hasTabs: Bool { !browser.currentProfile.tabs.isEmpty }

    public var onShowPage: (() -> Void)? {
        get { browser.onShowPage }
        set { browser.onShowPage = newValue }
    }

    /// The window it's in, once it's on screen.
    public func attach(to window: NSWindow) {
        browser.window = window
        for tab in browser.currentProfile.tabs { tab.delegate?.home = browser }
    }

    /// The window closed: its tabs go where they go. Its views can still be drawn for a moment (`gone`).
    public func detach() {
        isClosed = true
        browser.closing = true
        browser.windowClosed()
    }
    public private(set) var isClosed = false

    /// The closed window's views are gone, too.
    public func gone() { browser.closing = false }

    // MARK: Views

    /// The row of tabs, and Claude's after them.
    public func tabs(_ look: TabLook) -> some View { TabStrip(look: look).environment(browser) }
    /// Back, forward, reload, the address and what belongs by it.
    public func addressBar(_ look: TabLook) -> some View { AddressBar(look: look).environment(browser) }
    /// While you're in private browsing: that you are, by the views.
    public var privateLabel: some View { PrivateLabel().environment(browser) }
    /// The browser folded away, while no page shows: how many tabs it has (a click shows them), Claude's, what's
    /// playing, and a file coming in. `tabs`: whether they aren't on show anyway.
    public func folded(tabs: Bool, open: @escaping () -> Void) -> some View { FoldedBrowser(tabs: tabs, open: open).environment(browser) }
    /// What sits on the page over the message field: that it's one of Claude's tabs, or a chat opened it.
    public var pagePill: some View { PagePill().environment(browser) }
    public var showsPagePill: Bool { PagePill.shows(in: browser) }
    /// Whether a point (from the window's top left) is on a row of tabs that can be dragged: the window
    /// must hold still for that drag, even where the row sits in its title bar.
    public func tabRowContains(_ point: CGPoint) -> Bool {
        browser.tabRows.values.contains { $0.frame.insetBy(dx: -2, dy: -2).contains(point) }
    }
    /// What a press there is on, for a window that isn't in front (TabPress). `view`: what it landed on.
    public func tabPress(at point: CGPoint, on view: NSView) -> TabPress? { browser.press(at: point, on: view) }
    /// The page, each of its corners this round, and carried on past its frame by `reach`, under the sidebar and the
    /// right panel (Safari-like). `foot`: how much of its bottom something floats over.
    public func page(corners: RectangleCornerRadii = .init(), reach: EdgeInsets = .init(), foot: CGFloat = 0) -> some View {
        AtlastPage(browser: browser, corners: corners, reach: reach, foot: foot)
    }
    /// What opens over the window whatever it shows: the Library, and the forms for profiles, groups and
    /// bringing profiles over from Chrome.
    public var layers: some View { BrowserLayers().environment(browser) }

    // MARK: What Shannon's menus and chat need

    /// Whether the page shown is one of Claude's tabs, or all of a chat's.
    public var showingClaudeTab: Bool { browser.focusedClaudeTabID != nil || browser.seen != nil }
    /// All of a chat's tabs are on show: their number, and what that chat does.
    public var wall: (count: Int, ring: VoiceRing.Mode)? {
        browser.seen.flatMap { id in browser.sessions.first { $0.id == id } }.map { (browser.claudeTabs(of: $0).count, $0.ring) }
    }
    /// The chat Claude's tab you watch belongs to: what it does there.
    public var watchedRing: VoiceRing.Mode? { browser.focusedClaudeTab.flatMap(browser.session(owning:))?.ring }
    /// In a chat: the tabs its Claude uses, and seeing them all. Nothing without one.
    public func claudeTabsCard(chat: UUID, scale: CGFloat) -> some View { ClaudeTabsCard(chat: chat, scale: scale).environment(browser) }
    /// That card shows.
    public func usesTabs(chat: UUID) -> Bool { browser.claudeGroup(ofChat: chat) != nil }
    /// The site of the page on show.
    @ViewBuilder public func siteIcon(_ size: CGFloat = 16) -> some View {
        Favicon(url: address, title: title ?? "").scaleEffect(size / 16).frame(width: size, height: size).environment(\.interfaceScale, 1)
    }
    /// The address of the page shown, if any.
    public var address: URL? { browser.navTab?.address }
    public var title: String? { browser.navTab?.displayTitle }

    public func newTab() { browser.newTab() }
    /// ⌥⌘N: a private tab, in this window.
    public func newPrivateTab() { browser.newPrivateTab() }
    /// The window is in private browsing.
    public var isPrivate: Bool { browser.currentProfile.isPrivate }
    public func closeTab() { browser.closeCurrentTab() }
    public func reopenClosedTab() { browser.reopenClosedTab() }
    public func focusAddress() { browser.focusAddress() }
    /// The keyboard to the page itself.
    public func focusPage() { if let page = browser.currentTab?.webView, page.window != nil { page.window?.makeFirstResponder(page) } }
    /// The page on show in this window, if it's in the window.
    public var shownPage: NSView? {
        guard let page = browser.currentTab?.webView, page.window != nil, !page.isHiddenOrHasHiddenAncestor else { return nil }
        return page
    }
    public func reload() { browser.reload() }
    /// The page's Web Inspector: shown or put away, picking an element on the page, or its console.
    public func inspect(_ part: WebInspector.Part) {
        guard let page = browser.currentTab?.webView else { return }
        WebInspector.show(part, for: page)
    }
    /// The room the page's docked Web Inspector takes on the right and at the bottom: what floats over the
    /// page (the message field) stays clear of it.
    public var inspectorRoom: EdgeInsets { browser.currentTab.map { WebInspector.room(for: $0.webView) } ?? .init() }
    #if DEBUG
    public func debugInspector(js: String? = nil) async -> String {
        guard let page = browser.currentTab?.webView else { return "no page" }
        return await WebInspector.debugState(of: page, js: js)
    }
    #endif
    #if DEBUG
    /// The page's own process, to end it as macOS does under memory pressure and see the page come back.
    public func debugStoreCheck() -> String {
        guard let page = browser.currentTab?.webView else { return "no page" }
        let store = page.configuration.websiteDataStore
        let itp = store.responds(to: NSSelectorFromString("_resourceLoadStatisticsEnabled")) ? "\(store.value(forKey: "resourceLoadStatisticsEnabled") ?? "?")" : "n/a"
        let quirks = page.configuration.preferences.responds(to: NSSelectorFromString("_needsSiteSpecificQuirks"))
            ? "\(page.configuration.preferences.value(forKey: "needsSiteSpecificQuirks") ?? "?")" : "n/a"
        return "tracking prevention \(itp), site fixes \(quirks)"
    }
    public func debugPagePID() -> String {
        (browser.currentTab?.webView.value(forKey: "_webProcessIdentifier") as? Int32).map(String.init) ?? "?"
    }
    #endif
    public func goBack() { browser.goBack() }
    public func goForward() { browser.goForward() }
    public func find() { browser.findVisible = true }
    public func printPage() { browser.printPage() }
    public func zoom(_ step: Double?) { browser.zoom(step) }
    public func selectTab(number: Int) { browser.selectTab(number: number) }
    public func selectAdjacentTab(_ offset: Int) { browser.selectAdjacentTab(offset) }
    /// Opens the Library on a list, or closes it if it shows that one.
    public func showLibrary(_ list: LibraryList) { browser.library = browser.library == list ? nil : list }
    public func hideLibrary() { browser.library = nil }
    public func toggleDevices() { browser.toggleDevices() }
    /// The sheet that brings profiles over from Chrome.
    public func importFromChrome() { browser.importRequest = ImportRequest() }
    /// Safari's bookmarks, history and passwords, from the file Safari exports, into the profile on screen.
    public func importFromSafari() { Task { await SafariImport.run(into: browser.currentProfile, browser: browser) } }
    public func showClaudeTab() { browser.showClaudeTab() }
    public func open(_ url: URL) { browser.newTab(url: url) }
    public static func isAddress(_ text: String) -> Bool { Atlast.isAddress(text) }
    /// Searches the web (or goes to the address) in a new tab.
    public func search(_ text: String) { if let url = Atlast.url(from: text) { browser.newTab(url: url) } }
    /// Opens a page for a chat, in the profile its project browses as: the page says which chat, and how
    /// to get back.
    public func open(_ url: URL, for opener: PageOpener?, profile id: String?) {
        guard let profile = AppState.shared.profiles.first(where: { $0.id == id }), browser.currentProfile.home !== profile else {
            _ = browser.openPage(url, for: opener)
            return
        }
        if Browser.ownWindows { _ = browser.go(to: profile).openPage(url, for: opener); return }
        browser.switchProfile(profile, remember: false)
        _ = browser.openPage(url, for: opener)
    }
    public var profileID: String { browser.currentProfileID }
    /// The profile this window is in; for a window of its own, the profile it came from.
    public var homeProfileID: String { browser.currentProfile.home.id }
    /// That profile's name and picture, to say which one something is in.
    public var homeProfileName: String { browser.currentProfile.home.name }
    public func homeProfileBadge(_ size: CGFloat) -> some View { browser.currentProfile.home.badge(size) }

    // MARK: A page kept beside a chat

    /// The page on screen is still loading.
    public var pageLoading: Bool { browser.navTab?.isLoading ?? false }

    /// The web tab shown now, and its address: they change together when you pick another tab.
    public var shownTab: (id: UUID, address: URL?)? {
        guard browser.focusedClaudeTab == nil, browser.seen == nil, let tab = browser.currentProfile.selectedTab else { return nil }
        return (tab.id, tab.address)
    }

    /// Two addresses for the same page: the same site and path; the query and the anchor don't matter.
    public static func samePage(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b else { return false }
        func trim(_ path: String) -> String { path.hasSuffix("/") ? String(path.dropLast()) : path }
        // A file on this Mac (a page Claude made): the same file.
        if a.isFileURL || b.isFileURL { return a.isFileURL && b.isFileURL && trim(a.standardizedFileURL.path) == trim(b.standardizedFileURL.path) }
        guard let hostA = a.host()?.lowercased(), let hostB = b.host()?.lowercased() else { return false }
        return hostA.withoutWWW == hostB.withoutWWW && trim(a.path()) == trim(b.path())
    }

    /// Puts the page in the browser's front tab: its tab if one is open in this profile, else a new one. The
    /// view stays as it is: shown beside the chat if the page shows, ready behind it if not.
    public func bringUp(_ url: URL) {
        let keep = browser.onShowPage
        browser.onShowPage = nil
        defer { browser.onShowPage = keep }
        if browser.focusedClaudeTabID != nil { browser.focusedClaudeTabID = nil }
        browser.seen = nil
        let profile = browser.currentProfile
        if let tab = profile.tabs.first(where: { Self.samePage($0.address, url) }) {
            if profile.selectedTabID != tab.id { browser.select(tab) }
        } else {
            browser.newTab(url: url)
        }
    }

    /// Reloads the page if it's the one shown: a chat about it just changed it.
    public func reloadIfShown(_ url: URL) {
        guard let tab = browser.currentProfile.selectedTab, browser.focusedClaudeTab == nil, Self.samePage(tab.address, url) else { return }
        tab.webView.reload()
    }
    /// Whether each profile has its own window (Settings, General): then no window leaves its profile by itself.
    public static var hasWindowPerProfile: Bool { Browser.ownWindows }

    /// A profile, or the tabs a window had in one (`profileID`): if those are gone, their profile.
    public func show(profile id: String) {
        let app = AppState.shared, home = id.components(separatedBy: Profile.spaceMark)[0]
        if let profile = app.spaces.first(where: { $0.id == id }) ?? app.profiles.first(where: { $0.id == home }) {
            browser.switchProfile(profile, remember: false)
        }
    }
    public var canReopenClosedTab: Bool { browser.canReopenClosedTab }

    /// This window's tabs, for search: yours, then Claude's in this profile.
    public var openPages: [OpenPage] {
        browser.currentProfile.tabs.compactMap { tab in
            tab.address.map { OpenPage(id: tab.id, title: tab.displayTitle, address: $0.absoluteString, chat: nil) }
        } + browser.claudeGroups.flatMap { session in
            browser.claudeTabs(of: session).map {
                OpenPage(id: $0.id, title: $0.displayTitle, address: $0.address?.absoluteString ?? "", chat: session.title)
            }
        }
    }

    public func show(page: OpenPage) {
        if page.chat == nil, let tab = browser.currentProfile.tabs.first(where: { $0.id == page.id }) { browser.select(tab) }
        else if let tab = browser.sessions.lazy.flatMap(\.tabs).first(where: { $0.id == page.id }) { browser.focusClaudeTab(tab) }
    }

    /// Pages you've been to or kept that match, most recent first, without those already open.
    public func places(matching text: String, limit: Int = 5) -> [OpenPage] {
        let profile = browser.currentProfile.home, needle = text.lowercased()
        var seen = Set(openPages.map(\.address)), out: [OpenPage] = []
        func add(_ title: String, _ address: String) {
            guard out.count < limit, seen.insert(address).inserted else { return }
            out.append(OpenPage(id: UUID(), title: title.isEmpty ? LibraryView.host(address) : title, address: address, chat: nil))
        }
        for link in profile.bookmarks.flatMap(\.links) where link.title.lowercased().contains(needle) || (link.url ?? "").lowercased().contains(needle) {
            add(link.title, link.url ?? "")
        }
        for visit in browser.history.search(text, profile: profile.id).prefix(40) { add(visit.title, visit.url) }
        return out
    }

    #if DEBUG
    /// For Shannon's debug channel: where a web tab is on the screen, for a test to press on it.
    public func debugTab(_ index: Int) -> CGPoint? {
        let tabs = browser.currentProfile.tabs
        guard tabs.indices.contains(index), let window = browser.window else { return nil }
        let kind: TabRowPlace.Kind = tabs[index].pinned ? .pins : .tabs
        guard let row = browser.tabRows[kind], let slot = browser.index(of: .tab(tabs[index]), in: kind) else { return nil }
        let id = "t-\(tabs[index].id)", at = row.origin(slot, of: id), size = row.size(of: id)
        return CGPoint(x: window.frame.minX + at.x + min(size.width * 0.4, 30), y: window.frame.maxY - at.y - size.height / 2)
    }
    /// Where the label of a group is on the screen.
    public func debugGroup(_ index: Int) -> CGPoint? {
        guard let window = browser.window, let row = browser.tabRows[.tabs] else { return nil }
        let labels = row.ids.indices.filter { row.ids[$0].hasPrefix("g-") }
        guard labels.indices.contains(index) else { return nil }
        let id = row.ids[labels[index]], at = row.origin(labels[index], of: id), size = row.size(of: id)
        return CGPoint(x: window.frame.minX + at.x + size.width / 2, y: window.frame.maxY - at.y - size.height / 2)
    }
    /// Tabs `from` through `to` in a group of that name.
    public func debugMakeGroup(_ name: String, _ from: Int, _ to: Int) {
        let tabs = Array(browser.currentProfile.tabs[from...to])
        let group = browser.createGroup(name: name, color: TabGroup.Palette.all[browser.currentProfile.groups.count % 9], with: tabs[0])
        tabs.dropFirst().forEach { browser.add($0, to: group.id) }
    }
    public func debugFold(_ name: String) { if let group = browser.currentProfile.groups.first(where: { $0.name == name }) { browser.toggleCollapsed(group.id) } }
    /// The row as it's drawn: "[Work 2] a b".
    public var debugRow: String {
        browser.topItems(browser.currentProfile).map {
            switch $0 {
            case .label(let group, let count): "[\(group.name)\(group.collapsed ? " folded" : "") \(count)]"
            case .tab(let tab): (tab.groupID == nil ? "" : "·") + (tab.address?.lastPathComponent ?? "blank")
            }
        }.joined(separator: " ")
    }
    /// As typed in the address field.
    public func debugGo(_ address: String) { browser.go(address) }
    /// "Move Tab to New Window".
    public func debugMoveToNewWindow(_ n: Int) { if browser.currentProfile.tabs.indices.contains(n) { browser.moveToNewWindow(browser.currentProfile.tabs[n]) } }
    /// The same menu's "Move Tab to Other Window".
    public func debugMoveToOtherWindow(_ n: Int) { if browser.currentProfile.tabs.indices.contains(n), let other = browser.otherWindows.first { browser.moveToWindow(browser.currentProfile.tabs[n], other) } }
    /// The row's band on the screen.
    public var debugBand: CGRect? { browser.tabBand }
    /// Its tabs, what's drawn of a drag, and the page it shows.
    public var debugTabs: String {
        let tabs = browser.currentProfile
        let page = browser.currentTab?.webView
        return "\(tabs.id) [\(tabs.tabs.map { "\($0.pinned ? "*" : "")\($0.address?.absoluteString ?? "blank")" }.joined(separator: " "))]"
            + " on \(tabs.selectedTab?.address?.absoluteString ?? "-")"
            + " drag \(browser.tabDrag.map { "\($0.phase) \($0.to.map(String.init) ?? "out")" } ?? "-")"
            + " page \(page == nil ? "none" : page?.window === browser.window ? "here" : "elsewhere")"
            + " parked \(browser.parked.count)"
    }
    /// Sets no window is on, the drag under way, and its picture.
    public static var debugTabsElsewhere: String {
        let app = AppState.shared
        let left = (app.profiles + app.spaces).filter { app.window(on: $0) == nil && !$0.tabs.isEmpty }
        return "elsewhere \(left.map { "\($0.id) \($0.tabs.count)" }) spaces \(app.spaces.count)"
            + " pull \(TabPull.current == nil ? "-" : "on") picture \(TabPicturePanel.shared.window == nil ? "-" : "on") private \(app.privateProfile?.tabs.count ?? 0)"
    }
    /// The pointer as a test puts it, on the screen; nil: the real one.
    public static var debugPointer: CGPoint? {
        get { TabPull.debugPointer }
        set { TabPull.debugPointer = newValue }
    }
    #endif

    /// For Shannon's debug channel: the page as WebKit draws it, saved as a PNG.
    public func snapshotPage(to path: String) {
        browser.currentTab?.webView.takeSnapshot(with: nil) { image, _ in
            guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }

    private var hitAtCentre: String {
        guard let view = browser.currentTab?.webView, let window = view.window, let content = window.contentView else { return "-" }
        let centre = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        guard let hit = content.superview?.hitTest(centre) ?? content.hitTest(centre) else { return "nothing" }
        var chain: [String] = []
        var v: NSView? = hit
        while let current = v, chain.count < 6 { chain.append(String(describing: type(of: current))); v = current.superview }
        return chain.joined(separator: " < ")
    }

    /// For Shannon's debug channel: what the page is doing.
    /// Runs a script in the shown tab, as a click would (with a user gesture), for the debug channel.
    public func debugEval(_ script: String) { browser.currentTab?.webView.evaluateJavaScript(script) }

    /// Runs a script in the shown page and writes what it returns.
    public func debugEval(_ script: String, to path: String) {
        browser.currentTab?.webView.evaluateJavaScript(script) { value, error in
            try? String(describing: value ?? error ?? "nil").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    /// Answers the shown page's microphone or camera question, as its card's buttons do.
    public func debugSiteAccess(_ yes: Bool) {
        if let page = browser.currentTab?.webView { SiteAccess.shared.answer(yes, on: page) }
    }

    /// Puts a card on the shown page as if it had asked: for the microphone (which macOS asks about first), or a passkey.
    public func debugAsk(_ what: String) {
        guard let page = browser.currentTab?.webView, let url = page.url else { return }
        if what == "passkey" { return PasskeyNotice.shared.debugAsk(page) }
        SiteAccess.shared.request(what == "camera" ? .camera : .microphone, site: SiteAccess.site(url), on: page, profile: browser.currentProfile.home.id) { _ in }
    }

    /// Goes to the nth tab, as a click on it does.
    public func debugSelect(_ index: Int) {
        let tabs = browser.currentProfile.tabs
        let n = index < 0 ? tabs.count + index : index
        if tabs.indices.contains(n) { browser.select(tabs[n]) }
    }

    /// The offer to keep a card: `keep` (with a date, when it asks for one), `never`, `dismiss`, or what's offered and saved.
    public func debugCards(_ what: String, _ more: String) {
        let saver = CardSaver.shared, offer = saver.offers(in: browser).first
        switch what {
        case "keep":
            if !more.isEmpty { offer?.typedEnds = more }
            offer.map(saver.keep)
        case "never": offer.map(saver.never)
        case "dismiss": offer.map(saver.dismiss)
        case "forget": CardSaver.setNever([], profile: browser.currentProfile.home.id); try? CardVault.save([], profile: browser.currentProfile.home.id)
        default:
            let profile = browser.currentProfile.home.id
            let offers = saver.offers(in: browser).map { "offer \($0.known == nil ? "new" : "update") \($0.title) \($0.ends.map { "\($0.month)/\($0.year)" } ?? "asks the date") name=\($0.name) on \($0.host) for \($0.profileName)" }
            let saved = CardVault.load(profile: profile).map { "saved •••• \($0.number.suffix(4)) \($0.month)/\($0.year) \($0.name)" }
            try? (["offers \(offers.count), saved \(saved.count), never \(CardSaver.never(profile: profile))"] + offers + saved).joined(separator: "\n").write(toFile: what, atomically: true, encoding: .utf8)
        }
    }

    /// Where the keyboard is: the shown page (and the element in it), the address bar, or elsewhere.
    /// What the menu under a field offers now (debug: `autofillMenu`): its rows, and whether it's up.
    public func debugAutofill(to path: String) {
        if path.hasSuffix(".png") { try? Autofill.shared.menuPicture?.write(to: URL(filePath: path)); return }
        let rows = Autofill.shared.options.map { option -> String in
            switch option {
            case .entry(let e): "entry \(e.value) · \(e.site ?? "Chrome")"
            default: "\(option)"
            }
        }
        try? (["visible \(Autofill.shared.menuVisible) \(Autofill.shared.menuPlace)"] + rows).joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    public func debugFocus(to path: String) {
        let page = browser.currentTab?.webView
        let responder = page?.window?.firstResponder
        let inPage = (responder as? NSView).map { $0 === page || ($0.isDescendant(of: page ?? NSView())) } ?? false
        let head = "tab \(browser.currentTab?.displayTitle ?? "-") keyboard \(inPage ? "page" : responder.map { String(describing: type(of: $0)) } ?? "nil")"
        guard let page else { try? head.write(toFile: path, atomically: true, encoding: .utf8); return }
        page.evaluateJavaScript("(document.activeElement && (document.activeElement.id || document.activeElement.tagName)) + ' hasFocus ' + document.hasFocus()") { value, _ in
            try? (head + " element " + String(describing: value ?? "-")).write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    public var debugState: String {
        let tab = browser.currentTab
        let view = tab?.webView
        return [
            "tab: \(tab?.displayTitle ?? "none") url: \(tab?.address?.absoluteString ?? "-") loading: \(tab?.isLoading ?? false)",
            "webView window: \(view?.window.map { String(describing: type(of: $0)) } ?? "nil") frame: \(view.map { NSStringFromRect($0.frame) } ?? "-")",
            "superview: \(view?.superview.map { String(describing: type(of: $0)) } ?? "nil") hidden: \(view?.isHidden ?? false)",
            "hit at centre: \(hitAtCentre)",
            "window visible on screen: \(view?.window?.occlusionState.contains(.visible) ?? false)",
            "sound: \(tab?.playingSound ?? false) muted: \(tab?.muted ?? false) media: \(tab.map { "\($0.media)" } ?? "-") tabs with media: \(browser.mediaTabs.count)",
        ].joined(separator: "\n")
    }

    #if DEBUG
    /// Page-load benchmark (AtlastBench): sites one per line, a WebKit block list (JSON) or nil.
    public static func debugBench(sites: [URL], rounds: Int, blockList: String?, output: URL, compareOnly: Bool = false) {
        AtlastBench.run(sites: sites, rounds: rounds, blockList: blockList, output: output,
                        variants: compareOnly ? [.plain, .blocked] : AtlastBench.Variant.allCases)
    }
    #endif

    #if DEBUG
    /// A new tab, the address typed (loading ahead or not) for `typing` seconds, then Return: how long until
    /// the page is in, written to `output`.
    public func debugAhead(_ text: String, ahead: Bool, typing: Double, output: URL) {
        Task { @MainActor in
            _ = browser.newTab()
            if ahead { browser.preview(text) }
            try? await Task.sleep(for: .seconds(typing))
            let start = Date()
            browser.go(text)
            let tab = browser.currentProfile.selectedTab
            while let tab, tab.isLoading || tab.url == nil, Date().timeIntervalSince(start) < 20 {
                try? await Task.sleep(for: .milliseconds(5))
            }
            try? String(format: "%.0f", Date().timeIntervalSince(start) * 1000).write(to: output, atomically: true, encoding: .utf8)
        }
    }
    #endif

    /// mute, pause or play the current tab's media, as its speaker and the toolbar's player do.
    public func debugMedia(_ action: String) {
        guard let tab = browser.currentTab else { return }
        switch action {
        case "mute": tab.toggleMuted()
        case "pause": tab.pauseMedia()
        case "play": tab.playMedia()
        default: break
        }
    }
}

/// A page that's open, or one to go to.
public struct OpenPage: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let address: String
    /// The chat whose tab it is, if it's Claude's.
    public let chat: String?
    public var host: String { LibraryView.host(address) }
}

/// A site's icon, for a page.
public struct PageIcon: View {
    let page: OpenPage
    public init(_ page: OpenPage) { self.page = page }
    public var body: some View { Favicon(url: URL(string: page.address), title: page.title) }
}

/// The browser while no page shows.
struct FoldedBrowser: View {
    let tabs: Bool
    let open: () -> Void
    @Environment(Browser.self) private var browser

    var body: some View {
        HStack(spacing: 6) {
            if tabs {
                let count = browser.currentProfile.tabs.count, secret = browser.currentProfile.isPrivate
                Button(action: open) {
                    HStack(spacing: 8) {
                        if secret { VoiceRing(mode: .secret).frame(width: 14, height: 14) } else { Image(systemName: "globe").font(.system(size: 14, weight: .medium)) }
                        Text(count == 0 ? "Open the web" : "\(count) \(secret ? "private" : "web") tab\(count == 1 ? "" : "s")")
                    }
                }
                .buttonStyle(LookButtonStyle(.quiet))
                .help("Show them beside the chat")
                ClaudeGroups()
            }
            MediaButton()
            DownloadsButton(onlyWhenBusy: true)
        }
        .fixedSize()
    }
}

/// The page itself, and tab dragging.
struct AtlastPage: View {
    let browser: Browser
    var corners = RectangleCornerRadii()
    var reach = EdgeInsets()
    var foot: CGFloat = 0

    var body: some View {
        BrowserPage()
            .environment(browser)
            .environment(\.atlastPageCorners, corners)
            .environment(\.atlastPageReach, reach)
            .environment(\.atlastPageFoot, foot)
    }
}

/// Over the window: one thing at a time, on a dimmed window, closed by esc or a click beside it.
struct BrowserLayers: View {
    @Environment(Browser.self) private var browser

    var body: some View {
        let open = browser.library != nil || browser.profileEditor != nil || browser.groupEditor != nil || browser.importRequest != nil
        ZStack {
            if open {
                Color.look(Look.dim).contentShape(.rect).onTapGesture { close() }
                    .accessibilityHidden(true)
                    .background(EscapeKey { close() })
                Group {
                    if let request = browser.importRequest { ChromeImportSheet(request: request) { browser.importRequest = nil }.id(request.id) }
                    else if let request = browser.profileEditor { ProfileEditorSheet(request: request) { browser.profileEditor = nil }.id(request.id) }
                    else if let request = browser.groupEditor { GroupEditorSheet(request: request) { browser.groupEditor = nil }.id(request.id) }
                    else if let list = browser.library {
                        LibraryView(list: list).frame(maxWidth: 780, maxHeight: 600).padding(24)
                    }
                }
                .transition(.scale(scale: 0.98).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.snappy(duration: 0.18), value: open)
        .overlay { DragGhostLayer() }
        .allowsHitTesting(open)
        .ignoresSafeArea()
    }

    /// What you picked to bring over isn't something to lose to a stray click.
    private func close() {
        if browser.importRequest != nil { return }
        browser.library = nil
        browser.profileEditor = nil
        browser.groupEditor = nil
    }
}

/// Esc while it's on screen.
public struct EscapeKey: NSViewRepresentable {
    let action: () -> Void
    public init(_ action: @escaping () -> Void) { self.action = action }
    public func makeNSView(context: Context) -> NSView { Catcher() }
    public func updateNSView(_ view: NSView, context: Context) { (view as? Catcher)?.action = action }

    private final class Catcher: NSView {
        var action: () -> Void = {}
        private var monitor: Any?
        /// What had the keyboard before this came up, with a field of its own: it's back there afterwards,
        /// instead of nowhere.
        private weak var before: NSView?

        override func viewWillMove(toWindow new: NSWindow?) {
            super.viewWillMove(toWindow: new)
            if let new {
                let now = new.firstResponder
                // A field types through the window's shared editor: it's the field to go back to.
                before = (now as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : $0 } ?? now as? NSView
            } else if let window {
                DispatchQueue.main.async { [weak window, weak before] in
                    guard let window else { return }
                    func lost() -> Bool { let now = window.firstResponder; return now == nil || now === window || (now as? NSView)?.window == nil }
                    guard lost() else { return }
                    if let before, before.window === window, !before.isHiddenOrHasHiddenAncestor { window.makeFirstResponder(before) }
                    // Gone, or it wouldn't take it: the app puts it where you are.
                    if lost() { NotificationCenter.default.post(name: AtlastHost.keyboardLost, object: window) }
                }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let code = event.keyCode, number = event.windowNumber
                return MainActor.assumeIsolated {
                    guard let self, code == 53, number == self.window?.windowNumber, Dialogs.shared.current(in: self.window) == nil else { return false }
                    self.action()
                    return true
                } ? nil : event
            }
        }
        isolated deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}
