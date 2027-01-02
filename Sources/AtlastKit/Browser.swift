import SwiftUI
import WebKit
import Observation
import Security

enum Atlast {
    /// Safari's user agent, so sites (Google sign-in in particular) treat Atlast as a full browser.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safariVersion) Safari/605.1.15"

    /// This Mac's own Safari: the same WebKit as ours, and sites work around the faults of each one by its number.
    /// Saying 26.0 on a newer one kept Netflix's cure for a player that stops pausing (from 26.4) switched off.
    static let safariVersion: String = {
        let safari = NSDictionary(contentsOfFile: "/Applications/Safari.app/Contents/Info.plist")?["CFBundleShortVersionString"] as? String
        let mac = ProcessInfo.processInfo.operatingSystemVersion
        return safariVersion(safari, mac: (mac.majorVersion, mac.minorVersion))
    }()

    /// Without Safari to ask, the Mac's own number, which is the same since 26.
    static func safariVersion(_ safari: String?, mac: (Int, Int)) -> String {
        if let safari, safari.wholeMatch(of: /\d+(\.\d+){1,2}/) != nil { return safari }
        return "\(mac.0).\(mac.1)"
    }

    /// Passkeys in a web view need an entitlement Apple grants to browsers. Without it, WebKit turns
    /// every passkey request down without asking for Touch ID, and sites like Google stop at "Something
    /// went wrong". So until Atlast is signed with it, pages are told passkeys aren't available, and
    /// they offer a password or another way in instead.
    static let passkeys: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.web-browser.public-key-credential" as CFString, nil)
        return (value as? Bool) == true
    }()

    /// What every page gets: the passkey fallback, and claude.ai's designs that scroll.
    @MainActor static func addPageFixes(to content: WKUserContentController) {
        addPasskeyFallback(to: content)
        content.addUserScript(WKUserScript(source: claudeDesignScript, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: false, in: .page))
    }

    /// claude.ai's designs, shown full screen, don't scroll in Safari's engine (they do in Chrome). There, the
    /// design player takes the pointer off the page it plays, so wheel events land on the player itself, and
    /// full screen stops every one of them at the window. Here, a wheel event stopped right there, before
    /// reaching the page, scrolls what's under the pointer in the design's own frame instead. Only in the
    /// frames claude.ai shows its artifacts in; anything the player handles itself (panning the canvas, a
    /// menu) gets past the window and is left alone.
    private static let claudeDesignScript = """
    (() => {
      try {
        if (!location.hostname.endsWith('.claudeusercontent.com')) return;
        const stopped = new WeakSet();
        addEventListener('wheel', (e) => {
          if (!e.isTrusted || e.ctrlKey) return;
          stopped.add(e);
          setTimeout(() => { if (stopped.has(e) && e.defaultPrevented) scrollUnder(e); stopped.delete(e); }, 0);
        }, { capture: true, passive: true });
        document.addEventListener('wheel', (e) => { stopped.delete(e); }, { capture: true, passive: true });

        const scrolls = (el, dx, dy) => {
          const s = el.ownerDocument.defaultView.getComputedStyle(el), can = /(auto|scroll|overlay)/;
          return (dy && can.test(s.overflowY) && el.scrollHeight > el.clientHeight + 1) ||
                 (dx && can.test(s.overflowX) && el.scrollWidth > el.clientWidth + 1);
        };
        function scrollUnder(e) {
          const frame = [...document.querySelectorAll('iframe')].reverse().find((f) => {
            const r = f.getBoundingClientRect();
            return r.width > 0 && e.clientX >= r.left && e.clientX < r.right && e.clientY >= r.top && e.clientY < r.bottom;
          });
          let doc = null;
          try { doc = frame && frame.contentDocument; } catch (_) {}
          if (!doc) return;
          const r = frame.getBoundingClientRect(), k = r.width / (frame.offsetWidth || r.width);
          const unit = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? frame.clientHeight : 1;
          const dx = e.deltaX * unit / k, dy = e.deltaY * unit / k, x = (e.clientX - r.left) / k, y = (e.clientY - r.top) / k;
          let el = doc.elementFromPoint(x, y);
          while (el && el.shadowRoot) { const inner = el.shadowRoot.elementFromPoint(x, y); if (!inner || inner === el) break; el = inner; }
          for (; el; el = el.parentElement || (el.getRootNode() && el.getRootNode().host) || null) {
            if (el === doc.body || el === doc.documentElement) break;
            if (!scrolls(el, dx, dy)) continue;
            const before = el.scrollTop + el.scrollLeft;
            el.scrollBy({ left: dx, top: dy, behavior: 'instant' });
            if (el.scrollTop + el.scrollLeft !== before) return;
          }
          (doc.scrollingElement || doc.documentElement).scrollBy({ left: dx, top: dy, behavior: 'instant' });
        }
      } catch (e) {}
    })();
    """

    /// Added to every page when passkeys can't work.
    @MainActor static func addPasskeyFallback(to content: WKUserContentController) {
        guard !passkeys else { return }
        content.addUserScript(WKUserScript(source: noPasskeysScript, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: false, in: .page))
        // Not told from the page itself: a page that can tell its app anything has `window.webkit`, the usual sign of a page
        // shown inside some app rather than a browser, where some sites won't let you sign in.
        content.addUserScript(WKUserScript(source: "addEventListener('atlastpasskey', () => webkit.messageHandlers.atlastPasskey.postMessage(1));",
                                           injectionTime: .atDocumentStart, forMainFrameOnly: false, in: PasskeyNotice.world))
        content.add(PasskeyNotice.shared, contentWorld: PasskeyNotice.world, name: "atlastPasskey")
    }

    // Pages see passkeys as there but with no way to use them on this Mac, so they offer a password first. It used
    // to take passkeys away altogether: then Shopify's "Verify" (a passkey check in a frame of its own) found
    // none and did nothing at all, with no card saying why.
    private static let noPasskeysScript = """
    (() => {
      try {
        const none = () => Promise.resolve(false);
        const Stand = function PublicKeyCredential() { throw new TypeError("Illegal constructor"); };
        Stand.isUserVerifyingPlatformAuthenticatorAvailable = none;
        Stand.isConditionalMediationAvailable = none;
        Stand.getClientCapabilities = () => Promise.resolve({});
        Object.defineProperty(window, "PublicKeyCredential", { value: Stand, writable: true, configurable: true });
        // On the prototype: at the very start of a page navigator.credentials can be missing, and the refusal
        // never took (the page went on asking WebKit, which turned it down without a word).
        const credentials = window.CredentialsContainer ? CredentialsContainer.prototype : navigator.credentials;
        if (!credentials) return;
        const refuse = (call) => function (options) {
          if (options && options.publicKey) {
            // A site that asks anyway (its button says "Use passkey"): Shannon says why nothing happens.
            if (options.mediation !== "conditional") {
              dispatchEvent(new Event('atlastpasskey'));
            }
            return Promise.reject(new DOMException("Passkeys aren't available in this browser.", "NotSupportedError"));
          }
          return call.apply(this, arguments);
        };
        credentials.get = refuse(credentials.get);
        credentials.create = refuse(credentials.create);
      } catch (e) {}
    })();
    """

    /// What the user typed as an address: a full URL or a site's name; nil if it's words to search for, as in Chrome.
    static func address(from text: String) -> URL? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return nil }
        if let colon = input.firstIndex(of: ":"), ["http", "https", "file", "about"].contains(input[..<colon].lowercased()),
           !input[input.index(after: colon)...].hasPrefix(" "), let url = URL(string: input) {
            return url
        }
        guard !input.contains(where: \.isWhitespace) else { return nil }
        let site = input.prefix { !"/?#".contains($0) }, rest = input[site.endIndex...]
        // "ana@shop.com" is a person, not a site.
        guard !site.contains("@") else { return nil }
        let split = site.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let name = split[0].lowercased(), port = split.count > 1 ? Int(split[1]) : nil
        guard split.count == 1 || port.map({ (1...65535).contains($0) }) == true else { return nil }
        let labels = (name.hasSuffix(".") ? String(name.dropLast()) : name).split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard !labels.contains(""), let last = labels.last else { return nil }
        let isMachine = labels.count == 4 && labels.allSatisfy { UInt8($0) != nil }
        let isNear = name == "localhost" || last == "localhost" || isMachine
        let isNumber = labels.allSatisfy { $0.allSatisfy(\.isNumber) }
        guard isNear || !isNumber else { return nil }
        guard let url = URL(string: (isNear || (port != nil && labels.count == 1) ? "http://" : "https://") + input) else { return nil }
        if isNear { return url }
        // A machine's name with a port ("nas:5000"), or a name you end with a slash ("intranet/"), is one too.
        if port.map({ $0 >= 80 }) == true || rest == "/" { return url }
        guard labels.count > 1 else { return nil }
        // The ending as the web writes it: "рф" is "xn--p1ai".
        let ending = URLComponents(url: url, resolvingAgainstBaseURL: false)?.encodedHost?.lowercased().split(separator: ".").last.map(String.init) ?? last
        return Endings.all.contains(ending) || Endings.near.contains(ending) ? url : nil
    }

    static func isAddress(_ text: String) -> Bool { address(from: text) != nil }

    /// Turns what the user typed into a URL: an address, or a search.
    static func url(from text: String) -> URL? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return nil }
        if let address = address(from: input) { return address }
        var search = URLComponents(string: "https://www.google.com/search")!
        search.queryItems = [URLQueryItem(name: "q", value: input)]
        // A plus left as it is means a space there: "c++" would search for "c".
        search.percentEncodedQuery = search.percentEncodedQuery?.replacing("+", with: "%2B")
        return search.url
    }

    /// ~/Library/Application Support/Atlast
    /// A test copy (bundle id ending in .test, from Scripts/make-test-app.sh) keeps its own folder, so it
    /// never touches the real profiles, tabs or Claude socket.
    static let isTestCopy = Bundle.main.bundleIdentifier?.hasSuffix(".test") == true
        || ProcessInfo.processInfo.environment["ATLAST_TEST"] != nil
    /// Inside Shannon, ATLAST_SUPPORT_DIR points a dev or test instance at a folder of its own.
    static let support: URL = {
        if let dir = ProcessInfo.processInfo.environment["ATLAST_SUPPORT_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: isTestCopy ? "Atlast Test" : "Atlast")
    }()
    /// Atlast's settings live in its own domain, so Shannon reads the ones Atlast already had and
    /// they never mix with Shannon's own.
    nonisolated(unsafe) static let defaults: UserDefaults = UserDefaults(
        suiteName: ProcessInfo.processInfo.environment["ATLAST_DEFAULTS"] ?? (isTestCopy ? "app.atlast.browser.test" : "app.atlast.browser")
    ) ?? .standard

    /// Where a profile keeps its history, bookmarks and picture.
    static func directory(for profile: String) -> URL {
        support.appending(path: "Profiles/\(profile)")
    }

    /// What's kept as JSON in a file, or under a key of the settings; nil if it's not there or can't be read.
    static func read<T: Decodable>(_ file: URL) -> T? { decode(try? Data(contentsOf: file)) }
    static func read<T: Decodable>(key: String) -> T? { decode(defaults.data(forKey: key)) }
    private static func decode<T: Decodable>(_ data: Data?) -> T? { data.flatMap { try? JSONDecoder().decode(T.self, from: $0) } }

    /// Keeps it in a file, whole or not at all; whether it did.
    @discardableResult static func write(_ value: some Encodable, to file: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? data.write(to: file, options: .atomic)) != nil
    }
}

