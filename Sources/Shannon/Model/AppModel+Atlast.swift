import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// The browser in each window, and what the window shows: the chat, a page, or both (WindowStage).
extension AppModel {
    func atlast(_ windowID: UUID) -> AtlastWindow {
        // A closed window's stays its own until its views are gone, so drawing them once more doesn't make another.
        // Reopened (⌘⇧T) before that, the window gets a new one.
        if let existing = atlastWindows[windowID], !existing.isClosed || window(windowID) == nil { return existing }
        let made = AtlastHost.makeWindow(profileID: window(windowID)?.browserProfile, tabs: window(windowID)?.browserTabs)
        made.onShowPage = { [weak self] in
            // A web tab you picked comes up from under the changes.
            self?.closeReview(in: windowID)
            self?.showPage(in: windowID)
        }
        made.onProfileChange = { [weak self] in self?.keepProfile(of: windowID) }
        made.holdsOnlyTabs = { [weak self] in self?.window(windowID)?.isEmpty == true }
        made.onTabsGone = { [weak self] in self?.closeIfNothingLeft(windowID) ?? false }
        // What it's in once it's set up is what it comes back in. Read then, not now: this can be asked for while
        // the window is being drawn, and a window opened for a profile is switched to it right after it's made.
        DispatchQueue.main.async { [weak self] in self?.keepProfile(of: windowID) }
        atlastWindows[windowID] = made
        return made
    }

    /// The window's profile, and which tabs of it, as it opens next time.
    private func keepProfile(of windowID: UUID) {
        guard let now = atlastWindows[windowID]?.savedProfile, let saved = window(windowID),
              saved.browserProfile != now.profile || saved.browserTabs != now.tabs else { return }
        update(windowID) { $0.browserProfile = now.profile; $0.browserTabs = now.tabs }
    }

