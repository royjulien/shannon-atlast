import AppKit
import SwiftUI
import ShannonCore
import AtlastKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, WindowManaging {
    let model = AppModel()
    private var controllers: [UUID: WindowController] = [:]
    private(set) var isTerminating = false
    private var keyWatch: Any?
    /// The Mac switching light/dark: terminals follow when you haven't picked a mode.
    private var appearanceWatch: NSKeyValueObservation?
    #if DEBUG
    private var debug: DebugChannel?
    #endif

    /// Web links other apps open in Shannon (it can be your default browser, as Atlast was).
    /// Handled here, before SwiftUI or AppKit try to open them as documents.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(openLinkEvent(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc private func openLinkEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: text) else { return }
        // `open` run in one of the chats: who sent it tells which, if it's still there.
        let sender = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value ?? 0
        MainActor.assumeIsolated {
            if sender > 1, sender != getpid() {
                // `open` is usually gone before its link gets here; then the chats themselves say which.
                let pane = model.sessions.pane(ofProcess: sender) ?? (ProcessInspector.parent(of: sender) == nil ? model.likelyOpener(of: url, sender: sender) : nil)
                DebugLog.write("link \(url.host() ?? "") from \(sender)\(ProcessInspector.parent(of: sender) == nil ? " (gone)" : ""): chat \(pane.map { String($0.uuidString.prefix(4)) } ?? "none")")
                if let pane, openForChat(url, pane) {
                    FrontKeeper.shared.pageFromChat()
                    return
                }
            }
            openWhenReady(url)
        }
    }

    /// A page a program in one of the chats asked for, in the window in use. False: it isn't from a chat.
    private func openForChat(_ url: URL, _ pane: UUID) -> Bool {
        guard keyWindowID != nil, model.layout.location(ofPane: pane) != nil else { return false }
        openWhenYouPause(url, for: pane)
        return true
    }

    /// When you last pressed a key in Shannon.
    private var lastTyped = Date.distantPast

    /// A page a chat opens for you (a sign-in) takes the window, but never while you're typing: it waits until
    /// you pause, so your words stay in the chat you were writing them in.
    private func openWhenYouPause(_ url: URL, for pane: UUID) {
        guard Date.now.timeIntervalSince(lastTyped) >= 2.5 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.openWhenYouPause(url, for: pane) }
            return
        }
        guard let id = keyWindowID, model.openPage(url, askedBy: pane, in: id) else { return openWhenReady(url) }
    }

    /// Links that arrive while Shannon is still opening its first window wait for it.
    private func openWhenReady(_ url: URL, tries: Int = 0) {
        if keyWindowID != nil { return openInAtlast(url) }
        if tries == 0, model.layout.windows.isEmpty { model.emptyWindow(.web) }
        guard tries < 20 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.openWhenReady(url, tries: tries + 1) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL && ["html", "htm", "xhtml"].contains(url.pathExtension.lowercased()) {
            openWhenReady(url)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Appearance.shared.applyMode() // menus, alerts and sheets match the windows
        _ = ShannonTerminalView.leavesPointerWhenCovered
        UserDefaults.standard.removeObject(forKey: WebBrowser.key) // Shannon is the browser: no other to send links to
        appearanceWatch = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.model.sessions.applyMode() }
        }
        HangRecorder.shared.start()
        model.windows = self
        model.notifier = Notifier(model: model)
        model.news.start(model)
        MenuBarCircle.shared.start(model)
        NSApp.mainMenu = MainMenu.build(target: self)
        Updater.shared.start()
        AtlastHost.setProfileKeeper(model)
        AtlastHost.onOpenProfileWindow { [model] in model.openProfileWindow() }
        AtlastHost.onOpenPageWindow { [model] frame, fill in model.openPageWindow(frame: frame, fill) }
        NotificationCenter.default.addObserver(forName: AtlastHost.keyboardLost, object: nil, queue: .main) { [weak self] note in
            let number = (note.object as? NSWindow)?.windowNumber
            MainActor.assumeIsolated {
                guard let self, let window = NSApp.windows.first(where: { $0.windowNumber == number }) as? TerminalWindow else { return }
                self.model.putKeyboardBack(in: window.windowID)
            }
        }
        AtlastHost.onAskClaude({ [model] in model.askedAI.name }) { [model] text, browser in
            guard let id = model.atlastWindows.first(where: { $0.value.isSame(as: browser) })?.key else { return }
            model.newSession(with: model.askedAI, in: id, message: text)
        }
        AtlastHost.onMark { id, size in AIProvider(rawValue: id).map { AnyView(AIBadge(ai: $0, size: size)) } }
        AtlastHost.onPickUp { [model] browser in
            guard let id = model.atlastWindows.first(where: { $0.value.isSame(as: browser) })?.key else { return [] }
            return model.chatsToPickUp(in: id)
        }
        AtlastHost.onOpenPage { [weak self] url, caller in
            guard let self else { return false }
            if let pane = model.sessions.pane(ofProcess: caller.pid), openForChat(url, pane) { return true }
            openWhenReady(url)
            return true
        }
        watchWindowKey()
        QuitWatch.shared.start(self)
        CloudChats.shared.model = model
        model.restoreOrCreate()
        model.watchLaunch()
        AtlastHost.onOpenSettings { [model] pane in SettingsPanel.shared.show(tab: "browser." + pane, model: model) }
        ClaudeAccount.shared.start(model)
        AIAccounts.shared.model = model
        Onboarding.shared.start(model)
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AIAccounts.shared.refresh() }
        }
        RoutineBook.shared.start(model)
        KeepAwake.shared.start(model)
        CommandWatch.shared.start(model)
        PhoneDesk.shared.start(model)
        ClaudeLibrary.shared.start(folder: model.supportFolder)
        LinkDesk.shared.start(folder: model.supportFolder)
        VideoShelf.shared.start(folder: model.supportFolder)
        #if DEBUG
        debug = DebugChannel(model: model, app: self)
        FirstRunCopy.keepDiary()
        #endif
        FrontKeeper.shared.start()
        // It doesn't ask to be in front: opened by you, macOS puts it there. Asked for here, a slow start took you out
        // of the app you had gone back to, and so did a start in the background.
    }

    /// Coming back to the app counts as seeing the front tab of the key window.
    func applicationDidBecomeActive(_ notification: Notification) {
        if let id = keyWindowID { model.seen(windowID: id, reason: "app activated") }
    }

    /// iCloud, without a word to you: your iPhone asked for something (PhoneDesk).
    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) { PhoneDesk.shared.woke() }
    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) { DebugLog.write("phone: iCloud can wake this Mac") }
    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) { DebugLog.write("phone: iCloud can't wake this Mac: \(error.localizedDescription)") }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        FrontKeeper.shared.broughtByHand()
        if !flag { model.newWindow() }
        return true
    }

    /// Set by scripts/dev-run.sh's restart, which nobody is there to answer.
    var quitWithoutAsking = false
    private(set) var askingToQuit = false

    private var openPanes: [UUID] { model.layout.windows.flatMap(\.tabs).flatMap(\.paneIDs) }

    /// Whether quitting now stops something, or loses changes: it's asked about first.
    var wouldAskToQuit: Bool {
        let panes = openPanes, (working, commands) = model.interrupted(by: panes)
        return !quitWithoutAsking && (!working.isEmpty || !commands.isEmpty || model.hasUnsaved(panes))
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isTerminating else { return .terminateLater }
        if wouldAskToQuit {
            askToQuit { NSApp.terminate(nil) }
            return .terminateCancel
        }
        isTerminating = true
        AtlastHost.willTerminate()
        model.saveWindowOrder(NSApp.orderedWindows.compactMap { ($0 as? TerminalWindow)?.windowID })
        model.saveNow()
        model.sessions.terminateAll()
        // A run loop timer, not a task: asked to quit from the main queue, no task runs until it's over.
        let limit = Timer(timeInterval: 4, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.finishQuitting() } }
        RunLoop.main.add(limit, forMode: .common)
        RunLoop.main.add(limit, forMode: .modalPanel)
        Task {
            await AtlastHost.keepSignIns()
            finishQuitting()
        }
        return .terminateLater
    }

    /// Asked in the window, once however often you press ⌘Q; saying yes goes on, and quits without asking again.
    private func askToQuit(restarting: Bool = false, _ go: @escaping @MainActor () -> Void) {
        guard !askingToQuit else { return }
        askingToQuit = true
        SettingsPanel.shared.close() // it would cover the question
        let panes = openPanes, (working, commands) = model.interrupted(by: panes), action = restarting ? "Restart" : "Quit"
        Task {
            defer { askingToQuit = false }
            let window = keyWindowID.flatMap(model.nsWindow)
            guard await model.confirmUnsaved(in: panes, window: window) else { return }
            if !working.isEmpty || !commands.isEmpty {
                guard await Dialogs.shared.confirm("\(action) Shannon?", Self.quitText(working: working, commands: commands, resumes: model.resumeOnLaunch),
                                                   action: action, danger: !working.isEmpty, in: window) else { return }
            }
            quitWithoutAsking = true
            // From the run loop, not from this task: quitting waits for the sign-ins to be kept, and
            // inside a task nothing else on the main queue would run until then.
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated(go) }
        }
    }

    static func quitText(working: [AIProvider], commands: [String], resumes: Bool) -> String {
        var text: [String] = []
        if !working.isEmpty {
            text.append(AppModel.stillWorking(working) + (working.count == 1 ? " in a session, and that answer stops here." : " in \(working.count) sessions, and those answers stop here.")
                + (resumes ? " Every session comes back when you open Shannon again." : ""))
        }
        if !commands.isEmpty { text.append("This \(working.isEmpty ? "" : "also ")stops \(commands.map(AppModel.named).formatted(.list(type: .and))).") }
        return text.joined(separator: " ")
    }

    private var finishedQuitting = false
    private func finishQuitting() {
        guard !finishedQuitting else { return }
        finishedQuitting = true
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    /// ⌘` before anything else has it: a web page takes every ⌘ key it's given, and macOS's own "next
    /// window" never came after it, so the first press worked and the next ones didn't.
    private func watchWindowKey() {
        keyWatch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if !flags.contains(.command) { MainActor.assumeIsolated { self?.lastTyped = .now; self?.model.lastTypedAt = .now } }
            // ⌃⌘1 to 4: the view, before a page or a field can keep the keys for itself.
            if flags == [.command, .control], let index = [18: 0, 19: 1, 20: 2, 21: 3][Int(event.keyCode)] {
                let handled = MainActor.assumeIsolated { () -> Bool in
                    guard let self, let id = self.keyWindowID else { return false }
                    let view = WindowStage.View.allCases[index]
                    guard self.model.stage(id).offered.contains(view) else { return true }
                    withAnimation(.snappy(duration: 0.2)) { self.model.pick(view, in: id) }
                    return true
                }
                if handled { return nil }
            }
            guard flags == .command || flags == [.command, .shift], event.keyCode == 50 || event.charactersIgnoringModifiers == "`" else { return event }
            let back = flags.contains(.shift)
            MainActor.assumeIsolated { self?.cycleWindows(backward: back) }
            return nil
        }
    }

    // MARK: - WindowManaging

    func openWindow(for windowID: UUID) {
        if let c = controllers[windowID] { c.showWindow(nil); return }
        let c = WindowController(windowID: windowID, model: model)
        controllers[windowID] = c
        c.showWindow(nil)
        c.window?.makeKeyAndOrderFront(nil)
    }

    func isOpen(_ windowID: UUID) -> Bool { controllers[windowID]?.window?.isVisible == true }

    func openBehind(_ windowID: UUID) {
        let c = controllers[windowID] ?? WindowController(windowID: windowID, model: model)
        controllers[windowID] = c
        c.window?.orderBack(nil)
    }

    func closeWindow(for windowID: UUID) {
        guard let c = controllers[windowID] else { return }
        c.closingProgrammatically = true
        c.close()
    }

    func focusWindow(for windowID: UUID) {
        guard let window = controllers[windowID]?.window else { return openWindow(for: windowID) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func moveWindow(for windowID: UUID, to frame: WindowFrame) {
        controllers[windowID]?.window?.setFrame(
            NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height), display: true, animate: true)
    }

    func controllerDidClose(_ controller: WindowController) {
        controllers[controller.windowID] = nil
    }

    // MARK: - Menu actions (target the key window's layout)

    @objc func toggleQuitWarning(_ sender: Any?) { QuitWatch.warns.toggle() }

    private var keyWindowID: UUID? {
        (NSApp.keyWindow as? TerminalWindow)?.windowID
            ?? (NSApp.mainWindow as? TerminalWindow)?.windowID
            ?? NSApp.orderedWindows.lazy.compactMap { $0 as? TerminalWindow }.first?.windowID
    }

    /// The key window's browser while it's what you're using: ⌘W, ⌘1–9, ⌘[ ⌘] and zoom act on the page.
    private var browsingWindow: AtlastWindow? {
        guard let id = keyWindowID, model.stage(id).onPage, model.place(of: id) == nil else { return nil }
        return model.atlast(id)
    }

    private var keyAtlast: AtlastWindow? { keyWindowID.map(model.atlast) }
    /// The key window's browser, if you can see its page: what reload, find and the like act on.
    private var pageInView: AtlastWindow? { keyWindowID.flatMap { model.stage($0).allowsPageCommands ? model.atlast($0) : nil } }

    /// Opens a page in the key window's browser (a new window's, if none is open) and shows it.
    func openInAtlast(_ url: URL) { model.atlast(keyWindowID ?? model.emptyWindow()).open(url) }

    @objc func flipView(_ sender: Any?) { if let id = keyWindowID { withAnimation(.snappy(duration: 0.2)) { model.flipView(in: id) } } }
    /// ⌃⌘1 Chat, ⌃⌘2 Side by side, ⌃⌘3 Stacked, ⌃⌘4 Web.
    @objc func pickView(_ sender: NSMenuItem) {
        guard let id = keyWindowID, WindowStage.View.allCases.indices.contains(sender.tag) else { return }
        withAnimation(.snappy(duration: 0.2)) { model.pick(WindowStage.View.allCases[sender.tag], in: id) }
    }
    @objc func toggleChat(_ sender: Any?) { if let id = keyWindowID { withAnimation(.snappy(duration: 0.2)) { model.toggleChat(in: id) } } }
    @objc func openLocation(_ sender: Any?) {
        guard let id = keyWindowID else { return }
        model.showPage(in: id)
        model.atlast(id).focusAddress()
    }
    @objc func reloadPage(_ sender: Any?) { pageInView?.reload() }
    @objc func goBackPage(_ sender: Any?) { pageInView?.goBack() }
    @objc func goForwardPage(_ sender: Any?) { pageInView?.goForward() }
    @objc func findOnPage(_ sender: Any?) { pageInView?.find() }
    @objc func printPage(_ sender: Any?) { pageInView?.printPage() }
    /// ⌥⌘I, ⇧⌘C and ⌥⌘J, as in Chrome: the page's Web Inspector, picking an element, its console.
    @objc func toggleInspector(_ sender: Any?) { pageInView?.inspect(.toggle) }
    @objc func inspectElement(_ sender: Any?) { pageInView?.inspect(.pickElement) }
    @objc func showConsole(_ sender: Any?) { pageInView?.inspect(.console) }
    @objc func showBrowserHistory(_ sender: Any?) { keyAtlast?.showLibrary(.history) }
    @objc func showBookmarks(_ sender: Any?) { keyAtlast?.showLibrary(.bookmarks) }
    @objc func showDownloads(_ sender: Any?) { keyAtlast?.showLibrary(.downloads) }
    @objc func toggleDevices(_ sender: Any?) { pageInView?.toggleDevices() }
    @objc func reopenClosedPage(_ sender: Any?) {
        guard let id = keyWindowID else { return }
        model.atlast(id).reopenClosedTab()
        model.showPage(in: id)
    }
    @objc func showClaudesTab(_ sender: Any?) {
        guard let id = keyWindowID else { return }
        model.atlast(id).showClaudeTab()
    }
    /// View → Library, Videos, Design, Scheduled, Plugins: the place, or back from it.
    @objc func showPlace(_ sender: NSMenuItem) {
        guard WindowStage.Place.allCases.indices.contains(sender.tag) else { return }
        let place = WindowStage.Place.allCases[sender.tag], id = keyWindowID ?? model.emptyWindow()
        withAnimation(.snappy(duration: 0.18)) {
            if model.place(of: id) == place { model.leavePlace(in: id) } else { model.go(to: place, in: id) }
        }
    }

    @objc func newRoutine(_ sender: Any?) {
        RoutineBook.shared.startNew(in: keyWindowID ?? model.emptyWindow())
    }

    @objc func search(_ sender: Any?) { if let id = keyWindowID { model.searching = model.searching == id ? nil : id } }

    // ⌘` and ⇧⌘`: every window in turn.
    @objc func nextWindow(_ sender: Any?) { cycleWindows(backward: false) }
    @objc func previousWindow(_ sender: Any?) { cycleWindows(backward: true) }

    private func cycleWindows(backward: Bool) {
        // In the order they were opened, which stays put while you go through them.
        // A page's own pop-up (a sign-in) is one of them.
        let open = NSApp.windows.filter { $0.isVisible && !$0.isMiniaturized && $0.styleMask.contains(.titled) && !($0 is NSPanel) && $0.sheetParent == nil }
            .sorted { $0.windowNumber < $1.windowNumber }
        let current = NSApp.keyWindow.flatMap { key in open.first { $0 === key || $0 === key.parent || $0 === key.parent?.parent } }
            ?? NSApp.orderedWindows.first { open.contains($0) }
        guard let id = WindowCycle.next(after: current?.windowNumber, in: open.map(\.windowNumber), backward: backward),
              let next = open.first(where: { $0.windowNumber == id }) else { return }
        SettingsPanel.shared.close()
        next.makeKeyAndOrderFront(nil)
    }

    private var activeTabID: UUID? { keyWindowID.flatMap { model.window($0)?.activeTabID } }

    private var activeTab: TerminalTab? { keyWindowID.flatMap { model.window($0)?.activeTab } }

    /// ⌘T: a new web tab, shown at once, whatever the window shows.
    @objc func newPage(_ sender: Any?) {
        let id = keyWindowID ?? model.emptyWindow()
        model.showPage(in: id)
        model.atlast(id).newTab()
    }

    /// ⌥⌘N: a private tab (⇧⌘N, Chrome's and Safari's, is a new session here). Nothing it does is kept.
    @objc func newPrivatePage(_ sender: Any?) {
        model.openPrivate(in: keyWindowID ?? model.emptyWindow())
    }

    /// ⇧⌘N: a new Claude session in the project you're in, shown at once.
    @objc func newSession(_ sender: Any?) { model.newSession(in: keyWindowID ?? model.emptyWindow()) }

    @objc func newTab(_ sender: Any?) {
        if let id = keyWindowID { model.newTab(in: id) } else { model.newWindow() }
    }

    @objc func newWindow(_ sender: Any?) {
        let cwd = activeTab.flatMap(model.currentDirectory(of:))
        model.newWindow(cwd: cwd)
    }

    @objc func reopenClosedWindow(_ sender: Any?) { model.reopenClosedWindow() }

    @objc func resumeAllSessions(_ sender: Any?) { model.resumeAll() }

    @objc func toggleResumeOnLaunch(_ sender: Any?) { model.resumeOnLaunch.toggle() }

    static let repoURL = URL(string: "https://github.com/royjulien/shannon-atlast")!

    @objc func checkForUpdates(_ sender: Any?) { if Updater.shared.stage == .none { Updater.shared.check() } else { Self.restartToUpdate() } }

    /// Into the version that's downloaded, asked about first when it stops something.
    static func restartToUpdate() {
        guard let app = NSApp.delegate as? AppDelegate, !app.isTerminating else { return }
        if app.wouldAskToQuit { app.askToQuit(restarting: true) { Updater.shared.restart() } } else { Updater.shared.restart() }
    }

    @objc func showAbout(_ sender: Any?) {
        let info = Bundle.main.infoDictionary ?? [:]
        let credits = NSMutableAttributedString()
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        credits.append(NSAttributedString(string: "By Julien Roy\n\n", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.labelColor,
        ]))
        credits.append(NSAttributedString(string: "Your Claude sessions and your browser, in one window.\n\n", attributes: body))
        credits.append(NSAttributedString(string: "github.com/royjulien/shannon-atlast", attributes: [
            .font: NSFont.systemFont(ofSize: 13), .link: Self.repoURL,
        ]))
        credits.addAttribute(.paragraphStyle, value: center, range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Shannon",
            .applicationVersion: info["CFBundleShortVersionString"] as? String ?? "dev",
            .version: "Build " + (info["CFBundleVersion"] as? String ?? "dev"),
            .credits: credits,
        ])
        NSApp.activate()
    }

    /// ⌘, opens Settings where you left them, and closes them again, as their button does.
    @objc func showSettings(_ sender: Any?) {
        let panel = SettingsPanel.shared
        if panel.openWindowID != nil { return panel.close() }
        panel.toggle(windowID: keyWindowID ?? model.emptyWindow(), model: model)
    }

    @objc func showSetup(_ sender: Any?) {
        SettingsPanel.shared.close()
        SettingsPanel.shared.show(tab: "setup", model: model)
    }

    @objc func showFirstSteps(_ sender: Any?) {
        SettingsPanel.shared.close()
        model.welcome(in: keyWindowID ?? model.emptyWindow())
    }

    @objc func showAround(_ sender: Any?) {
        SettingsPanel.shared.close()
        guard model.welcoming == nil else { return }
        Onboarding.shared.showAround(in: keyWindowID ?? model.emptyWindow(), model)
    }

    @objc func showFeatures(_ sender: Any?) {
        SettingsPanel.shared.close()
        SettingsPanel.shared.show(tab: "features", model: model)
    }

    @objc func importFromTerminal(_ sender: Any?) {
        let id = keyWindowID ?? model.emptyWindow()
        let window = model.nsWindow(id)
        do {
            let found = try TerminalAppImport.scan()
            if found.isEmpty { Task { await Dialogs.shared.tell("No tabs in Terminal.app", "Open the ones you want there first, then try again.", in: window) } }
            else { model.importing = (found, id) }
        } catch {
            Task { await Dialogs.shared.tell("Couldn’t read Terminal.app’s tabs", error.localizedDescription, in: window) }
        }
    }

    /// A command for the session under Library, Scheduled and the like shows it first, so you see what it did.
    private func showSession() { if let id = keyWindowID { model.leavePlace(in: id) } }

    /// ⌘W closes the focused pane of a split tab, else the tab. Over a place, it closes the place.
    @objc func closeTab(_ sender: Any?) {
        if let id = keyWindowID, model.viewing[id] != nil { withAnimation(.snappy(duration: 0.2)) { model.closeViewer(in: id) }; return }
        if let id = keyWindowID, model.watching[id] != nil { withAnimation(.snappy(duration: 0.2)) { model.stopWatching(in: id) }; return }
        if let id = keyWindowID, model.place(of: id) != nil { withAnimation(.snappy(duration: 0.2)) { model.leavePlace(in: id) }; return }
        if let id = keyWindowID, model.reviewTakesClose(in: id) { withAnimation(.snappy(duration: 0.2)) { model.closeReview(in: id) }; return }
        if let page = browsingWindow { page.closeTab(); return }
        guard let t = activeTab else { NSApp.keyWindow?.performClose(nil); return }
        if t.isSplit { model.requestClosePane(t.focusedPaneID) } else { model.requestCloseTab(t.id) }
    }

    @objc func splitRight(_ sender: Any?) { split(.right) }
    @objc func splitLeft(_ sender: Any?) { split(.left) }
    @objc func splitUp(_ sender: Any?) { split(.up) }
    @objc func splitDown(_ sender: Any?) { split(.down) }
    private func split(_ side: PaneDirection) { showSession(); if let t = activeTab { model.splitPane(t.focusedPaneID, toward: side) } }
    @objc func toggleTabPlacement(_ sender: Any?) { model.tabsOnLeft.toggle() }
    @objc func selectNextPane(_ sender: Any?) { selectPane(by: 1) }
    @objc func selectPreviousPane(_ sender: Any?) { selectPane(by: -1) }
    /// On a page, forward and back.
    private func selectPane(by offset: Int) {
        showSession()
        if let page = browsingWindow { return offset > 0 ? page.goForward() : page.goBack() }
        if let id = keyWindowID { model.focusPane(inWindow: id, by: offset) }
    }
    @objc func selectPaneLeft(_ sender: Any?) { selectPane(.left) }
    @objc func selectPaneRight(_ sender: Any?) { selectPane(.right) }
    @objc func selectPaneUp(_ sender: Any?) { selectPane(.up) }
    @objc func selectPaneDown(_ sender: Any?) { selectPane(.down) }
    private func selectPane(_ side: PaneDirection) { showSession(); if let id = keyWindowID { model.focusPane(inWindow: id, toward: side) } }
    @objc func toggleReader(_ sender: Any?) { showSession(); if let tab = activeTab { model.toggleReader(tab.focusedPaneID) } }

    @objc func closeWindow(_ sender: Any?) { NSApp.keyWindow?.performClose(nil) }

    @objc func renameTab(_ sender: Any?) { showSession(); model.renamingTabID = activeTabID }

    @objc func groupActiveTab(_ sender: Any?) {
        showSession()
        guard let tab = activeTab else { return }
        if let g = tab.groupID { model.editingGroupID = g } else { model.createGroup(with: tab.id) }
    }

    @objc func removeActiveTabFromGroup(_ sender: Any?) {
        showSession()
        if let t = activeTabID { model.removeFromGroup(t) }
    }

    @objc func toggleActiveGroup(_ sender: Any?) {
        showSession()
        if let g = activeTab?.groupID { model.toggleCollapsed(g) }
    }

    @objc func shiftTabLeft(_ sender: Any?) { showSession(); shiftActive(-1) }
    @objc func shiftTabRight(_ sender: Any?) { showSession(); shiftActive(1) }

    private func shiftActive(_ direction: Int) {
        guard let wid = keyWindowID, let t = activeTabID else { return }
        var moved = false
        model.update(wid) { moved = $0.shift(tab: t, by: direction) }
        if !moved { NSSound.beep() } // at the group's edge
    }

    @objc func moveTabToNewWindow(_ sender: Any?) {
        showSession()
        if let t = activeTabID { model.moveTabToNewWindow(t) }
    }

    @objc func selectNextTab(_ sender: Any?) { selectTab(by: 1) }
    @objc func selectPreviousTab(_ sender: Any?) { selectTab(by: -1) }
    private func selectTab(by offset: Int) {
        showSession()
        if let page = browsingWindow { page.selectAdjacentTab(offset); return }
        if let id = keyWindowID { model.selectSidebarTab(offset: offset, in: id); clearActive() }
    }

    @objc func selectTabByNumber(_ sender: NSMenuItem) {
        showSession()
        if let page = browsingWindow { page.selectTab(number: sender.tag); return }
        if let id = keyWindowID { model.selectSidebarTab(number: sender.tag, in: id); clearActive() }
    }

    private func clearActive() {
        if let t = activeTabID { model.clearIndicators(t); model.followLink(ofChat: t) }
    }

    @objc func biggerFont(_ sender: Any?) { zoom(by: 1) }
    @objc func smallerFont(_ sender: Any?) { zoom(by: -1) }
    @objc func resetFont(_ sender: Any?) { zoom(by: nil) }
    /// The sidebar or the web tabs with the pointer over them, the page you're on, else the terminals and Chat.
    private func zoom(by step: Double?) {
        if model.pointerOnChrome { model.zoomInterface(by: step.map { $0 / 10 }); return }
        if let page = browsingWindow { page.zoom(step.map { $0 / 10 }); return }
        model.sessions.setFontSize(step.map { model.sessions.fontSize + $0 })
    }

    @objc func toggleSidebar(_ sender: Any?) {
        if let id = keyWindowID { model.toggleSidebar(id) }
    }

    @objc func clearScrollback(_ sender: Any?) {
        showSession()
        guard let t = activeTab, let s = model.sessions.existing(t.focusedPaneID) else { return }
        s.view.clear()
        s.view.send(txt: "\u{0C}") // ^L: let the shell redraw its prompt
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let wid = keyWindowID
        let tab = activeTab
        switch item.action {
        case #selector(checkForUpdates(_:)):
            let ready = Updater.shared.stage != .none
            item.title = ready ? "Restart to Update" : "Check for Updates…"
            return ready || Updater.shared.canCheck
        case #selector(toggleSidebar(_:)):
            item.title = wid.map(model.isSidebarOpen) == true ? "Hide Right Panel" : "Show Right Panel"
            return wid != nil
        case #selector(closeTab(_:)):
            if let place = wid.flatMap(model.place(of:)) { item.title = "Close \(place.title)"; return true }
            if let wid, model.reviewTakesClose(in: wid) { item.title = "Close Changes"; return true }
            item.title = browsingWindow != nil ? "Close Web Tab" : tab?.isSplit == true ? "Close Pane" : "Close Session"
            return NSApp.keyWindow != nil
        case #selector(closeWindow(_:)):
            return NSApp.keyWindow != nil
        case #selector(toggleChat(_:)):
            guard let wid else { return false }
            item.title = model.view(of: wid).isPair ? "Hide Chat" : "Show Chat Beside the Page"
            return model.stage(wid).allowsToggleChat
        case #selector(reloadPage(_:)), #selector(findOnPage(_:)), #selector(toggleDevices(_:)), #selector(goBackPage(_:)), #selector(goForwardPage(_:)),
             #selector(toggleInspector(_:)), #selector(inspectElement(_:)), #selector(showConsole(_:)), #selector(printPage(_:)):
            return pageInView != nil
        case #selector(reopenClosedPage(_:)):
            return keyAtlast?.canReopenClosedTab == true
        case #selector(nextWindow(_:)), #selector(previousWindow(_:)):
            return NSApp.windows.count { $0 is TerminalWindow && $0.isVisible } > 1
        case #selector(pickView(_:)):
            guard let wid, WindowStage.View.allCases.indices.contains(item.tag) else { return false }
            let view = WindowStage.View.allCases[item.tag], stage = model.stage(wid)
            item.state = stage.place == nil && stage.view == view ? .on : .off
            return stage.offered.contains(view)
        case #selector(showPlace(_:)):
            item.state = wid.flatMap(model.place(of:)).map { WindowStage.Place.allCases.firstIndex(of: $0) == item.tag } == true ? .on : .off
            return true
        case #selector(toggleTabPlacement(_:)):
            item.state = model.tabsOnLeft ? .on : .off
            return true
        case #selector(splitRight(_:)), #selector(splitDown(_:)), #selector(splitLeft(_:)), #selector(splitUp(_:)),
             #selector(renameTab(_:)), #selector(groupActiveTab(_:)), #selector(clearScrollback(_:)), #selector(shiftTabLeft(_:)), #selector(shiftTabRight(_:)):
            return tab != nil
        case #selector(selectNextPane(_:)), #selector(selectPreviousPane(_:)):
            return browsingWindow != nil || tab?.isSplit == true // on the page, back and forward
        case #selector(selectPaneLeft(_:)), #selector(selectPaneRight(_:)), #selector(selectPaneUp(_:)), #selector(selectPaneDown(_:)):
            return tab?.isSplit == true
        case #selector(toggleReader(_:)):
            let pane = tab?.focusedPaneID
            item.title = pane.map(model.isReading) == true ? "Show as Terminal" : "Show as Chat"
            return pane.map { model.agents[$0] != nil } ?? false
        case #selector(reopenClosedWindow(_:)):
            return model.canReopenClosedWindow
        case #selector(resumeAllSessions(_:)):
            return !model.recoverablePanes.isEmpty
        case #selector(toggleResumeOnLaunch(_:)):
            item.state = model.resumeOnLaunch ? .on : .off
            return true
        case #selector(toggleQuitWarning(_:)):
            item.state = QuitWatch.warns ? .on : .off
            return true
        case #selector(removeActiveTabFromGroup(_:)), #selector(toggleActiveGroup(_:)):
            return tab?.groupID != nil
        case #selector(moveTabToNewWindow(_:)):
            return (wid.flatMap { model.window($0)?.tabs.count } ?? 0) > 1
        case #selector(selectNextTab(_:)), #selector(selectPreviousTab(_:)), #selector(selectTabByNumber(_:)):
            return wid != nil
        default:
            return true
        }
    }
}