extension WKWebView {
    /// A closed tab's page: stopped and unloaded at once, so a video or call in it goes quiet then and
    /// not whenever the web view is finally freed.
    func shutDown() {
        // A tab that never loaded (restored, never shown) has no web process: anything asked of it starts one.
        guard url != nil || isLoading else { removeFromSuperview(); return }
        stopLoading()
        pauseAllMediaPlayback()
        setAllMediaPlaybackSuspended(true)
        closeAllMediaPresentations()
        loadHTMLString("", baseURL: nil)
        removeFromSuperview()
    }
}

/// A page that couldn't be opened, and why.
struct PageFailure: Equatable {
    let url: URL
    let reason: String
}

@MainActor @Observable
final class BrowserTab: Identifiable {
    let id = UUID()
    let webView: WKWebView
    /// It's under something else where the pointer is, and hears nothing of it (AtlastHost.pointer).
    @ObservationIgnored var leavesPointer = false
    /// The tab that was showing when this one was opened and shown: closing this one goes back to it, as
    /// in Chrome, unless another tab has been visited since.
    @ObservationIgnored var returnTo: BrowserTab.ID?
    var title = ""
    var url: URL?
    var isLoading = false
    var progress = 0.0
    var canGoBack = false
    var canGoForward = false
    /// Short id Claude uses for its own tabs (t1, t2…).
    var claudeRef: String?
    /// When its AI last did anything in it (`TabRest`).
    @ObservationIgnored var lastUsed = Date.now
    /// It rested until just now: what it does only while seen (pictures and lists that load as they show) is yet to come.
    @ObservationIgnored var behind = false
    /// What Claude last did in it, and when: beside its name while Claude goes on in another.
    private(set) var claudeDid: (line: String, at: Date)?
    func claude(did line: String) { claudeDid = (line, .now) }
    /// What Claude last saw of this page (snapshot lines) and where, so actions can report only what changed.
    @ObservationIgnored var claudeLines: [String] = []
    @ObservationIgnored var claudeAddress = ""
    /// A restored tab's address, loaded only when the tab is first shown.
    var pendingURL: URL?
    var pendingTitle = ""
    /// The tab group it belongs to, if any. A group's tabs always sit next to each other.
    var groupID: String?
    /// The chat that opened this page for you, to say so while you're on it.
    var opener: PageOpener?
    /// Pinned tabs show only their icon and come first. They're never in a group.
    var pinned = false
    /// Loading out of sight for the address bar: not in history until you go to it.
    @ObservationIgnored var loadingAhead = false
    /// Sound (TabSound.swift): making sound now; muted by you; something it plays or has paused.
    var playingSound = false
    var muted = false
    var media = TabMedia.none
    @ObservationIgnored var soundWatch: SoundWatch?
    /// How far its video got, and on which page (MediaResume).
    @ObservationIgnored var mediaTime: (page: URL, seconds: Int)?
    /// A restored tab's video goes back here once its page loads, on sites without a `t=` of their own.
    @ObservationIgnored var pendingSeek: Int?