    /// A window's last web tab is gone, and it has no session either: it goes, as in Chrome, unless it's the only
    /// window. Returns whether it does.
    private func closeIfNothingLeft(_ windowID: UUID) -> Bool {
        guard window(windowID)?.isEmpty == true, layout.windows.count > 1 else { return false }
        // Not from inside the click or the drop that did it.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window(windowID)?.isEmpty == true, self.atlastWindows[windowID]?.hasTabs != true else { return }
            self.closeIfEmptied(windowID)
        }
        return true
    }

    /// Until it changes, the view the window had when Shannon last closed.
    func stage(_ windowID: UUID) -> WindowStage {
        stages[windowID] ?? WindowStage(window(windowID)?.view.flatMap(WindowStage.View.init(rawValue:)) ?? .chat)
    }

    /// The window's name in the Dock, Mission Control and the Window menu: its profile, then what you have in front of
    /// you there, the chat or the page.
    func windowName(_ windowID: UUID) -> String {
        let stage = stage(windowID), web = atlast(windowID)
        let shown: String
        if let place = stage.place {
            shown = place.title
        } else if !stage.onPage, let tab = window(windowID)?.activeTab {
            shown = tab.displayTitle
        } else {
            shown = web.title ?? "New tab"
        }
        return "\(web.homeProfileName) — \(shown)"
    }

    /// Says a value again in a moment. Changed inside `withAnimation` from outside SwiftUI's own events (a timer, a menu,
    /// an AppKit view), SwiftUI can draw a view in the middle of the change, before the new value is in, and never look
    /// again: Stacked kept showing one card while the window was already on the other, and nothing could swap them.
    func again(_ value: @escaping (AppModel) -> Void) {
        DispatchQueue.main.async { [weak self] in if let self { value(self) } }
    }

    private func stage(_ windowID: UUID, _ change: (inout WindowStage) -> Void) {
        var stage = stage(windowID)
        let before = stage
        change(&stage)
        guard stage != before else { return }
        stages[windowID] = stage
        again { $0.stages[windowID] = $0.stages[windowID] }
        if window(windowID)?.view != stage.wanted.rawValue { update(windowID) { $0.view = stage.wanted.rawValue } }
        // The chat went behind the page: what you type goes to the page, not to a terminal you can't see.
        if !stage.showsChat, before.showsChat {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, !self.stage(windowID).showsChat, !self.pageHasKeyboard(in: windowID) else { return }
                self.atlast(windowID).focusPage()
            }
        }
        // The chat came into view: what it finished meanwhile is there to read.
        if stage.chatOnScreen, !before.chatOnScreen, let tab = window(windowID)?.activeTab { clearIndicators(tab.id, reason: "chat shown") }
        // A place covers the chat and the page: nothing under it keeps the keyboard. Out of it, the keyboard
        // goes back where you are.
        if stage.place != nil, before.place == nil {
            atlast(windowID).hideLibrary()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.stage(windowID).place != nil, let window = self.nsWindow(windowID) else { return }
                if !Self.isInPlace(window.firstResponder) { window.makeFirstResponder(nil) }
            }
        }
        // What the Library had open closes with it, or with a move to another place.
        if stage.place != before.place, viewing[windowID] != nil { closeViewer(in: windowID) }
        if stage.place != before.place, watching[windowID] != nil { stopWatching(in: windowID) }
        // A routine's dialog belongs to Scheduled.
        if stage.place != .scheduled, RoutineBook.shared.editing?.windowID == windowID { RoutineBook.shared.editing = nil }
        if stage.place == nil, before.place != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, self.stage(windowID).place == nil else { return }
                self.putKeyboardBack(in: windowID)
            }
        }
    }

    /// A field of the place itself (its search) may keep the keyboard; a terminal or page under it may not.
    private static func isInPlace(_ responder: NSResponder?) -> Bool {
        var view = responder as? NSView
        if let editor = view as? NSTextView, editor.isFieldEditor { view = editor.delegate as? NSView ?? editor }
        return view?.upward.contains { $0.identifier?.rawValue == PlaceKeys.identifier } == true
    }

    func place(of windowID: UUID) -> WindowStage.Place? { stage(windowID).place }

    /// Library, Videos, Design, Scheduled or Plugins, over the window.
    func go(to place: WindowStage.Place, in windowID: UUID) {
        stage(windowID) { $0.go(to: place) }
        switch place {
        case .library, .design, .scheduled: ClaudeLibrary.shared.refresh()
        case .videos: break // the page looks by itself, as long as it's there
        case .plugins: if !PluginShelf.shared.loadedOnce { PluginShelf.shared.load() }
        }
    }

    func leavePlace(in windowID: UUID) { stage(windowID) { $0.leavePlace() } }

    /// A design or page Claude made, inside the Library (or Design), not among the web tabs.
    func view(_ thing: MadeThing, in windowID: UUID) {
        if place(of: windowID) == nil { go(to: thing.kind == .design ? .design : .library, in: windowID) }
        viewing[windowID]?.page.close()
        viewing[windowID] = nil
        let browser = atlast(windowID)
        Task { @MainActor in
            let page = await EmbeddedPage.open(thing.url, in: browser)
            // Gone elsewhere meanwhile: not wanted any more.
            guard let place = self.place(of: windowID), place == .library || place == .design, self.viewing[windowID] == nil else { return page.close() }
            self.viewing[windowID] = Viewed(thing: thing, page: page)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { page.focus() }
        }
    }

    /// Back to the list.
    func closeViewer(in windowID: UUID) {
        viewing.removeValue(forKey: windowID)?.page.close()
        again { $0.viewing[windowID] = $0.viewing[windowID] }
        // The keyboard was on the page that went: back to the place itself.
        if let window = nsWindow(windowID), place(of: windowID) != nil { window.makeFirstResponder(nil) }
    }

    /// "Open in browser": the page as it is, into the web tabs.
    func moveViewerToTabs(in windowID: UUID) {
        guard let viewed = viewing.removeValue(forKey: windowID) else { return }
        viewed.page.moveToTabs()
    }

    /// A private window's first tab, where you browse.
    func openPrivate(in windowID: UUID) {
        showPage(in: windowID)
        atlast(windowID).newPrivateTab()
    }

    /// What a new tab offers to go back to: the chats that wait for you or work, then the ones you were in last.
    /// Not the one you're on.
    func chatsToPickUp(in windowID: UUID) -> [RecentChat] {
        let on = window(windowID)?.activeTabID
        let tabs = layout.windows.flatMap(\.tabs).filter { $0.id != on && status(ofTab: $0) != .none }
        let order = tabs.enumerated().sorted { a, b in
            let x = status(ofTab: a.element), y = status(ofTab: b.element)
            func rank(_ s: PaneStatus) -> Int { switch s { case .needsYou: 0; case .finished, .activity: 1; case .working: 2; case .background: 3; default: 4 } }
            if rank(x) != rank(y) { return rank(x) < rank(y) }
            let seenA = lastSeen[a.element.id] ?? .distantPast, seenB = lastSeen[b.element.id] ?? .distantPast
            return seenA == seenB ? a.offset < b.offset : seenA > seenB
        }
        return order.prefix(3).map { _, tab in
            let status = status(ofTab: tab)
            let ring: VoiceRing.Mode = switch status {
            case .needsYou: .needsYou
            case .finished, .activity: .done
            case .working: .working
            case .background: .background
            default: .quiet
            }
            return RecentChat(id: tab.id, title: tab.displayTitle, project: project(ofTab: tab)?.name, ring: ring, turning: status == .finished && hasBackgroundWork(pane: tab.focusedPaneID)) { [weak self] in
                guard let self else { return }
                if let home = self.windowID(containingTab: tab.id), home != windowID { self.windows?.focusWindow(for: home) }
                self.open(tab.id)
            }
        }
    }

    /// Back to a view saved before (Go back on a page a chat opened).
    func restore(_ saved: WindowStage, in windowID: UUID) {
        stage(windowID) { now in
            let width = now.narrow
            now = saved
            now.resize(width: width ? 0 : WindowStage.roomForTwo)
        }
    }

    /// You're typing on a page, in its address bar or another small field: only you move the keyboard from there.
    func pageHasKeyboard(in windowID: UUID) -> Bool {
        let view = nsWindow(windowID)?.firstResponder as? NSView
        if let editor = view as? NSTextView, editor.isFieldEditor { return true }
        return view?.upward.contains { AtlastHost.isPage($0) } == true
    }

    /// The keyboard where you are in a window: the page, or the chat's message field, or its terminal.
    func putKeyboardBack(in windowID: UUID) {
        guard let window = nsWindow(windowID), stage(windowID).place == nil else { return }
        if stage(windowID).onPage { return atlast(windowID).focusPage() }
        guard let pane = self.window(windowID)?.activeTab?.focusedPaneID, let terminal = sessions.existing(pane)?.view else { return }
        func field(in view: NSView) -> NSView? {
            if view is BlockCursorTextView, !view.isHiddenOrHasHiddenAncestor { return view }
            return view.subviews.lazy.compactMap(field).first
        }
        if isReading(pane), let content = window.contentView, let field = field(in: content) { window.makeFirstResponder(field) }
        else { window.makeFirstResponder(terminal) }
    }

    /// Stacked: per window, the edge of the card underneath (from the content's top left) and which card it is.
    /// Set by the stage as it's laid out; read as the pointer moves.
    func setStackEdge(_ edge: (rect: CGRect, side: WindowStage.Side)?, in windowID: UUID) {
        stackEdges[windowID] = edge
        if edge == nil { rest(nil, in: windowID) }
    }

    /// The pointer over a window, from its own tracking (SwiftUI's hovering lost track of it over the
    /// terminal and the page): resting a moment on the edge of the card underneath brings that card up.
    /// A pass on the way to the sidebar doesn't.
    func pointer(at point: CGPoint?, in windowID: UUID) {
        guard let edge = stackEdges[windowID], view(of: windowID) == .stack, let point, edge.rect.contains(point) else {
            return rest(nil, in: windowID)
        }
        rest(edge.side, in: windowID)
    }

    private func rest(_ side: WindowStage.Side?, in windowID: UUID) {
        guard stackResting[windowID]?.side != side else { return }
        stackResting[windowID]?.task.cancel()
        stackResting[windowID] = nil
        guard let side else { return }
        let task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.stackResting[windowID] = nil
            self.raiseCard(side, in: windowID)
        }
        stackResting[windowID] = (side, task)
    }

    /// Stacked: that card on top (the pointer resting on its edge, or a click there).
    func raiseCard(_ side: WindowStage.Side, in windowID: UUID) {
        guard view(of: windowID) == .stack else { return }
        use(side, in: windowID)
    }

    /// Stacked, what you type goes to the card on top: the keyboard in the one underneath moves up to it.
    /// Anywhere else (the address field, a place) it stays. (specs/Window.tla: KeysOnTheTopCard.)
    func keysToTopCard(in windowID: UUID) {
        guard view(of: windowID) == .stack, let window = nsWindow(windowID),
              let responder = window.firstResponder as? NSView, let side = TerminalWindow.side(of: responder),
              side != stage(windowID).side else { return }
        putKeyboardBack(in: windowID)
    }

    func view(of windowID: UUID) -> WindowStage.View { stage(windowID).view }
    func pick(_ view: WindowStage.View, in windowID: UUID) {
        let hadPage = stage(windowID).showsPage
        stage(windowID) { $0.pick(view) }
        // The page comes up for a chat kept with one: that one.
        if !hadPage, stage(windowID).showsPage, let chat = window(windowID)?.activeTab { followLink(ofChat: chat.id) }
    }
    /// ⌘\: back to the view before, as ⌘Tab does with apps.
    func flipView(in windowID: UUID) { stage(windowID) { $0.flip() } }
    func resized(_ windowID: UUID, width: Double) {
        let was = stage(windowID).narrow
        stage(windowID) { $0.resize(width: width) }
        let narrow = stage(windowID).narrow
        if narrow, !was { panelGivesWay(in: windowID) } else if !narrow { panelHasRoom(in: windowID) }
    }
    /// The half you clicked or typed in, where ⌘W, ⌘1…9 and zoom go.
    func use(_ side: WindowStage.Side, in windowID: UUID) {
        let before = stage(windowID).side
        if view(of: windowID) == .stack, before != side { DebugLog.write("stack \(before) -> \(side)") }
        stage(windowID) { $0.use(side) }
        // Back in a chat kept with a page, from another page you looked at: its page comes back beside it.
        if side == .chat, before == .page, stage(windowID).side == .chat, stage(windowID).showsPage, let chat = window(windowID)?.activeTab {
            followLink(ofChat: chat.id)
            // Stacked, its page comes up under the chat, not over it: the chat is the card you brought up.
            if view(of: windowID) == .stack { stage(windowID) { $0.use(.chat) } }
        }
    }
    func showPage(in windowID: UUID) {
        // Brought up while you're typing in the chat beside it (Claude's page as it works): the chat stays
        // the half you're in, so nothing sends your keys to the page.
        let typing = Date.now.timeIntervalSince(lastTypedAt) < 3 && !pageHasKeyboard(in: windowID)
            && nsWindow(windowID)?.isKeyWindow == true
        stage(windowID) { $0.openPage() }
        if typing, stage(windowID).showsChat { stage(windowID) { $0.use(.chat) } }
    }
    func showChat(in windowID: UUID) { stage(windowID) { $0.openChat() } }
    /// A session or terminal you just made: beside the page, if one shows.
    func showNewChat(in windowID: UUID) { stage(windowID) { $0.newChat() } }

    /// ⌘J.
    func toggleChat(in windowID: UUID) { stage(windowID) { $0.toggleChat() } }

    /// The window closed, and its browser with it. `whenGone` is for its views, a moment later (it fades out).
    func closeAtlast(_ windowID: UUID, whenGone: (() -> Void)? = nil) {
        let closed = atlastWindows[windowID]
        closed?.detach()
        stages[windowID] = nil
        reviews[windowID] = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            whenGone?()
            closed?.gone()
            guard let self, let closed, self.atlastWindows[windowID] === closed else { return }
            self.atlastWindows[windowID] = nil
        }
    }

    /// Opens a page for the chat whose program asked (`pane`), in the profile its project browses as. The
    /// chat comes forward with it, so the sidebar, the chat beside the page and the page's own label all say
    /// which one it's for. Going back returns to the view, chat and profile you were in.
    /// False: the chat is gone.
    @discardableResult
    func openPage(_ url: URL, askedBy pane: UUID, in windowID: UUID) -> Bool {
        let browser = atlast(windowID)
        guard let (home, tab) = layout.location(ofPane: pane) else { return false }
        let chat = ClaudeChat(id: pane, title: title(ofPane: pane, in: tab), project: project(ofTab: tab)?.name)
        let before = (stage: stage(windowID), tab: window(windowID)?.activeTabID, profile: browser.profileID)
        let opener = PageOpener(chat: chat) { [weak self] in
            guard let self, self.window(windowID) != nil else { return }
            if self.atlast(windowID).profileID != before.profile { self.atlast(windowID).show(profile: before.profile) }
            self.windows?.focusWindow(for: windowID) // the page may be in its profile's own window
            // The session first (picking it leaves a place), then the view as it was, a place too, through
            // the same door as any change, so the keyboard follows.
            if let id = before.tab, self.window(windowID)?.tab(id) != nil { self.select(id) }
            self.restore(before.stage, in: windowID)
        }
        let profile = tab.browserProfile ?? project(ofTab: tab)?.browserProfile
        // You're elsewhere (another chat, another window): the page waits in its chat's profile, out of your
        // way, and comes up when you go to that chat or pick "Show the page".
        if home != windowID || window(windowID)?.activeTabID != tab.id || !stage(windowID).chatOnScreen {
            if let page = browser.openAside(url, for: opener, profile: profile) { pagesWaiting[pane] = page }
            return true
        }
        browser.open(url, for: opener, profile: profile)
        return true
    }

    /// For a sign-in, before it opens its page: puts every window back as it is now, without that page.
    func wayBack() -> () -> Void {
        let tabs = AtlastHost.openTabs, stages = stages
        return { [weak self] in
            AtlastHost.closeSignInTabs(notIn: tabs)
            for (window, stage) in stages where self?.window(window) != nil { self?.stages[window] = stage }
        }
    }

    /// A page a chat opened while you were elsewhere, shown now that you're on that chat.
    func showWaitingPage(ofChat tabID: UUID) {
        guard !pagesWaiting.isEmpty, let wid = windowID(containingTab: tabID),
              let tab = window(wid)?.tab(tabID) else { return }
        for pane in tab.paneIDs {
            guard let page = pagesWaiting.removeValue(forKey: pane) else { continue }
            atlast(wid).showTab(page)
            showPage(in: wid)
        }
    }

    /// The chat a link most likely came from, when the program that opened it is already gone: the working
    /// Claude that wrote the link, else the pane of the program that ran `open` (SessionRegistry), else the
    /// only Claude working, else the only session running something.
    /// Nil rather than a guess between several.
    func likelyOpener(of url: URL, sender: pid_t = 0) -> UUID? {
        let working = agents.filter { $0.value.status == .busy }
        let wrote = working.filter { _, agent in
            guard let path = agent.transcriptPath, let file = FileHandle(forReadingAtPath: path), let end = try? file.seekToEnd() else { return false }
            defer { try? file.close() }
            try? file.seek(toOffset: end > 65_536 ? end - 65_536 : 0)
            let tail = String(decoding: (try? file.readToEnd()) ?? Data(), as: UTF8.self)
            return tail.contains(url.absoluteString) || tail.replacingOccurrences(of: "\\/", with: "/").contains(url.absoluteString)
        }
        if wrote.count == 1 { return wrote.first?.key }
        // The program that ran `open` is still there (a CLI waiting for you to sign in): its pane says which.
        if let near = sessions.pane(startedJustBefore: sender) { return near }
        if working.count == 1 { return working.first?.key }
        guard working.isEmpty else { return nil }
        let running = layout.windows.flatMap(\.tabs).flatMap(\.paneIDs).filter { agents[$0] == nil && sessions.runningCommand(of: $0) != nil }
        return running.count == 1 ? running[0] : nil
    }
}

