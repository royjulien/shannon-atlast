import SwiftUI
import WebKit

/// A page the phone opens by itself, inside the app: no other app comes forward for a link in it.
@MainActor @Observable
final class WebPage: NSObject {
    private(set) var title = ""
    private(set) var url: URL?
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var problem: String?
    @ObservationIgnored private var first: URL?
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    /// Seen by the page's view: it's made once the sign-ins are there, after the view is.
    private(set) var webView: WKWebView?

    /// You were sent to a sign-in instead of what you opened.
    var asksSignIn: Bool { if let url, let first { Sight.isSignIn(url, title: title, from: first) } else { false } }

    /// Signed in as on your Mac, when it gives its sign-ins: they're there before the page is.
    func open(_ url: URL, isWide: Bool, signIns source: SignInSource?) {
        first = url
        self.url = url
        self.isWide = isWide
        self.source = source
        (problem, isLoading) = (nil, true)
        opening?.cancel()
        opening = Task {
            var store = WKWebsiteDataStore.default()
            if let source {
                let got = await source.ask(url, profile: nil)
                if Task.isCancelled { return }
                if got == nil, let host = url.host() { asked[SignedIn.site(of: host)] = true }
                profile = got?.profile ?? source.guess
                if let profile {
                    let place = source.place(of: profile)
                    if let got { await take(got, in: place) }
                    store = SignInShelf.store(place)
                }
            }
            if Task.isCancelled { return }
            make(store).load(URLRequest(url: url))
        }
    }

    @ObservationIgnored private var source: SignInSource?
    @ObservationIgnored private var profile: String?
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// The sites the Mac has given its sign-ins for, since this was opened: false when it had none, true also when it didn't answer in time.
    @ObservationIgnored private var asked: [String: Bool] = [:]
    /// The Mac has sign-ins for the page's site, as far as is known.
    var macHasSignIns: Bool { first?.host().map { asked[SignedIn.site(of: $0)] == true } ?? false }

    private func take(_ new: SignedIn, in place: UUID, anew: Bool = false) async {
        guard !new.site.isEmpty else { return }
        asked[new.site] = !new.cookies.isEmpty
        await SignInShelf.put(new, in: place, anew: anew)
    }

    /// You go on to another site: it's signed in there too, before anything is asked of it. One that didn't come in time
    /// isn't waited for again.
    private func signIn(to url: URL) async {
        guard let source, let profile, let host = url.host(), !Sight.isOnMac(url.absoluteString) else { return }
        let site = SignedIn.site(of: host)
        guard asked[site] == nil else { return }
        asked[site] = true
        if let new = await source.ask(url, profile: profile) { await take(new, in: source.place(of: profile)) }
    }

    /// It asks to sign in all the same: what the Mac has is put in place anew, and the page opened again. False when there's nothing to put.
    func signInAgain() async -> Bool {
        guard let source, let profile, let first, webView != nil, let new = await source.ask(first, profile: profile), !new.cookies.isEmpty, let webView else { return false }
        await take(new, in: source.place(of: profile), anew: true)
        webView.load(URLRequest(url: first))
        return true
    }

    private func make(_ store: WKWebsiteDataStore) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = self
        view.uiDelegate = self
        webView = view
        watches = [
            view.observe(\.title) { [weak self] view, _ in MainActor.assumeIsolated { self?.title = view.title ?? "" } },
            view.observe(\.url) { [weak self] view, _ in MainActor.assumeIsolated { if let url = view.url { self?.url = url } } },
            view.observe(\.isLoading) { [weak self] view, _ in MainActor.assumeIsolated { self?.isLoading = view.isLoading } },
            view.observe(\.canGoBack) { [weak self] view, _ in MainActor.assumeIsolated { self?.canGoBack = view.canGoBack } },
            view.observe(\.canGoForward) { [weak self] view, _ in MainActor.assumeIsolated { self?.canGoForward = view.canGoForward } },
        ]
        return view
    }

    func close() {
        opening?.cancel()
        source?.shelf.leave()
        (opening, source, profile, asked) = (nil, nil, nil, [:])
        watches = []
        webView?.stopLoading()
        webView?.pauseAllMediaPlayback()
        webView = nil
        (title, url, first, problem, isLoading, canGoBack, canGoForward) = ("", nil, nil, nil, false, false, false)
    }

    func back() { problem = nil; webView?.goBack() }
    func forward() { problem = nil; webView?.goForward() }
    func reload() {
        problem = nil
        if let webView, webView.url != nil { webView.reload() } else if let url { webView?.load(URLRequest(url: url)) }
    }
    func see(isWide: Bool) {
        self.isWide = isWide
        reload()
    }
    @ObservationIgnored private var isWide = false

    /// The sign-ins and what pages kept: they go when the Mac is disconnected.
    static func forgetEverything() {
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
        SignInShelf.forgetAll()
    }

    private func failed(_ error: any Error) {
        let error = error as NSError
        // Another page took its place, or something else took it over.
        if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) { return }
        problem = error.localizedDescription
    }
}

extension WebPage: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = isWide ? .desktop : .recommended
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return (.cancel, preferences) }
        guard scheme == "http" || scheme == "https" else {
            if ["about", "blob", "data"].contains(scheme) { return (.allow, preferences) }
            // Mail, a phone number, an app: only when you pressed it.
            if action.navigationType == .linkActivated { _ = await UIApplication.shared.open(url) }
            return (.cancel, preferences)
        }
        if action.targetFrame?.isMainFrame != false { await signIn(to: url) }
        // iOS would give a pressed link to another site to that site's app: loaded as if it were typed, it stays here.
        if action.navigationType == .linkActivated, action.targetFrame?.isMainFrame != false, url.host() != webView.url?.host() {
            webView.load(URLRequest(url: url))
            return (.cancel, preferences)
        }
        return (.allow, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if response.canShowMIMEType { return .allow }
        if response.isForMainFrame { problem = "This is a file to download. Open it in Safari." }
        return .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { problem = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { failed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    /// A window of its own has nowhere to go: it's the same one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") { webView.load(action.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async { _ = await ask(message, on: webView, cancels: false) }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool { await ask(message, on: webView, cancels: true) }

    private func ask(_ message: String, on view: UIView, cancels: Bool) async -> Bool {
        var top = view.window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        guard let top, !(top is UIAlertController) else { return false }
        return await withCheckedContinuation { done in
            let alert = UIAlertController(title: url?.host(), message: message, preferredStyle: .alert)
            if cancels { alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: false) }) }
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume(returning: true) })
            top.present(alert, animated: true)
        }
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
}

struct WebPageView: UIViewRepresentable {
    let view: WKWebView?
    func makeUIView(context: Context) -> UIView { let box = UIView(); put(in: box); return box }
    func updateUIView(_ box: UIView, context: Context) { put(in: box) }
    private func put(in box: UIView) {
        guard view?.superview !== box || view == nil else { return }
        box.subviews.forEach { $0.removeFromSuperview() }
        guard let view else { return }
        view.frame = box.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(view)
    }
}