    /// Loads a restored tab the first time it's needed.
    func activate() {
        // In device mode the devices load the page; the tab's own view waits until you leave it.
        guard let pendingURL, canvas == nil, !pendingDevices else { return }
        self.pendingURL = nil
        webView.load(URLRequest(url: pendingURL))
        if let seconds = pendingSeek {
            pendingSeek = nil
            // Once the page has its video: a few looks, then it gives up.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if let self { MediaResume.seek(in: self.webView, to: seconds) }
            }
        }
    }

    /// This tab in device mode: its page on several screens at once. Each tab has its own.
    var canvas: DeviceCanvas?
    /// Restored in device mode; the devices open the first time the tab is shown.
    var pendingDevices = false

    /// The tab's page: in device mode, the page on the device you're using.
    var address: URL? { canvas?.leader?.tab.url ?? failure?.url ?? url ?? pendingURL }
    /// Its last page didn't open.
    var failure: PageFailure?
    @ObservationIgnored var delegate: TabDelegate?
    /// Code of an AI's that may still be in its page (TabHands).
    @ObservationIgnored let guestCode = GuestCode()
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init(webView: WKWebView) {
        self.webView = webView
        observations = [
            webView.observe(\.title, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.title = view.title ?? ""
                    if let url = view.url, !view.isLoading, let profile = self.delegate?.profile { AppState.shared.history.retitle(url, self.title, profile: profile.home.id) }
                }
            },
            webView.observe(\.url, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.readAddress(); self?.readPageColor() }
            },
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    self?.isLoading = view.isLoading; self?.readPageColor()
                    // A new page: what played on the last one is gone.
                    if !view.isLoading, self?.media != TabMedia.none { self?.soundWatch?.refresh() }
                }
            },
            webView.observe(\.underPageBackgroundColor, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.readPageColor() }
            },
            webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.progress = view.estimatedProgress }
            },
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoBack = view.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoForward = view.canGoForward }
            },
            // Back from a video's full screen, the keyboard is the page's again: WebKit puts the page back in
            // the window but not always the keyboard, so Space (pause) and the arrows went nowhere, with a beep.
            webView.observe(\.fullscreenState, options: [.old, .new]) { view, change in
                MainActor.assumeIsolated {
                    guard change.newValue == .notInFullscreen, change.oldValue != .notInFullscreen else { return }
                    Self.takeKeys(view)
                    for delay in [0.3, 1.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Self.takeKeys(view) } }
                }
            },
        ]
        soundWatch = SoundWatch(self)
    }

    /// The page takes the keyboard in its window, unless something in that window has it already.
    static func takeKeys(_ view: WKWebView) {
        guard let window = view.window, view.fullscreenState == .notInFullscreen else { return }
        if NSApp.isActive, !window.isKeyWindow, window.isVisible { window.makeKeyAndOrderFront(nil) }
        let current = window.firstResponder
        if current == nil || current is NSWindow { window.makeFirstResponder(view) }
    }

    /// The website's background color, for what shows beside the page (Safari full browser).
    private(set) var pageColor: NSColor = .textBackgroundColor
    @ObservationIgnored private var colorTask: Task<Void, Never>?
    @ObservationIgnored private var colorStale = false

    /// The page's color, for the tab being shown: read again if it changed while the tab was out of sight.
    var shownPageColor: NSColor {
        if colorStale { colorStale = false; readPageColor() }
        return pageColor
    }

    /// WebKit's answer (the page's own background) at once; then, if a panel covers the page's left edge
    /// from top to bottom (Gmail, Wikipedia), that panel's color. Looked at twice: many sites paint late.
    private func readPageColor() {
        colorTask?.cancel()
        colorTask = Task { [weak self] in
            for wait in [0.15, 1.5] {
                try? await Task.sleep(for: .seconds(wait))
                // A tab with no page yet (one waiting to load, restored at launch) has no web process: asking
                // it anything would start one, which stops the whole app for half a second.
                guard !Task.isCancelled, let self, webView.url != nil else { return }
                // Only the page you see shows its color: the others (behind other tabs, Claude's) are asked
                // when they're shown, not on each of their address changes.
                guard webView.window != nil, !Offscreen.isParked(webView) else { colorStale = true; return }
                colorStale = false
                let rgb = try? await webView.callAsyncJavaScript(Self.edgeColor, arguments: [:], in: nil, contentWorld: .defaultClient) as? [Double]
                guard !Task.isCancelled else { return }
                let color = rgb.flatMap { $0.count == 3 ? NSColor(srgbRed: $0[0] / 255, green: $0[1] / 255, blue: $0[2] / 255, alpha: 1) : nil }
                    ?? webView.underPageBackgroundColor ?? .textBackgroundColor
                if color != pageColor { pageColor = color }
            }
        }
    }

    private static let edgeColor = """
        const H = innerHeight;
        for (const el of document.elementsFromPoint(2, H / 2)) {
          const r = el.getBoundingClientRect(), s = getComputedStyle(el);
          if (r.top > H * 0.2 || r.bottom < H * 0.95 || s.backgroundImage !== 'none' || s.opacity !== '1') continue;
          const c = document.createElement('canvas'); c.width = c.height = 1;
          const g = c.getContext('2d'); g.fillStyle = s.backgroundColor; g.fillRect(0, 0, 1, 1);
          const p = g.getImageData(0, 0, 1, 1).data;
          if (p[3] === 255) return [p[0], p[1], p[2]];
        }
        return null;
        """

    /// The page's address, once it may show (PageView.shownURL).
    func readAddress() {
        let now = (webView as? PageView)?.shownURL ?? (webView is PageView ? nil : webView.url)
        if url != now { url = now }
    }

    var displayTitle: String {
        if let leader = canvas?.leader, !leader.tab.title.isEmpty { return leader.tab.title }
        if !title.isEmpty { return title }
        if !pendingTitle.isEmpty { return pendingTitle }
        return address?.host() ?? "New tab"
    }
}

/// How a profile is saved. Personal and Work come with Atlast; others are made in Atlast or brought from Chrome.
struct ProfileRecord: Codable {
    var id: String
    var name: String
    /// ARGB
    var color: UInt32
    var store: UUID
    /// The Chrome profile folder it was imported from.
    var chrome: String?

    static let builtIn = [
        ProfileRecord(id: "personal", name: "Personal", color: 0xFF0A84FF,
                      store: UUID(uuidString: "6F1B2C3D-4E5F-4A6B-8C7D-0000000A0001")!),
        ProfileRecord(id: "work", name: "Work", color: 0xFFBF5AF2,
                      store: UUID(uuidString: "6F1B2C3D-4E5F-4A6B-8C7D-0000000A0002")!),
    ]
}

extension Color {
    init(argb: UInt32) {
        self.init(red: Double((argb >> 16) & 0xFF) / 255, green: Double((argb >> 8) & 0xFF) / 255,
                  blue: Double(argb & 0xFF) / 255)
    }
}

@MainActor @Observable
final class Profile: Identifiable {
    let id: String
    /// Set for a window's own set of tabs (a tab dragged out of its window): it shares this profile's
    /// sign-ins, history, bookmarks, name and colour; only its tabs, groups and selection are its own.
    let owner: Profile?
    private var ownName: String
    private var ownColor: UInt32
    let storeID: UUID
    let chromeID: String?
    /// Private browsing: nothing it does is kept (history, tabs, sign-ins, cookies, storage), and it's
    /// gone, all of it, when its last tab closes.
    let isPrivate: Bool
    /// Each profile keeps its own cookies, storage and cache.
    let dataStore: WKWebsiteDataStore
    var tabs: [BrowserTab] = []
    var selectedTabID: BrowserTab.ID?
    private var ownBookmarks: [Bookmark] = []
    var groups: [TabGroup] = []
    /// The Google account picture, for profiles imported from Chrome.
    private var ownPicture: NSImage?

    init(_ record: ProfileRecord) {
        id = record.id
        owner = nil
        ownName = record.name
        ownColor = record.color
        storeID = record.store
        chromeID = record.chrome
        isPrivate = false
        // Tracking prevention stays on, as in Safari: claude.ai's artifacts need it to reach their own sign-in
        // from inside the page (turning it off left them saying "Couldn't load artifact").
        dataStore = WKWebsiteDataStore(forIdentifier: record.store)
        let folder = Atlast.directory(for: record.id)
        ownBookmarks = Atlast.read(folder.appending(path: "bookmarks.json")) ?? []
        ownPicture = NSImage(contentsOf: folder.appending(path: "picture.png"))
    }

    /// Another window's worth of tabs for a profile.
    init(space id: String, of owner: Profile) {
        self.id = id
        self.owner = owner
        ownName = owner.name
        ownColor = owner.color
        storeID = owner.storeID
        chromeID = owner.chromeID
        isPrivate = owner.isPrivate
        dataStore = owner.dataStore
    }

    /// Private browsing, with a store of its own that's only ever in memory.
    init(privateBrowsing: ()) {
        id = Profile.privateID
        owner = nil
        ownName = "Private"
        ownColor = 0xFF48484A
        storeID = UUID()
        chromeID = nil
        isPrivate = true
        dataStore = .nonPersistent()
    }
    static let privateID = "private"
    /// Between a profile's id and what tells one of its spaces from another.
    static let spaceMark = "~"

