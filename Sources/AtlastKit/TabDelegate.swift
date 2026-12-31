import AppKit
import WebKit

/// Handles one tab's navigation, pop-ups, dialogs, uploads and downloads.
@MainActor
final class TabDelegate: NSObject, WKNavigationDelegate, WKUIDelegate {
    /// The window it was opened in, or any open one once that's gone (a tab dragged to another window
    /// keeps working).
    weak var home: Browser?
    var browser: Browser? { home ?? AppState.shared.windows.lazy.compactMap(\.browser).first }
    weak var profile: Profile?
    weak var tab: BrowserTab?
    /// Set when this tab belongs to a Claude session.
    weak var session: Session?

    init(browser: Browser, profile: Profile, tab: BrowserTab) {
        self.home = browser
        self.profile = profile
        self.tab = tab
    }

    /// You clicked or typed in it. While its AI waits for your answer, that makes it yours.
    func used() { if let tab, let session, session.question != nil { session.held.insert(tab.id) } }

    // MARK: Navigation

    /// When the page last came back by itself after its process ended.
    private var revived: Date?

    /// The page's own process ended: a crash, or macOS taking memory back while another page (a huge design,
    /// say) needed it. Left alone the tab stays blank. On screen, or one of Claude's, it reloads now; otherwise
    /// it reloads when you go back to it. Once a minute at most, so a page that keeps failing doesn't loop.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        (webView as? PageView)?.settled(nil)
        guard let tab, let url = tab.url ?? asked else { return }
        if let revived, Date().timeIntervalSince(revived) < 60 {
            tab.failure = PageFailure(url: url, reason: "This page stopped working.")
            return
        }
        revived = Date()
        let onScreen = webView.window != nil && webView.window?.isVisible == true && !Offscreen.isParked(webView)
        // Claude's tab comes back at once while Claude works; resting (its chat idle), when Claude next uses it.
        if onScreen || session != nil && !Offscreen.isResting(webView) { webView.load(URLRequest(url: url)) }
        else if session != nil { tab.pendingURL = url; pendingReload = true }
        else { tab.pendingURL = url }
    }

    /// A resting Claude tab whose page stopped: loaded again when Claude wakes it (`reloadIfStopped`).
    var pendingReload = false

    /// Where it was last sent.
    private var asked: URL?
    private var goesBack = false

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        if navigationAction.shouldPerformDownload { return .download }
        // A page of an AI's can lead to a file, or show one in a frame, as well as the AI can ask for it.
        if let session, let url = navigationAction.request.url, !session.mayShow(url) {
            if navigationAction.targetFrame?.isMainFrame == true { showIfAllowed(url, in: webView, session) }
            return .cancel
        }
        if navigationAction.targetFrame?.isMainFrame == true {
            asked = navigationAction.request.url
            goesBack = navigationAction.navigationType == .backForward
        }
        if navigationAction.targetFrame?.isMainFrame == true, let host = navigationAction.request.url?.host(),
           Browser.startsWithoutServiceWorker(host) {
            await Browser.forgetServiceWorkers(ofHost: host, in: webView.configuration.websiteDataStore)
        }
        if navigationAction.navigationType == .linkActivated,
           navigationAction.modifierFlags.contains(.command) || Self.isWheelClick(navigationAction),
           let url = navigationAction.request.url, let browser, let profile, session == nil {
            browser.newTab(url: url, in: profile, select: false, after: tab)
            return .cancel
        }
        return .allow
    }

    /// A link to a file outside the project: you're asked, as when the AI opens one itself.
    private func showIfAllowed(_ url: URL, in webView: WKWebView, _ session: Session) {
        guard session.question == nil else { return }
        Task { [weak self, weak webView] in
            guard (try? await session.askToShow(url)) != nil, let webView, self?.session === session else { return }
            webView.load(URLRequest(url: url))
        }
    }

    static func isWheelClick(_ action: WKNavigationAction) -> Bool { action.buttonNumber == 4 } // WebKit counts them 1, 2, 4

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        navigationResponse.canShowMIMEType && !Self.isAttachment(navigationResponse.response) ? .allow : .download
    }

    /// The site sends it as a file to keep ("Export", "Download the PDF"), even when a page could show it.
    static func isAttachment(_ response: URLResponse) -> Bool {
        (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?
            .trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("attachment") == true
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { tab?.failure = nil }

    private func settled(_ webView: WKWebView, _ load: WKNavigation?) {
        (webView as? PageView)?.settled(load)
        tab?.readAddress()
        PopupWindow.arrived(webView)
    }

    /// It never arrived (no internet, no such site): the tab keeps its address, says why, and can try again.
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let mine = (webView as? PageView)?.isAsked != false
        settled(webView, navigation)
        let error = error as NSError
        // Stopped, or turned into a download.
        guard !(error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled), !(error.domain == "WebKitErrorDomain" && error.code == 102),
              let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
                ?? (error.userInfo[NSURLErrorFailingURLStringErrorKey] as? String).flatMap(URL.init(string:)) ?? asked else { return }
        if profile?.isPrivate != true { LoadFailures.note(url: url, error: error) }
        // A network that blinked (offline for a moment, a connection dropped, the Wi-Fi or VPN changing):
        // tried again by itself, as Chrome and Safari do, before the page says it couldn't load.
        if LoadFailures.isPassing(error), retries < 3 {
            retries += 1
            let wait = Double(retries * retries)
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self, weak webView] in
                // Only if nothing was asked for since: you may have gone elsewhere.
                guard let self, let webView, self.asked == url, !webView.isLoading else { return }
                if let page = webView as? PageView, !mine { page.loadForPage(URLRequest(url: url)) } else { webView.load(URLRequest(url: url)) }
            }
            if retries == 1 { return } // the first blink doesn't show at all
        }
        tab?.failure = PageFailure(url: url, reason: error.localizedDescription)
        if let profile, session == nil { browser?.save(profile) }
    }

    /// Tries made by itself after the network blinked, since the last page that loaded.
    private var retries = 0

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        retries = 0
        tab?.guestCode.newPage(fromHistory: goesBack)
        (webView as? PageView)?.newPage()
        settled(webView, navigation)
        Autofill.shared.navigated(webView)
        GameSounds.shared.left(webView)
    }

    /// Back, or to a heading (#there), inside one page: nothing new arrives, and WebKit names the load the page came with.
    /// Not when a page only changes its own address (1 and 2).
    @objc(_webView:navigation:didSameDocumentNavigation:)
    func moved(_ webView: WKWebView, _ navigation: WKNavigation?, _ kind: Int) { if kind == 0 || kind == 3 { settled(webView, nil) } }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let profile, session == nil { browser?.save(profile) }
        if let url = webView.url, let profile, !profile.isPrivate, tab?.loadingAhead != true { browser?.history.record(url, title: webView.title ?? "", profile: profile.home.id) }
        loadFavicon(webView)
        toKeep = webView.url.flatMap { url in profile?.isPrivate == false ? AppState.shared.keepPicture?(url).map { (url, $0) } : nil }
        takePicture(of: webView, after: 3)
    }

    /// The page wants its picture kept (`AtlastHost.onPageToKeep`): taken once it's on screen.
    private var toKeep: (url: URL, keep: (Data) -> Void)?

    /// Its page just came on screen.
    func shown(_ webView: WKWebView) { takePicture(of: webView, after: 1.5) }

    /// The page's top part, once it has had time to draw itself.
    private func takePicture(of webView: WKWebView, after seconds: Double) {
        guard toKeep != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self, weak webView] in
            guard let self, let webView, let (url, keep) = self.toKeep, webView.url == url, webView.window != nil, !webView.isHiddenOrHasHiddenAncestor,
                  webView.bounds.width >= 400, webView.bounds.height >= 200 else { return }
            self.toKeep = nil
            let settings = WKSnapshotConfiguration()
            settings.rect = CGRect(x: 0, y: 0, width: webView.bounds.width, height: min(webView.bounds.height, webView.bounds.width * 10 / 16))
            settings.snapshotWidth = 640
            webView.takeSnapshot(with: settings) { image, _ in
                guard let bits = image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)),
                      let data = bits.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return }
                keep(data)
            }
        }
    }

    private func loadFavicon(_ webView: WKWebView) {
        guard let page = webView.url, let host = FaviconStore.key(page) else { return }
        let script = """
        const links = [...document.querySelectorAll('link[rel~="icon"], link[rel="apple-touch-icon"]')];
        const best = links.find(l => /png|svg/.test(l.type || l.href)) || links[0];
        return best ? best.href : null;
        """
        Task {
            guard let answer = try? await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .defaultClient) else { return }
            FaviconStore.shared.loaded(page, host: host, isPrivate: profile?.isPrivate == true, names: (answer as? String).flatMap { URL(string: $0) })
        }
    }

    // Downloads go to ~/Downloads without asking; DownloadCenter shows their progress.

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        DownloadCenter.shared.track(download, from: tab, in: browser)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        DownloadCenter.shared.track(download, from: tab, in: browser)
    }

    /// "Download Video", "Download Image" or "Download Linked File" in the page's right-click menu. WebKit hands
    /// those over with this, not the methods above: unanswered, the menu item did nothing.
    @objc(_webView:contextMenuDidCreateDownload:)
    func webView(_ webView: WKWebView, contextMenuDidCreate download: WKDownload) {
        DownloadCenter.shared.track(download, from: tab, in: browser)
    }

    // MARK: Windows, dialogs and uploads

    /// What pages read as the window's size and place (outerWidth, screenY), 0 without this: Google's apps divide by it to
    /// tell the zoom, and drew Sheets' grid blurry. As Safari's with no sidebar: as wide as the page, a toolbar taller.
    @objc(_webView:getWindowFrameWithCompletionHandler:)
    func windowFrame(_ webView: WKWebView, completionHandler: @escaping (CGRect) -> Void) {
        let zoom = max(webView.pageZoom, 0.1), size = webView.bounds.size, place = webView.window?.frame.origin ?? .zero
        completionHandler(CGRect(x: place.x, y: place.y, width: (size.width / zoom).rounded(), height: (size.height / zoom).rounded() + 88))
    }

    /// Pop-ups (OAuth sign-in windows, target=_blank) open as a new tab that keeps its link to the opener.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let browser, let profile else { return nil }
        // What you didn't click for doesn't come to the front, nor take the keyboard: it waits as a tab, a few at most.
        let page = webView as? PageView
        let onScreen = !unseen(webView) || webView.window?.isVisible == true && !Offscreen.isParked(webView) && !webView.isHiddenOrHasHiddenAncestor
        let asked = (page?.isInUse != false || Self.isClicked(navigationAction)) && onScreen
        if session == nil ? !asked && page?.mayOpenAlone() == false : session!.tabs.count >= 40 { return nil }
        let newTab = browser.makeTab(in: profile, session: session, configuration: configuration)
        if let tab { newTab.guestCode.link(to: tab.guestCode) }
        if let session {
            // Signing in with another account, say: as much yours as the page it came from.
            if let tab, session.isYours(tab) { session.held.insert(newTab.id) }
            session.add(newTab)
            session.record("A pop-up opened as \(newTab.claudeRef ?? "a new tab")")
            // You clicked for it in the page you're looking at (its sign-in with another account): it shows, and closing it comes back here.
            newTab.returnTo = tab?.id
            if page?.isInUse == true, let here = AppState.shared.openBrowsers.first(where: { $0.focusedClaudeTabID != nil && $0.focusedClaudeTabID == tab?.id }) { here.focusClaudeTab(newTab) }
        } else if asked, windowFeatures.width != nil || windowFeatures.height != nil {
            // A sized window (Google or Apple sign-in, payment popups): a small window over this one, as in
            // Chrome, so the tab you're on stays put; it closes itself when done.
            PopupWindow.open(newTab, features: windowFeatures, over: webView.window)
        } else {
            // A link opening a new tab: closing it comes back here.
            newTab.returnTo = tab?.id
            browser.insert(newTab, in: profile, after: tab, select: asked)
        }
        return newTab.webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if PopupWindow.close(webView) { return }
        if let tab { browser?.close(tab, in: profile) }
    }

    /// Whether a click is behind it, one that came without the mouse too (VoiceOver, Voice Control).
    private static func isClicked(_ action: WKNavigationAction) -> Bool {
        let name = Selector(("_isUserInitiated"))
        guard action.responds(to: name) else { return false }
        return unsafeBitCast(action.method(for: name), to: (@convention(c) (AnyObject, Selector) -> Bool).self)(action, name)
    }

    /// What a page asks is one of the app's own dialogs, titled with the site that asks.
    private func site(_ frame: WKFrameInfo) -> String {
        let origin = frame.securityOrigin
        return origin.host.isEmpty ? "This page says" : origin.host + (origin.port > 0 ? ":\(origin.port)" : "") + " says"
    }

    /// Shows a page's message. One that goes on and on can be told to stop, until its next page.
    private func says(_ webView: WKWebView, _ frame: WKFrameInfo, _ message: String, _ choices: [String]) async -> Bool {
        let page = webView as? PageView
        if page?.isSilenced == true { return false }
        guard page?.saysAgain() == true else {
            if choices.count == 1 { await Dialogs.shared.tell(site(frame), message, quiet: unseen(webView), in: webView.window); return true }
            return await Dialogs.shared.choose(site(frame), message, choices, quiet: unseen(webView), in: webView.window) == choices.count - 1
        }
        // Esc is the page's own way out, as in its other messages: stopping them is a click.
        let picked = await Dialogs.shared.choose(site(frame), message, ["Stop Its Messages"] + choices, out: 1, quiet: unseen(webView), in: webView.window)
        if picked == 0 { page?.silence() }
        return picked == choices.count
    }

    /// Not the page in front of you: one of Claude's tabs, or yours in the background.
    private func unseen(_ webView: WKWebView) -> Bool { !AppState.shared.openBrowsers.contains { $0.currentTab?.webView === webView && $0.window === webView.window } }

    // MARK: Microphone and camera

    /// A call, a voice note: the card on the page asks you (`SiteAccess`).
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        SiteAccess.shared.request(.init(type), site: SiteAccess.site(origin), on: webView, profile: profile?.home.id ?? "", once: session != nil) {
            decisionHandler($0 ? .grant : .deny)
        }
    }

    /// Dictation in the page (the Web Speech API): it listens through the microphone, so it asks for that.
    /// WebKit asks its delegate with this, not the method above.
    @objc(_webView:requestSpeechRecognitionPermissionForOrigin:decisionHandler:)
    func webView(_ webView: WKWebView, requestSpeechRecognitionPermissionFor origin: WKSecurityOrigin, decisionHandler: @escaping (Bool) -> Void) {
        SiteAccess.shared.request(.microphone, site: SiteAccess.site(origin), on: webView, profile: profile?.home.id ?? "", once: session != nil, decide: decisionHandler)
    }

    /// Where you are, for a map or a store finder: WebKit asks its delegate with this.
    @objc(_webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:)
    func webView(_ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo,
                 decisionHandler: @escaping (Bool) -> Void) {
        SiteAccess.shared.request(.location, site: SiteAccess.site(origin), on: webView, profile: profile?.home.id ?? "", once: session != nil, decide: decisionHandler)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await says(webView, frame, message, ["OK"])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await says(webView, frame, message, ["Cancel", "OK"])
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        guard (webView as? PageView)?.isSilenced != true else { return nil }
        return await Dialogs.shared.prompt(site(frame), prompt, initial: defaultText ?? "", quiet: unseen(webView), in: webView.window)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        let response: NSApplication.ModalResponse
        if let window = webView.window {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = panel.runModal()
        }
        return response == .OK ? panel.urls : nil
    }
}

