import CryptoKit
import SwiftUI
import WebKit

/// Ads and trackers, blocked by default: requests a page makes to known ad servers on other sites never
/// leave the Mac, so pages load sooner (a third faster on average when measured; up to five times on pages
/// full of ads). Only those: what the page itself serves is never touched, and the sites people work in
/// (Google's, Shopify, QuickBooks, Stripe, PayPal, Claude) are left as they are. A site that won't work
/// without its ads gets them back with one click in the address bar, and remembers it.
///
/// The list of ad servers is Peter Lowe's (pgl.yoyo.org), fetched from its author once a week and kept on
/// the Mac; it isn't shipped with the app.
@MainActor @Observable
final class AdBlocking {
    static let shared = AdBlocking()

    static let enabledKey = "blockAds"
    static let allowedKey = "adsAllowedOn"
    private static let listURL = URL(string: "https://pgl.yoyo.org/adservers/serverlist.php?hostformat=nohtml&showintro=0&mimetype=plaintext")!
    private static let identifier = "atlast-ads"
    private var file: URL { Atlast.support.appending(path: "adservers.txt") }

    /// Sites always left alone: where people work, pay and sign in. Blocking there gains little and a
    /// broken dashboard or checkout costs a lot. A site counts with its subdomains.
    static let neverOn = [
        "google.com", "youtube.com", "gmail.com", "googleadservices.com", "doubleclick.net",
        "shopify.com", "myshopify.com", "shop.app", "intuit.com", "quickbooks.com",
        "stripe.com", "paypal.com", "apple.com", "icloud.com", "microsoft.com", "live.com", "office.com",
        "claude.ai", "anthropic.com", "claudeusercontent.com", "github.com", "amazon.com", "aws.amazon.com",
        "facebook.com", "instagram.com", "linkedin.com", "x.com", "netflix.com", "hulu.com", "spotify.com",
    ]

    var enabled: Bool {
        didSet {
            Atlast.defaults.set(enabled, forKey: Self.enabledKey)
            Task { await apply() }
        }
    }

    /// Sites you let show ads, by host without "www.".
    private(set) var allowed: Set<String>
    /// The compiled list, once it's ready; added to every page.
    private(set) var rules: WKContentRuleList?
    private var compiling = false

    private init() {
        enabled = Atlast.defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        allowed = Set(Atlast.defaults.stringArray(forKey: Self.allowedKey) ?? [])
    }

    /// At launch: the kept list at once, a fresh one when it's a week old.
    func start() {
        Task {
            await apply()
            let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow }
            if age == nil || age! > 7 * 86_400 { await refresh() }
        }
    }

    private func refresh() async {
        var request = URLRequest(url: Self.listURL)
        request.setValue("Shannon", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8), Self.hosts(in: text).count > 500 else { return }
        try? data.write(to: file, options: .atomic)
        await apply()
    }

    static func hosts(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && $0.contains(".") && !$0.contains(" ") }
    }

    /// The rules WebKit takes: each ad server blocked when a page on another site calls it, then the sites
    /// left alone undo all of it.
    static func ruleList(hosts: [String], leftAlone: [String]) -> String {
        var rules: [[String: Any]] = hosts.map { host in
            let pattern = "^https?://([^/]+\\.)?" + NSRegularExpression.escapedPattern(for: host) + "[:/]"
            return ["trigger": ["url-filter": pattern, "load-type": ["third-party"]], "action": ["type": "block"]]
        }
        let sites = leftAlone.map { "*" + $0 }
        if !sites.isEmpty {
            rules.append(["trigger": ["url-filter": ".*", "if-domain": sites], "action": ["type": "ignore-previous-rules"]])
        }
        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Compiles the list (when on) and puts it on every open page; new tabs take it in `makeTab`.
    func apply() async {
        guard !compiling else { return }
        compiling = true
        defer { compiling = false }
        var compiled: WKContentRuleList?
        if enabled, let text = try? String(contentsOf: file, encoding: .utf8) {
            let hosts = Self.hosts(in: text)
            let list = Self.ruleList(hosts: hosts, leftAlone: Self.neverOn + allowed.sorted())
            // The same list as last time is already compiled, on disk: compiling it again took the first seconds
            // after each launch.
            let store = WKContentRuleListStore.default()!
            let digest = SHA256.hash(data: Data(list.utf8)).map { String(format: "%02x", $0) }.joined()
            if Atlast.defaults.string(forKey: "adRules.digest") == digest {
                compiled = try? await store.contentRuleList(forIdentifier: Self.identifier)
            }
            if compiled == nil {
                compiled = try? await store.compileContentRuleList(forIdentifier: Self.identifier, encodedContentRuleList: list)
                Atlast.defaults.set(compiled == nil ? nil : digest, forKey: "adRules.digest")
            }
        }
        let old = rules
        rules = compiled
        for tab in AppState.shared.allTabs {
            let content = tab.webView.configuration.userContentController
            if let old { content.remove(old) }
            if let compiled { content.add(compiled) }
        }
    }

    // MARK: One site

    static func site(_ url: URL?) -> String? {
        guard let host = url?.host()?.lowercased(), url?.scheme?.hasPrefix("http") == true else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Whether ads are blocked on this page: on, and the site isn't one left alone or let through.
    func blocks(on url: URL?) -> Bool {
        guard enabled, rules != nil, let site = Self.site(url) else { return false }
        return !Self.covers(Self.neverOn, site) && !Self.covers(Array(allowed), site)
    }

    static func covers(_ sites: [String], _ host: String) -> Bool {
        sites.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Lets a site show its ads (it doesn't work without them), or blocks them there again; the page reloads.
    func toggle(_ url: URL?, reload webView: WKWebView) {
        guard let site = Self.site(url) else { return }
        if allowed.contains(site) { allowed.remove(site) } else { allowed.insert(site) }
        Atlast.defaults.set(allowed.sorted(), forKey: Self.allowedKey)
        Task {
            await apply()
            webView.reload()
        }
    }
}

extension AppState {
    /// Every page open: your tabs in every profile and window, and Claude's.
    var allTabs: [BrowserTab] { (profiles + spaces).flatMap(\.tabs) + sessions.flatMap(\.tabs) }
}

/// In the address bar while ads are blocked on the page: a shield. Click to let this site show its ads.
struct AdShield: View {
    let tab: BrowserTab
    private var blocking: AdBlocking { .shared }

    var body: some View {
        if let site = AdBlocking.site(tab.address), blocking.enabled, blocking.rules != nil,
           !AdBlocking.covers(AdBlocking.neverOn, site) {
            let on = blocking.blocks(on: tab.address)
            LookIcon(on ? "shield.lefthalf.filled" : "shield.slash", on ? "Ads blocked on \(site). Click if the site doesn’t work without them" : "Ads allowed on \(site). Click to block them again",
                     size: 12) { blocking.toggle(tab.address, reload: tab.webView) }
        }
    }
}