    /// The profile itself: this one, or the one a window's tabs belong to.
    var home: Profile { owner ?? self }
    var name: String {
        get { owner?.name ?? ownName }
        set { if let owner { owner.name = newValue } else { ownName = newValue } }
    }
    var color: UInt32 {
        get { owner?.color ?? ownColor }
        set { if let owner { owner.color = newValue } else { ownColor = newValue } }
    }
    var bookmarks: [Bookmark] {
        get { owner?.bookmarks ?? ownBookmarks }
        set { if let owner { owner.bookmarks = newValue } else { ownBookmarks = newValue } }
    }
    var picture: NSImage? {
        get { owner.map(\.picture) ?? ownPicture }
        set { if let owner { owner.picture = newValue } else { ownPicture = newValue } }
    }

    var tint: Color { Color(argb: color) }
    var record: ProfileRecord { ProfileRecord(id: home.id, name: name, color: color, store: storeID, chrome: chromeID) }
    var selectedTab: BrowserTab? { tabs.first { $0.id == selectedTabID } }

    func saveBookmarks() { Atlast.write(bookmarks, to: Atlast.directory(for: home.id).appending(path: "bookmarks.json")) }
}

/// What every window shares: profiles and their tabs, Claude's sessions, history, settings.
@MainActor @Observable
final class AppState {
    static let shared = AppState()

    var profiles: [Profile] = []
    /// Private browsing, while it has tabs open: never among `profiles`, never saved.
    var privateProfile: Profile?
    /// The tabs of a profile's other windows, each window its own (TabWindows).
    var spaces: [Profile] = []
    /// Quitting: windows closing now keep their tabs.
    @ObservationIgnored var terminating = false
    var sessions: [Session] = []
    /// Where each Claude is pointing, by tab: several can work at once, each in its own.
    var pointers: [BrowserTab.ID: ClaudePointer] = [:]
    let history = HistoryStore()
    let connector = ClaudeConnector()
    /// Closed tabs, newest last, for ⌘⇧T. Tabs closed together (a group, "Close Other Tabs") come back together.
    @ObservationIgnored var closedTabs: [String: [[ClosedTab]]] = [:]
    @ObservationIgnored var sessionBackup: Task<Void, Never>?
    @ObservationIgnored var preloaded = Set<String>()
    /// Every open window's state, and the first one, which owns the Claude server.
    @ObservationIgnored var windows: [WeakBrowser] = []
    @ObservationIgnored var loaded = false
    /// Shannon: makes a window on a profile.
    @ObservationIgnored var openProfileWindow: ((String) -> Browser?)?
    /// Shannon: makes a window for web pages alone, there on the screen, filled before it shows.
    @ObservationIgnored var openPageWindow: ((CGRect, (Browser) -> Void) -> Void)?
    /// Which profile each project's Claude uses (Shannon's projects).
    @ObservationIgnored weak var profileKeeper: (any ProfileKeeper)?
    /// Shannon: a new session with this as its first message.
    @ObservationIgnored var askClaude: ((String, Browser) -> Void)?
    @ObservationIgnored var askedName: () -> String = { "Claude" }
    /// Shannon: an AI's own mark, by its id, this big.
    @ObservationIgnored var markOfAI: ((String, CGFloat) -> AnyView?)?
    /// Shannon: the chats to go back to from a new tab.
    @ObservationIgnored var pickUp: ((Browser) -> [RecentChat])?
    /// Shannon: what to do with a picture of this page, if it wants one.
    @ObservationIgnored var keepPicture: ((URL) -> ((Data) -> Void)?)?
    /// Shannon: opens a page a chat's program asked for.
    @ObservationIgnored var openPage: ((URL, ClaudeCaller) -> Bool)?
    /// Opens Settings (set by the windows, from SwiftUI's openSettings).
    @ObservationIgnored var openSettings: ((String) -> Void)?

    var openBrowsers: [Browser] { windows.compactMap(\.browser).filter { $0.window != nil } }

}

struct WeakBrowser {
    weak var browser: Browser?
}

/// One window: the profile it shows, and what's open or being done in it. Everything else is shared
/// through `AppState`.
@MainActor @Observable
final class Browser {
    let app: AppState
    var profiles: [Profile] {
        get { app.profiles }
        set { app.profiles = newValue }
    }
    private(set) var currentProfileID: String
    /// Bumped to ask the address bar to take focus.
    private(set) var addressFocusTick = 0
    /// A tab just opened for you: its page's field takes the keyboard as it appears.
    @ObservationIgnored var newTabID: BrowserTab.ID?
    /// The address bar's page, loading out of sight until Return (LoadingAhead.swift).
    @ObservationIgnored var ahead: Ahead?
    @ObservationIgnored var aheadTask: Task<Void, Never>?
    var sessions: [Session] {
        get { app.sessions }
        set { app.sessions = newValue }
    }
    /// A Claude tab the user is looking at in this window, shown in place of their own selected tab.
    var focusedClaudeTabID: BrowserTab.ID? {
        didSet { if focusedClaudeTabID != nil, seeing != nil { seeing = nil } }
    }
    /// A chat whose tabs are all on show here at once, in place of a page.
    private var seeing: Session.ID?
    var seen: Session.ID? {
        get { seeing.flatMap { id in claudeGroups.contains { $0.id == id } ? id : nil } }
        set { if seeing != newValue { seeing = newValue } }
    }
    /// Claude's pointer on the tab shown here, if that's one of Claude's.
    var pointer: ClaudePointer? { focusedClaudeTabID.flatMap { app.pointers[$0] } }
    /// The Library (history, bookmarks, downloads) over the window, on this list.
    var library: LibraryList?
    /// The "Add profile from Chrome" sheet; set to a Chrome folder name to preselect it.
    var importRequest: ImportRequest?
    var findVisible = false
    var findStep = FindStep()
    /// The tab held over this window's row, from here or from another window (TabPull).
    var tabDrag: TabDrag?
    /// Where its floating copy is, in the window.
    var tabPicture: CGRect = .zero
    /// Where the rows of tabs are, and the strip they're in (nil: no tabs on show), as the strip itself reports.
    @ObservationIgnored var tabRows: [TabRowPlace.Kind: TabRowPlace] = [:]
    @ObservationIgnored var tabStrip: CGRect?
    @ObservationIgnored var tabStripID: UUID?
    @ObservationIgnored var closingBatch: [ClosedTab]?
    /// The new or edit profile sheet.
    var profileEditor: ProfileEditRequest?
    /// The new or edit tab group sheet.
    var groupEditor: GroupEditRequest?
    var history: HistoryStore { app.history }
    var connector: ClaudeConnector { app.connector }
    /// The window showing this, once it's on screen.
    @ObservationIgnored weak var window: NSWindow?
    /// Taken by a window (the first browser is reused by the next window opened after its own closes).
    @ObservationIgnored var claimed = false
    /// Its window closed, but its views aren't gone yet: no other window takes it over before.
    @ObservationIgnored var closing = false
    /// Shannon keeps each window's profile and which of its tabs it's on, to open it the same way next time.
    @ObservationIgnored var onProfileChange: (() -> Void)?
    /// Shannon: whether the window has nothing but its web tabs.
    @ObservationIgnored var holdsOnlyTabs: (() -> Bool)?
    /// Shannon: the window's last web tab is gone. Returns whether the window goes too.
    @ObservationIgnored var onTabsGone: (() -> Bool)?
    /// The tabs this window has in profiles it's not in now, by profile (TabWindows.leaveSpace).
    @ObservationIgnored var parked: [String: Profile] = [:]
    @ObservationIgnored private var server: ClaudeServer?
    /// Called when a tab is chosen to be shown, so a host (Shannon) can bring the page forward.
    @ObservationIgnored var onShowPage: (() -> Void)?

