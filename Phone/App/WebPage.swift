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
    @ObservationIgnored private(set) var webView: WKWebView?

    /// You were sent to a sign-in instead of what you opened.
    var asksSignIn: Bool { if let url, let first { Sight.isSignIn(url, title: title, from: first) } else { false } }

    func open(_ url: URL, isWide: Bool) {
        first = url
        self.url = url
        self.isWide = isWide
        let view = webView ?? make()
        problem = nil
        view.load(URLRequest(url: url))
    }

    private func make() -> WKWebView {
        let config = WKWebViewConfiguration()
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
    let page: WebPage
    func makeUIView(context: Context) -> UIView { let box = UIView(); put(in: box); return box }
    func updateUIView(_ box: UIView, context: Context) { put(in: box) }
    private func put(in box: UIView) {
        guard let view = page.webView, view.superview !== box else { return }
        view.frame = box.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(view)
    }
}
