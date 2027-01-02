#if DEBUG
import AppKit
import WebKit

/// Measures page loads, to see where the time goes: WebKit alone, WebKit with everything Shannon adds to
/// a page, and WebKit with ads and trackers blocked. Each load is cold (a fresh, empty website store), in a
/// window off screen that WebKit treats as visible. Debug builds only (the `bench` debug command).
@MainActor
enum AtlastBench {
    enum Variant: String, CaseIterable { case plain, shannon, blocked }

    struct Result: Encodable {
        let site: String
        let variant: String
        let round: Int
        /// From load() to the navigation finishing, as the app sees it.
        let finishMs: Double?
        /// The page's own timing: first byte, first paint, DOM ready, load event.
        let ttfbMs: Double?
        let fcpMs: Double?
        let domReadyMs: Double?
        let loadMs: Double?
        let requests: Int?
        let kilobytes: Double?
        let error: String?
        /// What the page showed: its title, how much text, and whether it talks about an ad blocker.
        let title: String?
        let textLength: Int?
        let blockerWall: Bool?
    }

    static func run(sites: [URL], rounds: Int, blockList: String?, output: URL, variants only: [Variant] = Variant.allCases) {
        Task { @MainActor in
            var rules: WKContentRuleList?
            if let blockList {
                rules = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "atlast-bench", encodedContentRuleList: blockList)
            }
            var results: [Result] = []
            for round in 0...rounds { // round 0 warms DNS and is left out
                let variants = rotated(only, by: round)
                for site in sites {
                    for variant in variants {
                        if variant == .blocked && rules == nil { continue }
                        let r = await load(site, variant: variant, rules: rules, round: round)
                        if round > 0 { results.append(r) }
                        let encoder = JSONEncoder()
                        encoder.outputFormatting = .prettyPrinted
                        try? encoder.encode(results).write(to: output)
                    }
                }
            }
            try? "done".write(to: output.appendingPathExtension("done"), atomically: true, encoding: .utf8)
        }
    }

    private static func rotated<T>(_ a: [T], by n: Int) -> [T] { Array(a[(n % a.count)...] + a[..<(n % a.count)]) }

    private static let window: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 1280, height: 860), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.ignoresMouseEvents = true
        w.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 860))
        w.orderBack(nil)
        return w
    }()

    private static func load(_ url: URL, variant: Variant, rules: WKContentRuleList?, round: Int) async -> Result {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.isElementFullscreenEnabled = true
        Offscreen.keepAwake(config.preferences)
        switch variant {
        case .plain: break
        case .shannon:
            Atlast.addPageFixes(to: config.userContentController)
            Atlast.siteFixes(config.preferences)
            Atlast.mediaLikeChrome(config.preferences)
            Autofill.install(in: config.userContentController)
        case .blocked:
            if let rules { config.userContentController.add(rules) }
        }
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 860), configuration: config)
        view.customUserAgent = Atlast.userAgent
        Offscreen.setAwake(view, true)
        window.contentView?.addSubview(view)
        defer {
            view.stopLoading()
            view.removeFromSuperview()
            if variant == .shannon { config.userContentController.removeAllScriptMessageHandlers() }
        }
        let watcher = Watcher()
        view.navigationDelegate = watcher
        let start = Date()
        view.load(URLRequest(url: url))
        let finished = await watcher.wait(timeout: 25)
        let finishMs = finished ? Date().timeIntervalSince(start) * 1000 : nil
        // Give late paint entries a beat, then read the page's own timing.
        try? await Task.sleep(for: .milliseconds(300))
        let timing = try? await view.callAsyncJavaScript("""
            const n = performance.getEntriesByType('navigation')[0] || {};
            const p = performance.getEntriesByType('paint').find(e => e.name === 'first-contentful-paint');
            const r = performance.getEntriesByType('resource');
            return [n.responseStart || 0, p ? p.startTime : 0, n.domContentLoadedEventEnd || 0, n.loadEventEnd || 0,
                    r.length, r.reduce((s, e) => s + (e.transferSize || 0), 0) + (n.transferSize || 0)];
            """, arguments: [:], in: nil, contentWorld: .defaultClient) as? [Double]
        let seen = try? await view.callAsyncJavaScript("""
            const t = (document.body && document.body.innerText) || '';
            return [document.title, t.length, /ad.?block|disable your ad|turn off your ad|allowlist|whitelist this site|ads help us/i.test(t)];
            """, arguments: [:], in: nil, contentWorld: .defaultClient) as? [Any]
        func ms(_ i: Int) -> Double? { timing.flatMap { $0.count > i && $0[i] > 0 ? $0[i] : nil } }
        return Result(site: url.host() ?? url.absoluteString, variant: variant.rawValue, round: round,
                      finishMs: finishMs, ttfbMs: ms(0), fcpMs: ms(1), domReadyMs: ms(2), loadMs: ms(3),
                      requests: timing.map { Int($0[4]) }, kilobytes: timing.map { $0[5] / 1024 },
                      error: finished ? watcher.error : (watcher.error ?? "timeout"),
                      title: seen?.first as? String, textLength: (seen?.dropFirst().first as? NSNumber)?.intValue,
                      blockerWall: (seen?.last as? NSNumber)?.boolValue)
    }

    private final class Watcher: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Bool, Never>?
        private var done: Bool?
        var error: String?

        func wait(timeout: TimeInterval) async -> Bool {
            if let done { return done }
            return await withCheckedContinuation { c in
                continuation = c
                DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(false) }
            }
        }

        private func finish(_ ok: Bool) {
            guard done == nil else { return }
            done = ok
            continuation?.resume(returning: ok)
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            self.error = error.localizedDescription; finish(true)
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            self.error = error.localizedDescription; finish(false)
        }
    }
}
#endif