    /// The first browser loads everything and starts the Claude server; later ones (other windows) only
    /// pick a profile.
    init(profileID: String? = nil) {
        app = AppState.shared
        currentProfileID = profileID ?? Atlast.defaults.string(forKey: "currentProfile") ?? "personal"
        app.windows.removeAll { $0.browser == nil }
        app.windows.append(WeakBrowser(browser: self))
        guard !app.loaded else {
            if !tabLists.contains(where: { $0.id == currentProfileID }) { currentProfileID = profiles[0].id }
            preload(currentProfile)
            return
        }
        app.loaded = true
        AdBlocking.shared.start()
        let saved: [ProfileRecord] = Atlast.read(Self.profilesFile) ?? []
        // The file used to hold only Chrome profiles; now it holds every profile, built-in ones included.
        let complete = Atlast.defaults.bool(forKey: Self.profilesComplete)
        let records = complete ? saved : ProfileRecord.builtIn.filter { own in !saved.contains { $0.id == own.id } } + saved
        app.profiles = (records.isEmpty ? [ProfileRecord.builtIn[0]] : records).map(Profile.init)
        profiles.forEach(restore)
        restoreSpaces()
        Atlast.defaults.removeObject(forKey: "closed.\(Profile.privateID)") // older versions noted private tabs there
        recoverLostTabs()
        scheduleSessionBackup()
        if !complete { saveProfiles() }
        preload(currentProfile)
        Task { await SignIns.recover(profiles) }
        let server = ClaudeServer(browser: self)
        server.start()
        self.server = server
        connector.refresh()
        // Part of the app, not something to set up: Claude Code gets Atlast's tools by itself.
        if !Atlast.isTestCopy, connector.code == .notConnected { connector.connectCode() }
    }

    // MARK: Windows

    /// The profile, or a window's own set of tabs, a tab of yours is in.
    func profile(holding tabID: BrowserTab.ID) -> Profile? {
        tabLists.first { $0.tabs.contains { $0.id == tabID } }
    }

    /// The newest page a chat opened for you, in any profile.
    func newestPage(openedFor chat: UUID) -> BrowserTab? {
        tabLists.flatMap(\.tabs)
            .filter { $0.opener?.chat.id == chat }
            .max { $0.opener!.at < $1.opener!.at }
    }

    /// One of your tabs, wherever it is: in the window whose tab it is, else here.
    func reveal(_ tab: BrowserTab) {
        guard let tabs = profile(holding: tab.id) else { return }
        let other = app.window(on: tabs) ?? app.openBrowsers.first { $0.parked[tabs.home.id] === tabs }
        if let other, other !== self { other.window?.makeKeyAndOrderFront(nil) }
        let browser = other ?? self
        browser.show(tabs)
        browser.select(tab)
    }

    /// Another window of a profile: on the profile's own tabs if there is one, else on any of its tabs.
    func window(showing profile: Profile) -> Browser? {
        let others = app.openBrowsers.filter { $0 !== self }
        return others.first { $0.currentProfile === profile } ?? others.first { $0.currentProfile.home === profile.home }
    }

    /// Shows a profile: here if this window has tabs in it, or if no window is on the profile's own; otherwise
    /// brings its window forward.
    func showProfile(_ profile: Profile) {
        if parked[profile.id] == nil, let other = window(showing: profile), other.currentProfile === profile || profile.tabs.isEmpty {
            if currentProfile.home !== profile { other.window?.makeKeyAndOrderFront(nil) }
        } else {
            switchProfile(profile)
        }
    }

    /// Whether each profile has its own window (Settings, General).
    static var ownWindows: Bool { Atlast.defaults.bool(forKey: Profile.ownWindowsKey) }

    /// The one way to another profile, for whatever takes you there: here, or with a window for each, in its own. Then
    /// this window never leaves its profile: every chat in it would seem to have gone to the other one, and its tabs to be
    /// lost. Returns the window the profile is in.
    @discardableResult
    func go(to profile: Profile) -> Browser {
        let profile = profile.home
        if currentProfile.home === profile { return self }
        guard Self.ownWindows, !profile.isPrivate else {
            showProfile(profile)
            return currentProfile.home === profile ? self : window(showing: profile) ?? self
        }
        guard let other = window(showing: profile) ?? app.openProfileWindow?(profile.id) else { showProfile(profile); return self }
        other.window?.makeKeyAndOrderFront(nil)
        return other
    }

    /// A profile in a window of its own (⌘` goes between windows). If it has one already, that one comes forward.
    func openInNewWindow(_ profile: Profile) {
        if let other = window(showing: profile) {
            other.window?.makeKeyAndOrderFront(nil)
        } else if currentProfile.home !== profile {
            app.openProfileWindow?(profile.id)?.window?.makeKeyAndOrderFront(nil)
        }
    }

    /// Whether any window is showing this Claude tab.
    func anyWindowWatching(_ id: BrowserTab.ID) -> Bool {
        app.openBrowsers.contains { $0.focusedClaudeTabID == id }
    }

    var currentProfile: Profile {
        profiles.first { $0.id == currentProfileID } ?? app.spaces.first { $0.id == currentProfileID }
            ?? app.privateProfile.flatMap { $0.id == currentProfileID ? $0 : nil } ?? profiles[0]
    }
    /// Whether only private tabs are on this site, so nothing about it is written.
    static func isPrivate(_ host: String) -> Bool {
        let app = AppState.shared
        func on(_ lists: [Profile]) -> Bool {
            lists.contains { $0.tabs.contains { ($0.webView.url ?? $0.url).flatMap(FaviconStore.key) == host } }
        }
        return on([app.privateProfile].compactMap { $0 } + app.spaces.filter(\.isPrivate))
            && !on(app.profiles + app.spaces.filter { !$0.isPrivate })
    }

    /// Every list of tabs: each profile's, then each window of its own, then private browsing's.
    var tabLists: [Profile] { profiles + app.spaces + [app.privateProfile].compactMap { $0 } }

    /// The selected tab's devices, when it's in device mode and no Claude tab is being watched.
    var canvas: DeviceCanvas? {
        guard focusedClaudeTab == nil, seen == nil, let tab = currentProfile.selectedTab else { return nil }
        if tab.pendingDevices {
            tab.pendingDevices = false
            openDevices(for: tab, in: currentProfile)
        }
        return tab.canvas
    }
    /// The page on show; none while a chat's tabs are all on show at once.
    var currentTab: BrowserTab? {
        guard seen == nil else { return nil }
        let tab = focusedClaudeTab ?? currentProfile.selectedTab
        tab?.activate()
        return tab
    }

    /// What the back, forward and reload buttons act on: a Claude tab being watched, the Devices
    /// canvas (its device in use stands for all of them), or the selected tab.
    var navTab: BrowserTab? {
        if let canvas { return canvas.leader?.tab }
        return currentTab
    }

    func goBack() { if let canvas { canvas.goBack() } else { currentTab?.webView.goBack() } }
    func goForward() { if let canvas { canvas.goForward() } else { currentTab?.webView.goForward() } }
    func reload() {
        if let canvas { return canvas.reload() }
        guard !retry(), let tab = currentTab else { return }
        // Reloaded again within a minute: what the site keeps on the Mac (its service worker, its cache) may be
        // what's stuck, as an old service worker left Facebook's Ads Manager on "Loading" for good. So this
        // time from scratch, as a first visit would be; the site sets itself up again.
        if let last = lastReload, last.tab == tab.id, last.host == tab.webView.url?.host(), Date.now.timeIntervalSince(last.at) < 60 {
            lastReload = nil
            Task { await Self.forgetServiceWorkers(of: tab.webView); tab.webView.reloadFromOrigin() }
        } else {
            lastReload = (tab.id, tab.webView.url?.host(), .now)
            tab.webView.reload()
        }
    }
    @ObservationIgnored private var lastReload: (tab: UUID, host: String?, at: Date)?