/// Each project has a browser profile: its Claudes' tabs open there. A tab can have its own instead.
extension AppModel: ProfileKeeper {
    /// The tab a Claude runs in, and its project. Under tmux, or outside Shannon, the project is the one
    /// whose folder it works in.
    private func home(of caller: ClaudeCaller) -> (tab: TerminalTab?, project: Project?) {
        if let pane = sessions.pane(ofProcess: caller.pid), let tab = layout.location(ofPane: pane)?.tab {
            return (tab, project(ofTab: tab))
        }
        return (nil, caller.folder.flatMap { Project.holding(folder: $0, in: projects) })
    }

    /// Where its chat is, as Shannon knows it: a program it starts can be in any folder it likes.
    func folders(of caller: ClaudeCaller) -> [String]? {
        guard let pane = sessions.pane(ofProcess: caller.pid), let tab = layout.location(ofPane: pane)?.tab else { return nil }
        return [project(ofTab: tab)?.folder, agents[pane]?.cwd ?? tab.pane(pane)?.cwd].compactMap { $0 }
    }

    /// The project of the chat that called, if it's in one.
    func project(of caller: ClaudeCaller) -> Project? { home(of: caller).project }

    func profileRules(for caller: ClaudeCaller) -> ProfileRules? {
        let (tab, project) = home(of: caller)
        guard tab != nil || project != nil else { return nil }
        let others = (project?.otherBrowserProfiles ?? []) + [project?.browserProfile].compactMap { $0 }
        return ProfileRules(name: project?.name ?? tab?.displayTitle ?? "Claude",
                            profile: tab?.browserProfile ?? project?.browserProfile, also: others)
    }

