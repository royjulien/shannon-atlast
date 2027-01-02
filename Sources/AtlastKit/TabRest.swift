import Foundation
import WebKit

/// Whether one of an AI's tabs has to run as if on screen. One that opened 19 pages kept them all going at full speed
/// for as long as it worked, though it was only ever in one or two: the Mac had nothing left for a video. And an AI
/// thinks far longer than it clicks: one page with something moving on it takes a tenth of the graphics chip from a game.
enum TabRest: Equatable {
    /// It's in use, or was a moment ago.
    case awake
    /// Its AI works, but elsewhere: like a tab of yours you're not looking at. What it left going there still gets done.
    case slowed
    /// Its AI is done.
    case suspended

    /// A page that says it still loads is believed this long after its AI used it. Some never stop: they keep a request open.
    static let longestLoad: TimeInterval = 60

    /// `over`: its AI has been done for a while. `calling`: since when its AI has had something running; a tab used since
    /// then may be the one that's in the middle of it. One you're asked to sign in to rests as well: shown to you, a page
    /// runs as any of yours does.
    static func of(over: Bool, calling: Date?, used: Date, loading: Bool, now: Date, unusedFor wait: TimeInterval) -> TabRest {
        if over { return .suspended }
        if let calling, used >= calling { return .awake }
        let unused = now.timeIntervalSince(used)
        return unused > (loading ? max(wait, longestLoad) : wait) ? .slowed : .awake
    }
}

@MainActor extension BrowserTab {
    /// Its AI does something in it: awake for that, whatever it was.
    func wakeForUse() {
        lastUsed = .now
        guard Offscreen.isResting(webView) else { return }
        Offscreen.wake(webView)
        behind = true
        // Its page stopped meanwhile (TabDelegate).
        if delegate?.pendingReload == true, let url = pendingURL {
            delegate?.pendingReload = false
            pendingURL = nil
            webView.load(URLRequest(url: url))
        }
    }
}