    /// The site's service workers go: the next load gets the site afresh.
    static func forgetServiceWorkers(of webView: WKWebView) async {
        guard let host = webView.url?.host() else { return }
        await forgetServiceWorkers(ofHost: host, in: webView.configuration.websiteDataStore)
    }

    /// Sites whose service worker, left from an earlier visit, keeps the next one from ever loading in Safari's
    /// engine: Facebook's (Ads Manager stays on "Loading your ad account" for good, even signed out and in again,
    /// as clearing cookies leaves it). Each visit to one of them starts without it; the site sets up a new one,
    /// which works for that visit. Reloading twice did the same for any site, but no one should have to know that.
    static let noLastServiceWorker = ["facebook.com"]

    static func startsWithoutServiceWorker(_ host: String) -> Bool { AdBlocking.covers(noLastServiceWorker, host.lowercased()) }

    static func forgetServiceWorkers(ofHost host: String, in store: WKWebsiteDataStore) async {
        let host = host.lowercased()
        let types: Set<String> = [WKWebsiteDataTypeServiceWorkerRegistrations]
        let records = await store.dataRecords(ofTypes: types)
        let site = records.filter { AdBlocking.covers([$0.displayName], host) }
        if !site.isEmpty { await store.removeData(ofTypes: types, for: site) }
    }
    /// A page that didn't open has nothing to reload: it's asked for again.
    private func retry() -> Bool {
        guard let tab = currentTab, let failure = tab.failure else { return false }
        tab.webView.load(URLRequest(url: failure.url))
        return true
    }
    func stopLoading() { if let canvas { canvas.stop() } else { currentTab?.webView.stopLoading() } }

    var focusedClaudeTab: BrowserTab? {
        guard let id = focusedClaudeTabID else { return nil }
        return sessions.lazy.flatMap(\.tabs).first { $0.id == id }
    }

    func session(owning tab: BrowserTab) -> Session? {
        sessions.first { $0.tabs.contains { $0.id == tab.id } }
    }

    func startSession() -> Session {
        let session = Session()
        sessions.append(session)
        return session
    }

    /// Watches one of Claude's tabs. It belongs to a profile, so the window goes to that profile: you
    /// never see a page signed in as someone else than the toolbar says.
    func focusClaudeTab(_ tab: BrowserTab) {
        if let profile = tab.profile, currentProfile.home !== profile {
            if let other = window(showing: profile) ?? (Self.ownWindows ? app.openProfileWindow?(profile.id) : nil) {
                other.window?.makeKeyAndOrderFront(nil)
                other.focusClaudeTab(tab)
                return
            }
            switchProfile(profile, remember: false)
        }
        // A page shows in one window at a time.
        for other in app.openBrowsers where other !== self && other.focusedClaudeTabID == tab.id { other.focusedClaudeTabID = nil }
        focusedClaudeTabID = tab.id
        onShowPage?()
    }

    /// Shows all of a chat's tabs at once.
    func see(_ session: Session) {
        focusedClaudeTabID = nil
        seen = session.id
        onShowPage?()
    }

    /// A chat's tabs that are signed in as the profile this window is in.
    func claudeTabs(of session: Session) -> [BrowserTab] {
        let home = currentProfile.home
        return session.tabs.filter { $0.profile === home }
    }

    /// The chats with tabs in this window's profile, in the order they started.
    var claudeGroups: [Session] { sessions.filter { !claudeTabs(of: $0).isEmpty } }

    /// A chat's tabs. Its Claude started again (or came back) is another session, and what the one before left open
    /// can still be here: the one at work.
    func claudeGroup(ofChat chat: UUID) -> Session? {
        let its = claudeGroups.filter { $0.chat?.id == chat }
        return its.last { $0.state != .ended } ?? its.last
    }

    /// How many of Claude's tabs your other profiles have.
    var claudeElsewhere: [(profile: Profile, count: Int, who: [Session])] {
        let home = currentProfile.home
        return profiles.compactMap { profile in
            guard profile !== home else { return nil }
            let who = sessions.filter { $0.tabs.contains { $0.profile === profile } }
            return who.isEmpty ? nil : (profile, who.flatMap(\.tabs).count { $0.profile === profile }, who)
        }
    }

    /// Closes what a chat opened in this window's profile.
    func closeClaudeTabs(of session: Session) { claudeTabs(of: session).forEach { close($0) }; seen = nil }

    /// They become your own tabs; Claude can no longer use them.
    func keepTabs(of session: Session) {
        let watching = focusedClaudeTabID
        for tab in claudeTabs(of: session) { takeOver(tab, select: tab.id == watching) }
        seen = nil
    }

    /// Shows the tab of the session that needs you, or else the most recent session's tab.
    func showClaudeTab() {
        let open = sessions.filter { !$0.tabs.isEmpty }
        let session = open.first { $0.question != nil } ?? open.last { !$0.isDone } ?? open.last
        if let tab = session?.activeTab { focusClaudeTab(tab) }
    }

    /// Opens a page for a chat, saying which. Back leaves the page open and returns to what you were doing.
    func openPage(_ url: URL, for opener: PageOpener?) -> BrowserTab {
        let tab = newTab(url: url)
        tab.opener = opener
        return tab
    }

    func leave(openedPage tab: BrowserTab) {
        let back = tab.opener?.goBack
        if let opener = tab.opener { tab.opener = PageOpener(chat: opener.chat, goBack: nil, at: opener.at) } // one step back, once
        back?()
    }

    /// Moves a Claude tab into the user's own tabs; Claude can no longer use it.
    func takeOver(_ tab: BrowserTab, select: Bool = true) {
        guard let session = session(owning: tab) else { return }
        session.tabs.removeAll { $0.id == tab.id }
        session.record("You took over \(tab.displayTitle)", inTab: false)
        tab.claudeRef = nil
        tab.delegate?.session = nil
        Offscreen.release(tab.webView)
        if focusedClaudeTabID == tab.id { focusedClaudeTabID = nil }
        if select { seen = nil }
        app.pointers[tab.id] = nil
        forgetIfEmpty(session)
        let target = go(to: tab.profile ?? currentProfile.home)
        if target !== self {
            tab.delegate?.profile = target.currentProfile
            tab.delegate?.home = target
        }
        target.insert(tab, in: target.currentProfile, select: select)
    }

    /// A chat that's gone, with nothing left open, goes too.
    func forgetIfEmpty(_ session: Session) {
        if session.state == .ended, session.tabs.isEmpty { sessions.removeAll { $0.id == session.id } }
    }

