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
            start()
        }
    }

    /// Sites you let show ads, by host without "www.".
    private(set) var allowed: Set<String>
    /// Sites whose shield you clicked in a private tab: the other way round there, never written down, and
    /// forgotten with the last private tab.
    private(set) var flippedInPrivate: Set<String> = []
    /// The compiled list, once it's ready; added to every page. `privateRules` when private tabs have their own.
    private(set) var rules: WKContentRuleList?
    private var privateRules: WKContentRuleList?
    private var applying: Task<Void, Never>?

    private init() {
        enabled = Atlast.defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        allowed = Set(Atlast.defaults.stringArray(forKey: Self.allowedKey) ?? [])
    }

    /// At launch, and when it's turned on: the kept list at once, a fresh one when it's a week old. Off, nothing
    /// is fetched.
    func start() {
        Task {
            await apply()
            guard enabled else { return }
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

    nonisolated static func hosts(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && $0.contains(".") && !$0.contains(" ") }
    }

    /// The rules WebKit takes: each ad server blocked when a page on another site calls it, then the sites
    /// left alone undo all of it.
    nonisolated static func ruleList(hosts: [String], leftAlone: [String]) -> String {
        var rules: [[String: Any]] = hosts.map { host in
            let pattern = "^https?://([^/]+\\.)?" + NSRegularExpression.escapedPattern(for: host) + "[:/]"
            return ["trigger": ["url-filter": pattern, "load-type": ["third-party"]], "action": ["type": "block"]]
        }
        let sites = leftAlone.map { "*" + $0 }
        if !sites.isEmpty {
            rules.append(["trigger": ["url-filter": ".*", "if-domain": sites], "action": ["type": "ignore-previous-rules"]])
        }
        // The same text for the same list, whatever order Swift keeps keys in: that's how it's known to be compiled already.
        let data = (try? JSONSerialization.data(withJSONObject: rules, options: .sortedKeys)) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Compiles the list (when on) and puts it on every open page; new tabs take it in `makeTab`. One at a time,
    /// each with what's picked by then, and done when it returns.
    func apply() async {
        let before = applying
        let task = Task { await before?.value; await compileAndPut() }
        applying = task
        await task.value
    }

    private func compileAndPut() async {
        var compiled: WKContentRuleList?, forPrivate: WKContentRuleList?
        // Away from the window: it's thousands of lines.
        let made = !enabled ? nil : await Task.detached { [file, leftAlone = Self.neverOn + allowed.sorted()] () -> (hosts: [String], list: String, digest: String)? in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            let hosts = Self.hosts(in: text), list = Self.ruleList(hosts: hosts, leftAlone: leftAlone)
            return (hosts, list, SHA256.hash(data: Data(list.utf8)).map { String(format: "%02x", $0) }.joined())
        }.value
        if let (hosts, list, digest) = made {
            // The same list as last time is already compiled, on disk: compiling it again took the first seconds
            // after each launch.
            let store = WKContentRuleListStore.default()!
            if Atlast.defaults.string(forKey: "adRules.digest") == digest {
                compiled = try? await store.contentRuleList(forIdentifier: Self.identifier)
            }
            if compiled == nil {
                compiled = try? await store.compileContentRuleList(forIdentifier: Self.identifier, encodedContentRuleList: list)
                Atlast.defaults.set(compiled == nil ? nil : digest, forKey: "adRules.digest")
            }
            if !flippedInPrivate.isEmpty {
                let name = Self.identifier + "-private"
                let own = Self.ruleList(hosts: hosts, leftAlone: Self.neverOn + allowed(inPrivate: true).sorted())
                forPrivate = try? await store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: own)
                // It's in memory now; what you let through in private isn't left on disk.
                try? await store.removeContentRuleList(forIdentifier: name)
            }
        }
        let old = [rules, privateRules].compactMap { $0 }
        (rules, privateRules) = (compiled, forPrivate)
        for tab in AppState.shared.allTabs {
            let content = tab.webView.configuration.userContentController
            old.forEach(content.remove)
            if let list = rules(inPrivate: tab.isPrivate) { content.add(list) }
        }
    }

    /// The list a page takes, in a private tab or in any other.
    func rules(inPrivate secret: Bool) -> WKContentRuleList? { secret ? privateRules ?? rules : rules }

    /// Private browsing ended: what you let through there goes with it.
    func endPrivate() {
        guard !flippedInPrivate.isEmpty else { return }
        flippedInPrivate = []
        Task { await apply() }
    }

    // MARK: One site

    static func site(_ url: URL?) -> String? {
        guard let host = url?.host()?.lowercased(), url?.scheme?.hasPrefix("http") == true else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    func allowed(inPrivate secret: Bool) -> Set<String> { secret ? allowed.symmetricDifference(flippedInPrivate) : allowed }

    /// Whether ads are blocked on this page: on, and the site isn't one left alone or let through.
    func blocks(on url: URL?, inPrivate secret: Bool = false) -> Bool {
        guard enabled, rules != nil, let site = Self.site(url) else { return false }
        return !Self.covers(Self.neverOn, site) && !Self.covers(Array(allowed(inPrivate: secret)), site)
    }

    static func covers(_ sites: [String], _ host: String) -> Bool {
        sites.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// What letting `site` through, or blocking it again, changes: the site itself, or the ones that cover it now.
    static func toChange(for site: String, allowed: Set<String>) -> Set<String> {
        let covering = allowed.filter { covers([$0], site) }
        return covering.isEmpty ? [site] : covering
    }

    /// Lets the tab's site show its ads (it doesn't work without them), or blocks them there again; the page
    /// reloads. In a private tab only there, and nothing is written down.
    func toggle(_ tab: BrowserTab) {
        guard let site = Self.site(tab.address) else { return }
        let secret = tab.isPrivate, change = Self.toChange(for: site, allowed: allowed(inPrivate: secret))
        if secret {
            flippedInPrivate.formSymmetricDifference(change)
        } else {
            allowed.formSymmetricDifference(change)
            Atlast.defaults.set(allowed.sorted(), forKey: Self.allowedKey)
        }
        Task {
            await apply()
            tab.webView.reload()
        }
    }
}

extension AppState {
    /// Every page open: your tabs in every profile and window, the private ones, and Claude's.
    var allTabs: [BrowserTab] { (profiles + spaces + [privateProfile].compactMap { $0 }).flatMap(\.tabs) + sessions.flatMap(\.tabs) }
}

extension BrowserTab {
    var isPrivate: Bool { delegate?.profile?.isPrivate == true }
}

/// In the address bar while ads are blocked on the page: a shield. Click to let this site show its ads.
struct AdShield: View {
    let tab: BrowserTab
    private var blocking: AdBlocking { .shared }

    var body: some View {
        if let site = AdBlocking.site(tab.address), blocking.enabled, blocking.rules != nil,
           !AdBlocking.covers(AdBlocking.neverOn, site) {
            let on = blocking.blocks(on: tab.address, inPrivate: tab.isPrivate)
            LookIcon(on ? "shield.lefthalf.filled" : "shield.slash", on ? "Ads blocked on \(site). Click if the site doesn’t work without them" : "Ads allowed on \(site). Click to block them again",
                     size: 12) { blocking.toggle(tab) }
        }
    }
}