/// A page's pop-up window (sign-in, payment): its own small window over the browser, titled with the
/// site it's on so you can see who's asking.
@MainActor
final class PopupWindow: NSObject, NSWindowDelegate {
    private static var windows: [PopupWindow] = []
    private let window: NSWindow
    private let tab: BrowserTab
    private var observation: NSKeyValueObservation?

    static func open(_ tab: BrowserTab, features: WKWindowFeatures, over parent: NSWindow?) {
        windows.append(PopupWindow(tab: tab, features: features, over: parent))
    }

    /// The page closed its own window (sign-in done). Returns whether it was a pop-up.
    static func close(_ webView: WKWebView) -> Bool {
        guard let popup = windows.first(where: { $0.tab.webView === webView }) else { return false }
        popup.window.close()
        return true
    }

    /// The window it was opened over.
    private weak var parent: NSWindow?

    /// For a page in a sign-in pop-up: the window the pop-up came from.
    static func opener(of webView: WKWebView) -> NSWindow? { windows.first { $0.tab.webView === webView }?.parent }

    private init(tab: BrowserTab, features: WKWindowFeatures, over parent: NSWindow?) {
        self.tab = tab
        self.parent = parent
        let size = NSSize(width: max(features.width?.doubleValue ?? 520, 320), height: max(features.height?.doubleValue ?? 640, 240))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        tab.webView.frame = NSRect(origin: .zero, size: size)
        tab.webView.autoresizingMask = [.width, .height]
        window.contentView = tab.webView
        if let parent {
            window.setFrameOrigin(NSPoint(x: parent.frame.midX - size.width / 2, y: parent.frame.midY - size.height / 2 + 40))
        } else {
            window.center()
        }
        window.delegate = self
        observation = tab.webView.observe(\.url, options: [.initial, .new]) { [weak self] webView, _ in
            MainActor.assumeIsolated { self?.nameWindow(webView) }
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// The site it's on, port and all, from the moment its page is there.
    private func nameWindow(_ webView: WKWebView) {
        let url = (webView as? PageView)?.shownURL
        window.title = url?.host().map { host in url?.port.map { "\(host):\($0)" } ?? host } ?? ""
    }

    /// Its page arrived: the address didn't change since it was asked for, so nothing else says so.
    static func arrived(_ webView: WKWebView) { windows.first { $0.tab.webView === webView }?.nameWindow(webView) }

    func windowWillClose(_ notification: Notification) {
        observation = nil
        PasswordSaver.shared.succeeded(tab.webView)
        CardSaver.shared.left(tab.webView)
        tab.webView.shutDown()
        Self.windows.removeAll { $0 === self }
    }
}