    func makeTab(in profile: Profile, session: Session? = nil, configuration: WKWebViewConfiguration? = nil) -> BrowserTab {
        let config = configuration ?? {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = profile.dataStore
            config.preferences.isElementFullscreenEnabled = true
            // The Web Inspector (Elements, Console, Network, Storage), and "Inspect Element" when you right-click.
            WebInspector.enable(config.preferences)
            #if DEBUG
            if Offscreen.testsStayAwake { Offscreen.keepAwake(config.preferences) }
            #endif
            Atlast.addPageFixes(to: config.userContentController)
            Atlast.siteFixes(config.preferences)
            Atlast.mediaLikeChrome(config.preferences)
            LoadingAhead.install(in: config.userContentController)
            MediaResume.install(in: config.userContentController)
            PlayerAnswers.install(in: config.userContentController)
            GameSounds.install(in: config.userContentController)
            if let ads = AdBlocking.shared.rules(inPrivate: profile.isPrivate) { config.userContentController.add(ads) }
            // Saved passwords and cards; in Claude's tabs only sign-ins, while Claude waits for you (Autofill).
            Autofill.install(in: config.userContentController)
            if session != nil {
                Offscreen.keepAwake(config.preferences)
                config.userContentController.addUserScript(WKUserScript(
                    source: Automation.consoleHook, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
                // Starts tracking DOM and network activity from the first byte, so Claude's reads never wait blind.
                config.userContentController.addUserScript(WKUserScript(
                    source: "{\n" + Automation.core + "}", injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
            }
            return config
        }()
        // A page-sized frame from the start: tabs loading in the background otherwise lay out at 0×0.
        let webView = PageView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800), configuration: config)
        webView.customUserAgent = Atlast.userAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true
        let tab = BrowserTab(webView: webView)
        let delegate = TabDelegate(browser: self, profile: profile, tab: tab)
        delegate.session = session
        tab.delegate = delegate
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        if session != nil { Offscreen.adopt(webView) }
        #if DEBUG
        // A copy being tested behind your windows still draws its pages.
        if Offscreen.testsStayAwake { Offscreen.setAwake(webView, true) }
        #endif
        return tab
    }

    func insert(_ tab: BrowserTab, in profile: Profile, after anchor: BrowserTab? = nil, select: Bool = true) {
        if let anchor, let index = profile.tabs.firstIndex(where: { $0.id == anchor.id }) {
            // Opened from a grouped tab, it joins that group, as in other browsers. From a pinned tab, it
            // goes first among the unpinned ones (pinned tabs always come first).
            if tab.groupID == nil { tab.groupID = anchor.groupID }
            let place = anchor.pinned ? (profile.tabs.firstIndex { !$0.pinned } ?? profile.tabs.count) : index + 1
            profile.tabs.insert(tab, at: place)
        } else {
            profile.tabs.append(tab)
        }
        if select { profile.selectedTabID = tab.id }
        save(profile)
    }

    @discardableResult
    func newTab(url: URL? = nil, in profile: Profile? = nil, select: Bool = true, after anchor: BrowserTab? = nil) -> BrowserTab {
        let profile = profile ?? currentProfile
        let tab = makeTab(in: profile)
        if select, url == nil { newTabID = tab.id }
        if select {
            tab.returnTo = profile.selectedTabID
            if profile === currentProfile { focusedClaudeTabID = nil; seen = nil } // it shows, even from one of Claude's tabs
        }
        insert(tab, in: profile, after: anchor, select: select)
        if select, profile === currentProfile { onShowPage?() }
        if let url {
            tab.webView.load(URLRequest(url: url))
        }
        return tab
    }

    /// `keep: false` leaves it out of ⌘⇧T (a blank tab that only started a download).
    func close(_ tab: BrowserTab, in profile: Profile? = nil, keep: Bool = true) {
        if let session = session(owning: tab) {
            Offscreen.release(tab.webView)
            tab.webView.shutDown()
            session.tabs.removeAll { $0.id == tab.id }
            app.pointers[tab.id] = nil
            let back = session.tabs.first { $0.id == tab.returnTo }?.id
            for browser in app.openBrowsers + [self] where browser.focusedClaudeTabID == tab.id { browser.focusedClaudeTabID = back }
            // Its last one: a tab it opens later mustn't bring them all up again over your page.
            for browser in app.openBrowsers + [self] where browser.seeing == session.id && browser.claudeTabs(of: session).isEmpty { browser.seen = nil }
            forgetIfEmpty(session)
            return
        }
        guard let profile = profile ?? self.profile(holding: tab.id),
              let index = profile.tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        if keep { remember(tab, at: index, in: profile) }
        Autofill.shared.navigated(tab.webView)
        tab.webView.shutDown()
        tab.canvas?.close()
        tab.canvas = nil
        profile.tabs.remove(at: index)
        if profile.selectedTabID == tab.id {
            if let back = tab.returnTo, profile.tabs.contains(where: { $0.id == back }) {
                profile.selectedTabID = back
            } else {
                profile.selectedTabID = profile.tabs.isEmpty ? nil : profile.tabs[min(index, profile.tabs.count - 1)].id
            }
        }
        save(profile)
        tabsGone(from: profile)
    }

    func closeCurrentTab() {
        if seen != nil { seen = nil; return }
        if let tab = currentTab { close(tab) } else { NSApp.keyWindow?.performClose(nil) }
    }

    func select(_ tab: BrowserTab) {
        onShowPage?()
        focusedClaudeTabID = nil
        seen = nil
        Autofill.shared.hide()
        // Leaving a tab for another forgets where it would have gone back to.
        if let leaving = currentProfile.selectedTab, leaving.id != tab.id { leaving.returnTo = nil }
        currentProfile.selectedTabID = tab.id
        save(currentProfile)
    }

    func closeOtherTabs(than tab: BrowserTab) {
        closeTogether(currentProfile.tabs.filter { $0.id != tab.id && !$0.pinned })
    }

    /// Puts the selected tab in device mode, or takes it out and brings the devices' page back to the tab.
    func toggleDevices() {
        focusedClaudeTabID = nil
        seen = nil
        let profile = currentProfile
        guard let tab = profile.selectedTab ?? (profile.tabs.isEmpty ? newTab() : nil) else { return }
        if let canvas = tab.canvas {
            let url = canvas.leader?.tab.url
            canvas.close()
            tab.canvas = nil
            if let url, tab.url != url { tab.pendingURL = nil; tab.webView.load(URLRequest(url: url)) }
        } else {
            tab.pendingDevices = false
            openDevices(for: tab, in: profile)
        }
        save(profile)
    }

    private func openDevices(for tab: BrowserTab, in profile: Profile) {
        let canvas = DeviceCanvas(profile: profile, url: tab.url ?? tab.pendingURL)
        // Keep the tab's saved address current as you browse on the devices.
        canvas.onNavigate = { [weak self, weak tab] in
            if let self, let profile = tab?.delegate?.profile { self.save(profile) }
        }
        tab.canvas = canvas
    }

    /// ⌘1–⌘8 pick that tab; ⌘9 always picks the last one, as in other browsers.
    func selectTab(number: Int) {
        let tabs = currentProfile.tabs
        guard !tabs.isEmpty, number > 0 else { return }
        select(number == 9 ? tabs[tabs.count - 1] : tabs[min(number, tabs.count) - 1])
    }

    func selectAdjacentTab(_ step: Int) {
        let tabs = currentProfile.tabs
        guard !tabs.isEmpty else { return }
        let index = tabs.firstIndex { $0.id == currentProfile.selectedTabID } ?? 0
        select(tabs[(index + step + tabs.count) % tabs.count])
    }

    /// Goes to a profile, on this window's own tabs in it (TabWindows.tabs(for:)).
    /// `remember: false` leaves the profile Shannon opens on next time as it was.
    func switchProfile(_ profile: Profile, remember: Bool = true) { show(tabs(for: profile), remember: remember) }

    /// Goes to a set of tabs no other window is on.
    func show(_ profile: Profile, remember: Bool = false) {
        let leaving = currentProfile
        focusedClaudeTabID = nil
        seen = nil
        if !leaving.isPrivate { beforePrivate = leaving.home.id }
        parked = parked.filter { $0.value !== profile }
        currentProfileID = profile.id
        if leaving !== profile { leaveSpace(leaving, for: profile) }
        // Private browsing is never what a window comes back in.
        if !profile.isPrivate {
            onProfileChange?()
            if remember { Atlast.defaults.set(profile.home.id, forKey: "currentProfile") }
        }
        preload(profile)
    }

    /// The profile the window was in before private browsing, to go back to when it ends.
    @ObservationIgnored var beforePrivate: String?

    /// ⌥⌘N: a private tab, in this window: private browsing starts if it hasn't.
    func newPrivateTab() {
        let profile = app.privateProfile ?? {
            let made = Profile(privateBrowsing: ())
            app.privateProfile = made
            return made
        }()
        if currentProfile.home !== profile { switchProfile(profile, remember: false) }
        _ = newTab()
    }

    /// Private tabs ran out: a window with none left goes back to where it was, and once no window has any,
    /// everything they kept goes.
    func endPrivateBrowsing() {
        guard let own = app.privateProfile else { return }
        let sets = [own] + app.spaces.filter { $0.owner === own }
        for tabs in sets where tabs.tabs.isEmpty {
            guard let browser = app.window(on: tabs) else { continue }
            browser.switchProfile(profiles.first { $0.id == browser.beforePrivate } ?? profiles[0], remember: false)
        }
        guard app.privateProfile === own, sets.allSatisfy(\.tabs.isEmpty) else { return }
        app.spaces.removeAll { $0.owner === own }
        app.closedTabs[own.id] = nil
        app.privateProfile = nil
        SiteAccess.shared.endPrivate()
        AdBlocking.shared.endPrivate()
        DownloadCenter.shared.forgetPrivate()
    }

    // MARK: Profiles

    private static let profilesFile = Atlast.support.appending(path: "profiles.json")
    private static let profilesComplete = "profiles.complete"

    private func saveProfiles() {
        Atlast.write(profiles.map(\.record), to: Self.profilesFile)
        Atlast.defaults.set(true, forKey: Self.profilesComplete)
    }

    /// A new, empty profile with its own sign-ins, history and bookmarks.
    @discardableResult
    func createProfile(name: String, color: UInt32) -> Profile {
        let id = "p-" + UUID().uuidString.prefix(8).lowercased()
        let profile = Profile(ProfileRecord(id: id, name: name, color: color, store: UUID()))
        profiles.append(profile)
        saveProfiles()
        return profile
    }

    func update(_ profile: Profile, name: String, color: UInt32) {
        profile.name = name
        profile.color = color
        saveProfiles()
    }

    /// Whether a name is already taken by another profile.
    func nameTaken(_ name: String, except profile: Profile? = nil) -> Bool {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        return profiles.contains { $0.id != profile?.id && $0.name.lowercased() == name }
    }

    func profile(forChrome chrome: ChromeProfile) -> Profile? {
        profiles.first { $0.chromeID == chrome.id }
    }

    /// The Atlast profile for a Chrome profile: created the first time with Chrome's name and colour.
    /// Importing again keeps whatever name and colour it has been given in Atlast since.
    func adopt(_ chrome: ChromeProfile) -> Profile {
        let profile = profile(forChrome: chrome) ?? {
            let id = "chrome-" + UUID().uuidString.prefix(8).lowercased()
            // Keep names distinct from the other profiles (Chrome's "Work" next to Atlast's own Work).
            let name = nameTaken(chrome.name) ? "\(chrome.name) (Chrome)" : chrome.name
            let profile = Profile(ProfileRecord(id: id, name: name, color: chrome.color, store: UUID(), chrome: chrome.id))
            profiles.append(profile)
            return profile
        }()
        let folder = Atlast.directory(for: profile.id)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let picture = chrome.picture {
            let target = folder.appending(path: "picture.png")
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.copyItem(at: picture, to: target)
            profile.picture = NSImage(contentsOf: target)
        }
        saveProfiles()
        return profile
    }

    /// Deletes a profile with its tabs, cookies, history, bookmarks and passwords. The last one stays.
    func remove(_ profile: Profile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }),
              let fallback = profiles.first(where: { $0.id != profile.id }) else { return }
        for browser in app.windows.compactMap(\.browser) where browser.currentProfile.home === profile { browser.switchProfile(fallback) }
        for space in app.spaces where space.owner === profile { mergeSpace(space) }
        for browser in app.windows.compactMap(\.browser) { browser.parked[profile.id] = nil }
        for tab in sessions.flatMap(\.tabs) where tab.profile === profile { close(tab) }
        for tab in profile.tabs {
            tab.webView.shutDown()
            tab.canvas?.close()
        }
        profile.tabs = []
        profiles.remove(at: index)
        saveProfiles()
        for kept in ["tabs.v2", "selected", "groups", "closed", "passwords.never", "cards.never"] { Atlast.defaults.removeObject(forKey: "\(kept).\(profile.id)") }
        app.closedTabs[profile.id] = nil
        history.forget(profile: profile.id)
        try? FileManager.default.removeItem(at: Atlast.directory(for: profile.id))
        let id = profile.id, store = profile.storeID
        Task.detached { PasswordVault.remove(profile: id) }
        Task {
            // The store can only go once its web views have been released.
            try? await Task.sleep(for: .seconds(2))
            try? await WKWebsiteDataStore.remove(forIdentifier: store)
        }
    }