    /// Your answer to "which profile?": kept on the project, or on the tab if it's in none.
    func bind(profile: String, for caller: ClaudeCaller) {
        let (tab, project) = home(of: caller)
        if let project { setBrowserProfile(profile, project: project.id) }
        else if let tab { setBrowserProfile(profile, tab: tab.id) }
    }

    func alsoAllow(profile: String, for caller: ClaudeCaller) {
        guard let project = home(of: caller).project else { return }
        updateProject(project.id) { $0.otherBrowserProfiles = ($0.otherBrowserProfiles ?? []).filter { $0 != profile } + [profile] }
    }

    func chat(of caller: ClaudeCaller) -> ClaudeChat? {
        guard let pane = sessions.pane(ofProcess: caller.pid), let tab = layout.location(ofPane: pane)?.tab else { return nil }
        // In a split, the pane's own name says which of its chats it is.
        return ClaudeChat(id: pane, title: title(ofPane: pane, in: tab), project: project(ofTab: tab)?.name,
                          ai: ai(ofPane: pane).map { WebAI(id: $0.rawValue, name: $0.name) })
    }

    func title(of chat: ClaudeChat) -> String? { layout.location(ofPane: chat.id).map { title(ofPane: chat.id, in: $0.tab) } }

    func show(_ chat: ClaudeChat) {
        guard let (windowID, tab) = layout.location(ofPane: chat.id) else { return }
        if tab.isSplit { focusPane(chat.id) }
        open(tab.id)
        windows?.focusWindow(for: windowID)
    }

