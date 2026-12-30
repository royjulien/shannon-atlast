import CryptoKit
import SwiftUI
import WebKit

/// Ads and trackers, blocked by default: requests a page makes to known ad servers on other sites never
/// leave the Mac, so pages load sooner (a third faster on average when measured; up to five times on pages
/// full of ads). Only those: what the page itself serves is never touched, and the sites people work in
/// (Google's, Shopify, QuickBooks, Stripe, PayPal, Claude) are left as they are. The shield in the address bar
/// says which it is on every site, and turns it round for that site alone, which is remembered.
///
/// The list of ad servers is Peter Lowe's (pgl.yoyo.org), fetched from its author once a week and kept on
/// the Mac; it isn't shipped with the app.
@MainActor @Observable
final class AdBlocking {
    static let shared = AdBlocking()

    static let enabledKey = "blockAds"
    static let choicesKey = "adsChosen"
    private static let listURL = URL(string: "https://pgl.yoyo.org/adservers/serverlist.php?hostformat=nohtml&showintro=0&mimetype=plaintext")!
    private static let identifier = "atlast-ads"
    private var file: URL { Atlast.support.appending(path: "adservers.txt") }

    /// Sites left alone unless you say otherwise: where people work, pay and sign in. Blocking there gains little
    /// and a broken dashboard or checkout costs a lot. A site counts with its subdomains.
    nonisolated static let neverOn = [
        "google.com", "youtube.com", "gmail.com", "googleadservices.com", "doubleclick.net",
        "shopify.com", "myshopify.com", "shop.app", "intuit.com", "quickbooks.com",
        "stripe.com", "paypal.com", "apple.com", "icloud.com", "microsoft.com", "live.com", "office.com",
        "claude.ai", "anthropic.com", "claudeusercontent.com", "github.com", "amazon.com", "aws.amazon.com",
        "facebook.com", "instagram.com", "linkedin.com", "x.com", "netflix.com", "hulu.com", "spotify.com", "tiktok.com",
    ]
    /// On the list of ad servers, but it's how banks, shops and sign-in pages tell you from a thief: a page that can't
    /// ask them may take you for one, and turn down the right password.
    nonisolated static let neverBlocked = [
        "online-metrix.net", "iesnare.com", "iovation.com", "fpjs.io", "fptls.com", "sift.com", "siftscience.com", "kount.net", "forter.com",
        "signifyd.com", "riskified.com", "px-cdn.net", "px-cloud.net", "perimeterx.net", "datadome.co", "captcha-delivery.com",
        "arkoselabs.com", "funcaptcha.com", "hcaptcha.com", "recaptcha.net", "maxmind.com", "mmapiws.com", "castle.io", "seondf.com",
    ]

    var enabled: Bool {
        didSet {
            Atlast.defaults.set(enabled, forKey: Self.enabledKey)
            start()
        }
    }

    /// What you chose with the shield, by host without "www.": blocked there, or not.
    private(set) var choices: [String: Bool]
    /// What you chose in a private tab: only there, never written down, and forgotten with the last private tab.
    private(set) var privateChoices: [String: Bool] = [:]
    /// The compiled list, once it's ready; added to every page. `privateRules` when private tabs have their own.
    private(set) var rules: WKContentRuleList?
    private var privateRules: WKContentRuleList?
    private var applying: Task<Void, Never>?
    /// Whether the list has been looked for since launch: until then the shield says what's chosen.
    private var settled = false

    private init() {
        enabled = Atlast.defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        choices = Atlast.defaults.dictionary(forKey: Self.choicesKey) as? [String: Bool]
            // Until 0.2.47 it only said where ads were let through.
            ?? Dictionary((Atlast.defaults.stringArray(forKey: "adsAllowedOn") ?? []).map { ($0, false) }) { a, _ in a }
    }

    /// Whether any site at all has its ads blocked: otherwise nothing is fetched.
    private var wanted: Bool { enabled || choices.values.contains(true) || privateChoices.values.contains(true) }

    /// At launch, and when it's turned on: the kept list at once, a fresh one when it's a week old.
    func start() {
        Task {
            await apply()
            guard wanted else { return }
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
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && $0.contains(".") && !$0.contains(" ") && !covers(neverBlocked, $0) }
    }