    func go(_ text: String) {
        guard let url = Atlast.url(from: text) else { return }
        if takeAhead(for: url) { return }
        if let canvas {
            canvas.load(url)
        } else if let tab = currentTab {
            tab.webView.load(URLRequest(url: url))
        } else {
            newTab(url: url)
        }
    }

    func focusAddress() { addressFocusTick += 1 }

    func zoom(_ step: Double?) {
        if let canvas {
            switch step {
            case nil: canvas.fit()
            case let step? where step > 0: canvas.zoomIn()
            default: canvas.zoomOut()
            }
            return
        }
        guard let webView = currentTab?.webView else { return }
        webView.pageZoom = step.map { min(3, max(0.5, webView.pageZoom + $0)) } ?? 1
    }

    func save(_ profile: Profile) {
        guard !profile.isPrivate else { return }
        // A group goes when its last tab does.
        let used = Set(profile.tabs.compactMap(\.groupID))
        if profile.groups.contains(where: { !used.contains($0.id) }) { profile.groups.removeAll { !used.contains($0.id) } }
        let kept = profile.tabs.filter { $0.address != nil }
        let records = kept.map { tab in
            var record = ["url": tab.address!.absoluteString, "title": tab.displayTitle]
            if tab.canvas != nil || tab.pendingDevices { record["devices"] = "1" }
            if let group = tab.groupID { record["group"] = group }
            if tab.pinned { record["pinned"] = "1" }
            if let seconds = MediaResume.seconds(of: tab) { record["t"] = String(seconds) }
            return record
        }
        Atlast.defaults.set(records, forKey: "tabs.v2.\(profile.id)")
        Atlast.defaults.set(try? JSONEncoder().encode(profile.groups), forKey: "groups.\(profile.id)")
        scheduleSessionBackup()
        let selected = kept.firstIndex { $0.id == profile.selectedTabID } ?? 0
        Atlast.defaults.set(selected, forKey: "selected.\(profile.id)")
    }

    /// Restored tabs keep their place, title, group and pin. They load right after launch (see preload).
    func restore(_ profile: Profile) {
        let defaults = Atlast.defaults
        let records = defaults.array(forKey: "tabs.v2.\(profile.id)") as? [[String: String]]
            ?? (defaults.stringArray(forKey: "tabs.\(profile.id)") ?? []).map { ["url": $0, "title": ""] }
        restore(profile, records: records, groups: Atlast.read(key: "groups.\(profile.id)") ?? [], selected: defaults.integer(forKey: "selected.\(profile.id)"))
    }

    func restore(_ profile: Profile, records: [[String: String]], groups: [TabGroup], selected: Int) {
        for record in records {
            guard let string = record["url"], let url = URL(string: string) else { continue }
            let tab = makeTab(in: profile)
            tab.pendingURL = url
            if let seconds = record["t"].flatMap(Int.init) {
                tab.mediaTime = (url, seconds)
                if MediaResume.isYouTube(url) { tab.pendingURL = MediaResume.address(url, at: seconds) } else { tab.pendingSeek = seconds }
            }
            tab.pendingTitle = record["title"] ?? ""
            tab.pendingDevices = record["devices"] == "1"
            tab.groupID = record["group"]
            tab.pinned = record["pinned"] == "1"
            if tab.pinned { tab.groupID = nil }
            profile.tabs.append(tab)
        }
        keepPinsFirst(profile)
        profile.groups = groups
        let known = Set(profile.groups.map(\.id))
        for tab in profile.tabs where tab.groupID.map({ !known.contains($0) }) == true { tab.groupID = nil }
        if profile.tabs.indices.contains(selected) { profile.selectedTabID = profile.tabs[selected].id }
    }

    /// What `save` writes for a profile, for the session backup.
    func records(_ profile: Profile) -> [[String: String]] {
        Atlast.defaults.array(forKey: "tabs.v2.\(profile.id)") as? [[String: String]] ?? []
    }
}