    /// Its agents count: after it answered, they go on in its tabs. A server it left running doesn't.
    func isWorking(_ caller: ClaudeCaller) -> Bool? {
        guard let pane = sessions.pane(ofProcess: caller.pid), let agent = agents[pane] else { return nil }
        return agent.status != .idle || (agent.usage?.runningAgents ?? 0) + (agent.usage?.running(.workflow) ?? 0) > 0
    }

    func setBrowserProfile(_ profile: String?, project id: UUID) {
        updateProject(id) {
            $0.browserProfile = profile
            $0.otherBrowserProfiles?.removeAll { $0 == profile }
        }
    }

    func setBrowserProfile(_ profile: String?, tab id: UUID) {
        updateTab(id) { $0.browserProfile = profile }
    }

    /// A window for web tabs alone, with no session: a tab dragged out of another window. `fill` puts them in.
    func openPageWindow(frame: CGRect, _ fill: (AtlastWindow) -> Void) {
        var made = WindowLayout(frame: WindowFrame(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height))
        made.view = WindowStage.View.web.rawValue
        mutate { $0.windows.append(made) }
        fill(atlast(made.id))
        windows?.openWindow(for: made.id)
        atlast(made.id).focusPage()
    }

    /// A window of its own for a browser profile, showing the page.
    func openProfileWindow() -> AtlastWindow? { atlast(emptyWindow(.web)) }
}
