import SwiftUI
import WebKit

/// Passkeys can't work in Shannon until Apple grants it the entitlement browsers get (see `Atlast.passkeys`),
/// so pages are told there are none. A site that asks for one anyway (Facebook's "Use passkey") would just
/// do nothing when you click: instead a card on the page says why, and what to do.
@MainActor @Observable
final class PasskeyNotice: NSObject, WKScriptMessageHandler {
    static let shared = PasskeyNotice()

    /// The pages that asked, with the site they asked on: the card goes once the page is on another site.
    private var askedOn: [ObjectIdentifier: String] = [:]

    func asked(_ page: WKWebView) -> Bool {
        guard let site = askedOn[ObjectIdentifier(page)] else { return false }
        return page.url?.host() == site
    }

    func dismiss(_ page: WKWebView) { askedOn[ObjectIdentifier(page)] = nil }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard message.frameInfo.isMainFrame || message.webView?.url?.host() != nil, let page = message.webView,
                  let site = page.url?.host() else { return }
            withAnimation(.spring(duration: 0.35)) { askedOn[ObjectIdentifier(page)] = site }
        }
    }
}

struct PasskeyCard: View {
    let page: WKWebView

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "person.badge.key.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Passkeys don’t work in Shannon yet").font(.system(size: 14, weight: .semibold))
                    Text("Choose another way to confirm it’s you on this page, like your password or a code. Or finish this step in Safari.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                LookIcon("xmark", "Close", size: 11) { PasskeyNotice.shared.dismiss(page) }
            }
            HStack {
                Spacer()
                Button("Open in Safari") {
                    guard let url = page.url else { return }
                    if let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
                        OtherApp.open(url, in: safari)
                    }
                    PasskeyNotice.shared.dismiss(page)
                }
                .buttonStyle(.look(.plain, height: 28))
                Button("OK") { PasskeyNotice.shared.dismiss(page) }.buttonStyle(.look(.main, height: 28))
            }
        }
        .padding(14)
        .frame(width: 320)
        .pageCard()
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
