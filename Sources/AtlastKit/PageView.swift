import AppKit
import WebKit

/// A tab's page. It knows two things WebKit doesn't tell: whether you (or Shannon) asked for the page being loaded,
/// or the page there now did, and when you last used the page yourself.
final class PageView: WKWebView {
    /// The load under way was asked for here, not by the page.
    var isAsked: Bool { asked != nil }
    /// That load: another one that ends, or never arrives, says nothing about it.
    private var asked: Asked?
    private enum Asked { case now, load(WKNavigation) }
    private(set) var usedAt = Date.distantPast

    /// The address to show. A page can start going to your bank's and never arrive: with that address over it, what it
    /// draws would pass for the bank's. So until the new page is there, only an address you asked for shows.
    var shownURL: URL? {
        guard !isAsked, responds(to: Selector(("_committedURL"))) else { return url }
        return value(forKey: "_committedURL") as? URL
    }

    /// It arrived, or won't. Nil: whatever was under way is over.
    func settled(_ load: WKNavigation?) {
        if let load, case .load(let mine) = asked, mine !== load { return }
        asked = nil
    }

    private func asking(_ go: () -> WKNavigation?) -> WKNavigation? {
        let before = asked
        asked = .now // the address changes while it's being asked
        let started = go()
        asked = started.map(Asked.load) ?? before
        return started
    }

    override func load(_ request: URLRequest) -> WKNavigation? {
        // A file in an AI's tab can show the ones beside it or in its project, not any picture on this Mac.
        if let url = request.url, url.isFileURL, let session = (navigationDelegate as? TabDelegate)?.session {
            let (file, folder) = AIFiles.reach(url, folders: session.folders)
            return loadFileURL(file, allowingReadAccessTo: folder)
        }
        return asking { super.load(request) }
    }
    override func loadFileURL(_ url: URL, allowingReadAccessTo folder: URL) -> WKNavigation? { asking { super.loadFileURL(url, allowingReadAccessTo: folder) } }
    override func goBack() -> WKNavigation? { asking { super.goBack() } }
    override func goForward() -> WKNavigation? { asking { super.goForward() } }
    override func go(to item: WKBackForwardListItem) -> WKNavigation? { asking { super.go(to: item) } }
    override func reload() -> WKNavigation? { asking { super.reload() } }

    /// The page's own load, tried again: its address waits, as it did the first time.
    func loadForPage(_ request: URLRequest) { _ = super.load(request) }

    // MARK: Pop-ups and messages

    /// You clicked or typed in it a moment ago: what it opens now, you asked for.
    var isInUse: Bool { isInUse(within: 10) }
    func isInUse(within seconds: Double) -> Bool { Date.now.timeIntervalSince(usedAt) < seconds }
    /// What it opened, and said, since you last used it.
    private var opened = 0, said = 0
    private(set) var isSilenced = false

    private func used() {
        (usedAt, opened, said) = (.now, 0, 0)
        (navigationDelegate as? TabDelegate)?.used()
    }
    override func mouseDown(with event: NSEvent) { used(); super.mouseDown(with: event) }
    override func rightMouseDown(with event: NSEvent) { used(); super.rightMouseDown(with: event) }
    override func otherMouseDown(with event: NSEvent) { used(); super.otherMouseDown(with: event) }
    override func keyDown(with event: NSEvent) { used(); super.keyDown(with: event) }

    /// Whether it may open one more tab by itself.
    func mayOpenAlone() -> Bool { opened += 1; return opened <= 3 }

    /// One more message: whether to offer to stop them.
    func saysAgain() -> Bool { said += 1; return said > 2 }
    func silence() { isSilenced = true }
    func newPage() { (said, isSilenced) = (0, false) }
}