    /// The rules WebKit takes, where the last word counts: each ad server blocked when a page on another site calls it
    /// (when it's on), undone on the sites left alone, then your own choices, a site before its subdomains.
    nonisolated static func ruleList(hosts: [String], enabled: Bool, choices: [String: Bool]) -> String {
        func block(on sites: [String]? = nil) -> [[String: Any]] {
            hosts.map { host in
                var trigger: [String: Any] = ["url-filter": "^https?://([^/]+\\.)?" + NSRegularExpression.escapedPattern(for: host) + "[:/]", "load-type": ["third-party"]]
                if let sites { trigger["if-domain"] = sites }
                return ["trigger": trigger, "action": ["type": "block"]]
            }
        }
        func leaveAlone(_ sites: [String]) -> [String: Any] { ["trigger": ["url-filter": ".*", "if-domain": sites], "action": ["type": "ignore-previous-rules"]] }
        var rules = enabled ? block() + [leaveAlone(neverOn.map { "*" + $0 })] : []
        for (_, same) in Dictionary(grouping: choices, by: { $0.key.split(separator: ".").count }).sorted(by: { $0.key < $1.key }) {
            let sites = { (on: Bool) in same.filter { $0.value == on }.map { "*" + $0.key }.sorted() }
            if !sites(false).isEmpty { rules.append(leaveAlone(sites(false))) }
            if !sites(true).isEmpty { rules += block(on: sites(true)) }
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
        let made = !wanted ? nil : await Task.detached { [file, enabled, choices] () -> (hosts: [String], list: String, digest: String)? in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            let hosts = Self.hosts(in: text), list = Self.ruleList(hosts: hosts, enabled: enabled, choices: choices)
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
            if !privateChoices.isEmpty {
                let name = Self.identifier + "-private"
                let own = Self.ruleList(hosts: hosts, enabled: enabled, choices: choices(inPrivate: true))
                forPrivate = try? await store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: own)
                // It's in memory now; what you let through in private isn't left on disk.
                try? await store.removeContentRuleList(forIdentifier: name)
            }
        }
        let old = [rules, privateRules].compactMap { $0 }
        (rules, privateRules) = (compiled, forPrivate)
        settled = true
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
        guard !privateChoices.isEmpty else { return }
        privateChoices = [:]
        Task { await apply() }
    }

    // MARK: One site

    static func site(_ url: URL?) -> String? {
        guard let host = url?.host()?.lowercased(), url?.scheme?.hasPrefix("http") == true else { return nil }
        return host.withoutWWW
    }

    func choices(inPrivate secret: Bool) -> [String: Bool] { secret ? choices.merging(privateChoices) { $1 } : choices }

    /// What you chose for the site, or else for the nearest one it's part of; or else what goes for every site.
    nonisolated static func blocks(on site: String, enabled: Bool, choices: [String: Bool]) -> Bool {
        var part = site[...]
        while true {
            if let chosen = choices[String(part)] { return chosen }
            guard let dot = part.firstIndex(of: ".") else { return enabled && !covers(neverOn, site) }
            part = part[part.index(after: dot)...]
        }
    }

    /// The choices with this one, kept only if it changes anything there: back as it was, a site follows the setting again.
    nonisolated static func choosing(_ on: Bool, for site: String, in own: [String: Bool], over rest: [String: Bool] = [:], enabled: Bool) -> [String: Bool] {
        var own = own
        own[site] = nil
        if blocks(on: site, enabled: enabled, choices: rest.merging(own) { $1 }) != on { own[site] = on }
        return own
    }

    /// Whether ads are blocked on this page.
    func blocks(on url: URL?, inPrivate secret: Bool = false) -> Bool {
        guard !settled || rules(inPrivate: secret) != nil, let site = Self.site(url) else { return false }
        return Self.blocks(on: site, enabled: enabled, choices: choices(inPrivate: secret))
    }

    nonisolated static func covers(_ sites: [String], _ host: String) -> Bool {
        sites.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Turns it round for the tab's site and no other, and loads the page again. In a private tab only there, and
    /// nothing is written down.
    func toggle(_ tab: BrowserTab) {
        guard let site = Self.site(tab.address) else { return }
        let secret = tab.isPrivate, on = !blocks(on: tab.address, inPrivate: secret)
        if secret {
            privateChoices = Self.choosing(on, for: site, in: privateChoices, over: choices, enabled: enabled)
        } else {
            choices = Self.choosing(on, for: site, in: choices, enabled: enabled)
            Atlast.defaults.set(choices, forKey: Self.choicesKey)
        }
        Task {
            await apply()
            // Off everywhere else, the list was never fetched.
            if on, rules(inPrivate: secret) == nil { await refresh() }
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

/// In the address bar of every site: a shield, with a line through it where ads aren't blocked. Click to turn it round
/// for this site.
struct AdShield: View {
    let tab: BrowserTab
    private var blocking: AdBlocking { .shared }

    var body: some View {
        if let site = AdBlocking.site(tab.address) {
            let on = blocking.blocks(on: tab.address, inPrivate: tab.isPrivate)
            LookIcon(on ? "shield.lefthalf.filled" : "shield.slash", on ? "Ads blocked on \(site). Click if the site doesn’t work without them" : "Ads allowed on \(site). Click to block them",
                     size: 12) { blocking.toggle(tab) }
        }
    }
}
