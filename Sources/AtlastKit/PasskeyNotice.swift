import SwiftUI
import WebKit

/// Passkeys can't work in Shannon until Apple grants it the entitlement browsers get (see `Atlast.passkeys`),
/// so pages are told there are none. A site that asks for one anyway (Facebook's "Use passkey") would just
/// do nothing when you click: instead a card on the page says why, and what to do.
@MainActor @Observable
final class PasskeyNotice: NSObject, WKScriptMessageHandler {
    static let shared = PasskeyNotice()
    static let world = WKContentWorld.world(name: "atlast-passkey")

    /// The pages that asked, with the site they asked on: the card goes once the page is on another site.
    private var askedOn: [ObjectIdentifier: String] = [:]

    func asked(_ page: WKWebView) -> Bool {
        guard let site = askedOn[ObjectIdentifier(page)] else { return false }
        return page.url?.host() == site
    }

    func dismiss(_ page: WKWebView) { askedOn[ObjectIdentifier(page)] = nil }
    func debugAsk(_ page: WKWebView) { askedOn[ObjectIdentifier(page)] = page.url?.host() }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard message.frameInfo.isMainFrame || message.webView?.url?.host() != nil, let page = message.webView,
                  let site = page.url?.host() else { return }
            askedOn[ObjectIdentifier(page)] = site
        }
    }
}

struct PasskeyCard: View {
    let page: WKWebView

    var body: some View {
        PageQuestion(symbol: "person.badge.key", title: "Passkeys don’t work in Shannon yet",
                     detail: "Pick another way on this page, like your password or a code. Or do this step in Safari.",
                     close: ("Close", { PasskeyNotice.shared.dismiss(page) })) {
            Button("Open in Safari") {
                guard let url = page.url else { return }
                if let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
                    OtherApp.open(url, in: safari)
                }
                PasskeyNotice.shared.dismiss(page)
            }
            Button("OK") { PasskeyNotice.shared.dismiss(page) }.buttonStyle(.look(.main))
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
