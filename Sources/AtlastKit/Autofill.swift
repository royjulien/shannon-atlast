import AppKit
import SwiftUI
import WebKit

/// A card saved on this Mac (imported from Chrome). Kept in the keychain with the passwords.
struct SavedCard: Codable, Sendable, Hashable {
    var id = UUID().uuidString
    let name: String
    let number: String
    let month: Int
    let year: Int
    let nickname: String
    let lastUsed: Date?

    var summary: CardSummary {
        CardSummary(id: id, name: name, last4: String(number.suffix(4)), network: CardSummary.network(of: number),
                    month: month, year: year, nickname: nickname, lastUsed: lastUsed)
    }
}

/// What the field menu shows of a card, without its number: kept in a plain file so the menu can show it
/// before Touch ID, the way Chrome and Safari do.
struct CardSummary: Codable, Sendable, Hashable {
    let id: String
    let name: String
    let last4: String
    let network: String
    let month: Int
    let year: Int
    let nickname: String
    let lastUsed: Date?

    static func network(of number: String) -> String {
        switch number {
        case let n where n.hasPrefix("4"): "Visa"
        case let n where ["51", "52", "53", "54", "55", "22", "23", "24", "25", "26", "27"].contains(String(n.prefix(2))): "Mastercard"
        case let n where n.hasPrefix("34") || n.hasPrefix("37"): "Amex"
        case let n where n.hasPrefix("6011") || n.hasPrefix("65"): "Discover"
        default: "Card"
        }
    }
}

/// A saved password's site and username, without the password: the menu under a sign-in field lists
/// these before Touch ID, as Chrome does (Chrome keeps usernames unencrypted too).
struct SavedLogin: Codable, Sendable, Hashable {
    let site: String
    let username: String
    let lastUsed: Date?
    var host: String { URL(string: site)?.host() ?? site }

    /// Whether it goes in a page of this kind of address: one saved on a secure page never goes in a page that isn't,
    /// where whoever runs the Wi-Fi reads along, or wrote the page.
    func fits(scheme: String) -> Bool {
        switch URL(string: site)?.host() == nil ? "https" : URL(string: site)?.scheme?.lowercased() {
        case "https": scheme == "https"
        case "http": scheme == "https" || scheme == "http"
        default: false // an app's, say
        }
    }
}

extension [SavedLogin] {
    /// The ones for a site ("google.com"), last used first.
    func on(_ site: String) -> [SavedLogin] {
        filter { $0.host.site == site }.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
    }

    /// In the order the menu shows them: the account the page names, then the ones of this very address, then the rest of
    /// the site's. One account saved at several of its addresses is there once: this address's, else the last used. A name
    /// that isn't an email address ("support") can be someone else's at another address, so those stay.
    func ordered(at host: String, named: Set<String> = []) -> [SavedLogin] {
        func rank(_ login: SavedLogin) -> Int { named.contains(login.username.lowercased()) ? 0 : login.host == host ? 1 : 2 }
        var seen = Set<String>()
        return [true, false].flatMap { here in filter { ($0.host == host) == here }.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) } }
            .filter { login in
                let name = login.username.lowercased()
                return seen.insert(name.contains("@") ? name : name + "\n" + login.host).inserted
            }
            .enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

enum SavedLogins {
    private static func file(_ profile: String) -> URL { Atlast.directory(for: profile).appending(path: "logins.json") }

    /// nil when the profile's passwords were imported before this list existed.
    static func read(profile: String) -> [SavedLogin]? { Atlast.read(file(profile)) }

    static func write(_ logins: [SavedLogin], profile: String) { Atlast.write(logins, to: file(profile)) }
}

enum CardVault {
    private static func file(_ profile: String) -> URL { Atlast.directory(for: profile).appending(path: "cards.json") }

    static func save(_ cards: [SavedCard], profile: String) throws {
        try PasswordVault.store(cards, service: PasswordVault.cards, profile: profile)
        Atlast.write(cards.map(\.summary), to: file(profile))
    }

    /// Adds a browser's cards to the ones saved, which stay; one that's in both takes the browser's date and name.
    static func add(_ new: [SavedCard], profile: String) throws {
        try save(merge(new, into: all(profile: profile)), profile: profile)
    }

    static func merge(_ new: [SavedCard], into saved: [SavedCard]) -> [SavedCard] {
        var seen = Set<String>()
        return (new + saved).filter { seen.insert($0.number.filter(\.isNumber)).inserted }
    }

    /// To change them: when they can't be read, that's not the same as none, and saving then would lose them all.
    static func all(profile: String) throws -> [SavedCard] { try PasswordVault.read(service: PasswordVault.cards, profile: profile) ?? [] }
    static func load(profile: String) -> [SavedCard] { (try? all(profile: profile)) ?? [] }

    static func summaries(profile: String) -> [CardSummary] { Atlast.read(file(profile)) ?? [] }
}

/// Clicking a sign-in or card field shows the saved accounts or cards for it in a small menu under the
/// field; choosing one asks for Touch ID (or the Mac password), then fills the form.
///
/// The page never sees any of it: the script runs in its own content world, and nothing is filled until
/// the user has chosen and confirmed. In Claude's tabs only while Claude waits for you (to sign in, say),
/// never for cards, and a password filled there is taken out again when Claude goes on, so Claude never
/// reads one.
@MainActor
final class Autofill: NSObject, WKScriptMessageHandler {
    static let shared = Autofill()
    static let world = WKContentWorld.world(name: "atlast-autofill")

    static func install(in content: WKUserContentController) {
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        content.add(shared, contentWorld: world, name: "atlastAutofill")
    }

    enum Option: Hashable {
        case login(SavedLogin)
        /// Only Chrome has it: its password is read from there when chosen.
        case chrome(SavedLogin)
        case card(CardSummary)
        /// Nothing saved here or in Chrome: the Mac's own Passwords app may have it.
        case passwordsApp(String)
        /// Passwords imported before the list of usernames existed: one Touch ID writes it.
        case unlock(String)
        /// Something typed in a field of that name before: filled as it is, no Touch ID.
        case entry(FormEntry)
        /// An AI ran code in this page, which could read what's filled in: not before it's loaded again.
        case reload

        var isEntry: Bool { if case .entry = self { true } else { false } }
        var login: SavedLogin? { switch self { case .login(let login), .chrome(let login): login; default: nil } }
    }

    private struct Field {
        let id = UUID()
        weak var webView: WKWebView?
        let frame: WKFrameInfo
        let card: Bool
        let profile: String
        let host: String
        let scheme: String
        let port: Int
        /// The very page it's in: as its script names it, and as counted here.
        let page: String
        let pages: Int
        /// What the AI had asked you, in one of its tabs.
        let question: UUID?
        /// The field on screen.
        let anchor: NSRect
        /// The email addresses the page shows beside a password field: whose password it asks for.
        var named: Set<String> = []
        var password: Bool
        /// Its name, which what was typed in it is kept under.
        var key = ""
    }

    private var field: Field?
    private var all: [Option] = []
    /// What was typed in this field before (see `FormEntries`), offered after the accounts.
    private var entries: [FormEntry] = []
    private var typed = ""
    private(set) var options: [Option] = []
    private(set) var highlighted = -1
    /// The one the arrow keys went to: scrolled to. The pointer moves nothing.
    private(set) var arrowed: Int?
    /// Another list than before: it starts at its top.
    private(set) var list = UUID()
    /// The address of the page's field.
    var host: String { field?.host ?? "" }
    var menuVisible: Bool { menu.visible }
    var menuPicture: Data? { menu.picture() }
    /// For the debug channel: where the menu and its field are.
    var menuPlace: String { menu.place }
    private let menu = AutofillMenu()
    /// Frames that said they hold card fields, by web view: payment forms often split the number, the
    /// date and the code across frames.
    private var cardFrames: [ObjectIdentifier: [WKFrameInfo]] = [:]
    private var verifiedAt: Date?
    /// Web views whose page has card fields, an AI's too.
    private var paying: Set<ObjectIdentifier> = []

    /// Whether the page asks for a password, a code or a card: whoever is typing there isn't done.
    func asksForMore(_ webView: WKWebView) async -> Bool {
        if paying.contains(ObjectIdentifier(webView)) { return true }
        do {
            return try await webView.callAsyncJavaScript("return !!(window.__atlastAutofill && window.__atlastAutofill.asksForMore())",
                                                         arguments: [:], in: nil, contentWorld: Self.world) as? Bool ?? false
        } catch { return true } // it's going somewhere else
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String,
              let webView = message.webView else { return }
        if type == "cards-here" { paying.insert(ObjectIdentifier(webView)) }
        // A Claude tab: only while Claude is waiting for you there, and only sign-ins. But a card you typed there yourself is
        // yours to keep, whoever sends it.
        if let session = Self.session(of: webView), !(type == "card" && body["hand"] as? Bool == true), type != "sent" {
            guard session.state == .needsYou, session.question != nil, !["cards-here", "card", "entries"].contains(type), body["kind"] as? String != "card" else { return }
        }
        switch type {
        case "cards-here":
            var frames = cardFrames[ObjectIdentifier(webView), default: []]
            frames.append(message.frameInfo)
            cardFrames[ObjectIdentifier(webView)] = Array(frames.suffix(12))
        case "show": show(body, frame: message.frameInfo, in: webView)
        case "input":
            guard let field, field.webView === webView else { return }
            filter(body["value"] as? String ?? "", password: field.password)
        case "key": key(body["key"] as? String ?? "")
        case "hide": if field?.webView === webView { hide() }
        // Signing in: what was typed, and whether it worked (see PasswordSaver).
        case "credentials":
            if let profile = Self.profile(of: webView) {
                PasswordSaver.shared.captured(body, frame: message.frameInfo, in: webView, profile: profile)
            }
        case "username": PasswordSaver.shared.username(body["username"] as? String ?? "", frame: message.frameInfo)
        // Paying: what's in the card fields, and that something was sent (see CardSaver). Only from secure pages.
        case "card":
            guard message.frameInfo.securityOrigin.protocol == "https" || Atlast.isTestCopy, Self.profile(of: webView) != nil,
                  let fields = body["card"] as? [String: Any] else { return }
            CardSaver.shared.typed(fields, in: webView)
        case "sent": if let profile = Self.profile(of: webView) { CardSaver.shared.sent(webView, profile: profile) }
        // A form was sent: what was typed in it, to offer again (see FormEntries).
        case "entries":
            guard let profile = Self.profile(of: webView), let fields = body["fields"] as? [[String]] else { return }
            let host = message.frameInfo.securityOrigin.host
            guard !host.isEmpty else { return }
            let typed = fields.prefix(40).compactMap { $0.count == 2 ? (field: $0[0], value: $0[1]) : nil }
            let site = host.site
            Task.detached { FormEntries.record(typed, site: site, profile: profile) }
        case "gone": PasswordSaver.shared.succeeded(webView)
        case "page":
            if message.frameInfo.isMainFrame {
                PasswordSaver.shared.pageLoaded(webView, asksForPassword: body["password"] as? Bool ?? false)
            }
        default: break
        }
    }

    // MARK: Showing

    private func show(_ body: [String: Any], frame: WKFrameInfo, in webView: WKWebView) {
        guard let window = webView.window, window.isKeyWindow || Atlast.isTestCopy,
              let profile = Self.profile(of: webView) else { return }
        let host = frame.securityOrigin.host
        let card = body["kind"] as? String == "card"
        let entryOnly = body["kind"] as? String == "entry"
        guard !host.isEmpty, let anchor = anchor(body, frame: frame, in: webView) else { return }
        // Card numbers only go to secure pages.
        if card && frame.securityOrigin.protocol != "https" && !Atlast.isTestCopy { return }

        let key = body["key"] as? String ?? ""
        let password = body["field"] as? String == "password"
        if card || password || key.isEmpty {
            entries = []
        } else {
            FormEntries.importChromeOnce(profile: profile, chromeID: AppState.shared.profiles.first { $0.id == profile }?.chromeID)
            entries = FormEntries.all(profile: profile)
        }
        var reach = GuestCode.Reach.none
        if !entryOnly, let tab = Self.tab(of: webView) {
            // From here on the tab is yours, until you answer: the AI neither acts nor reads in it.
            tab.delegate?.session?.held.insert(tab.id)
            reach = tab.guestCode.reach(on: host.site)
        }
        let scheme = frame.securityOrigin.protocol
        if entryOnly {
            all = []
        } else if reach != .none {
            guard reach == .untilReload else { return hide() }
            let any = card ? !CardVault.summaries(profile: profile).isEmpty
                : SavedLogins.read(profile: profile).map { $0.on(host.site).contains { $0.fits(scheme: scheme) } } ?? PasswordVault.exists(profile: profile)
            guard any else { return hide() }
            (all, entries) = ([.reload], [])
        } else if card {
            all = CardVault.summaries(profile: profile)
                .sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
                .map(Option.card)
        } else if let logins = SavedLogins.read(profile: profile) {
            all = logins.on(host.site).filter { $0.fits(scheme: scheme) }.map(Option.login)
        } else {
            all = PasswordVault.exists(profile: profile) ? [.unlock(host)] : []
        }
        field = Field(webView: webView, frame: frame, card: card, profile: profile, host: host, scheme: scheme, port: frame.securityOrigin.port,
                      page: body["page"] as? String ?? "", pages: Self.tab(of: webView)?.guestCode.pages ?? 0, question: Self.session(of: webView)?.question?.id, anchor: anchor,
                      named: Set((body["named"] as? [String] ?? []).map { $0.lowercased() }), password: password, key: key)
        filter(body["value"] as? String ?? "", password: password)
        if !card && !entryOnly && reach == .none { addFromChrome() }
    }

    /// Adds the accounts only Chrome has, after Atlast's own. With none anywhere, a password field offers
    /// the Passwords app (other fields don't: many an email field isn't for signing in).
    private func addFromChrome() {
        guard let field, let profile = AppState.shared.profiles.first(where: { $0.id == field.profile }) else { return }
        Task {
            let site = field.host.site
            let saved = SavedLogins.read(profile: field.profile) ?? []
            let chrome = await ChromePasswords.shared.logins(profile: profile, site: site, except: saved)
            guard self.field?.id == field.id else { return } // another field by now
            let fit = chrome.filter { $0.fits(scheme: field.scheme) }
            all += fit.map(Option.chrome)
            // Kept back because this page isn't secure, it isn't "nothing saved".
            let keptBack = fit.count < chrome.count || saved.on(site).contains { !$0.fits(scheme: field.scheme) }
            if all.isEmpty, field.password, !keptBack { all = [.passwordsApp(field.host)] }
            guard !all.isEmpty || !entries.isEmpty else { return }
            filter(typed, password: field.password)
        }
    }

    /// Narrows the accounts to the ones starting with what's typed in the username field.
    private func filter(_ typed: String, password: Bool) {
        guard let field, let window = field.webView?.window else { return hide() }
        self.typed = typed
        let text = typed.lowercased()
        options = arranged(all, field).filter { option in
            guard let name = option.login?.username.lowercased(), !password, !text.isEmpty else { return true }
            return name.hasPrefix(text) && name != text
        }
        let usernames = Set(options.compactMap { ($0.login?.username).map(FormEntries.same) })
        options += FormEntries.suggestions(entries, field: field.key, site: field.host.site, typed: typed)
            .filter { !usernames.contains(FormEntries.same($0.value)) }.map(Option.entry)
        // Typing in the password field puts the menu away.
        if options.isEmpty || (password && !typed.isEmpty) { return hide(keepField: true) }
        highlighted = min(highlighted, options.count - 1)
        arrowed = nil
        list = UUID()
        menu.show(self, below: field.anchor, in: window)
        sync()
    }

    /// Accounts in the menu's order, one row for each; anything else as it is.
    private func arranged(_ all: [Option], _ field: Field) -> [Option] {
        let byLogin = Dictionary(all.compactMap { option in option.login.map { ($0, option) } }, uniquingKeysWith: { mine, _ in mine })
        return byLogin.isEmpty ? all : Array(byLogin.keys).ordered(at: field.host, named: field.named).compactMap { byLogin[$0] }
    }

    /// The field on screen.
    private func anchor(_ body: [String: Any], frame: WKFrameInfo, in webView: WKWebView) -> NSRect? {
        guard let window = webView.window else { return nil }
        let scale = webView.pageZoom * webView.magnification
        let width = (body["width"] as? Double ?? 240) * scale, height = (body["height"] as? Double ?? 0) * scale
        if frame.isMainFrame, let left = body["left"] as? Double, let bottom = body["bottom"] as? Double {
            let point = NSPoint(x: left * scale, y: webView.isFlipped ? bottom * scale : webView.bounds.height - bottom * scale)
            let screen = window.convertPoint(toScreen: webView.convert(point, to: nil))
            return NSRect(x: screen.x, y: screen.y, width: width, height: height)
        }
        // In a frame, the field's place is worked out from the click on it.
        guard let dx = body["dx"] as? Double, let dy = body["dy"] as? Double else { return nil }
        let mouse = NSEvent.mouseLocation
        return NSRect(x: mouse.x + dx * scale, y: mouse.y - dy * scale, width: width, height: height)
    }

    func hide() { hide(keepField: false) }

    private func hide(keepField: Bool) {
        menu.hide()
        if !keepField { field = nil }
        highlighted = -1
        sync()
    }

    /// Tells the page script whether the menu is up, so it passes arrows and Return here.
    private func sync() {
        guard let field, let webView = field.webView else { return }
        let shown = menu.visible
        Task { await run("window.__atlastAutofill && window.__atlastAutofill.state(shown, highlighted)", ["shown": shown, "highlighted": highlighted], in: webView, field.frame) }
    }

    /// One of the page script's steps, in a frame.
    private func run(_ step: String, _ values: [String: Any], in webView: WKWebView, _ frame: WKFrameInfo) async {
        _ = try? await webView.callAsyncJavaScript(step, arguments: values, in: frame, contentWorld: Self.world)
    }

    private func key(_ key: String) {
        guard menu.visible, !options.isEmpty else { return }
        switch key {
        case "ArrowDown": highlighted = (highlighted + 1) % options.count
        case "ArrowUp": highlighted = highlighted <= 0 ? options.count - 1 : highlighted - 1
        case "Enter": if highlighted >= 0 { choose(highlighted) }; return
        case "Escape": hide(keepField: true); return
        default: return
        }
        arrowed = highlighted
        menu.refresh(self)
        sync()
    }

    /// The page moved on, or another tab is showing: the menu goes.
    func navigated(_ webView: WKWebView) {
        cardFrames[ObjectIdentifier(webView)] = nil
        paying.remove(ObjectIdentifier(webView))
        CardSaver.shared.left(webView)
        if field?.webView === webView || field?.webView == nil { hide() }
    }

    func hover(_ index: Int) {
        guard highlighted != index else { return }
        highlighted = index
        arrowed = nil
        menu.refresh(self)
        sync()
    }

    /// The × on an entry: forgotten, here and wherever it was typed.
    func forget(_ index: Int) {
        guard let field, options.indices.contains(index), case .entry(let entry) = options[index] else { return }
        FormEntries.remove(entry, profile: field.profile)
        entries = FormEntries.all(profile: field.profile)
        filter(typed, password: field.password)
    }

    // MARK: Filling

    func choose(_ index: Int) {
        // The second click of a double-click lands on the menu the first one opened: that's not choosing.
        guard let field, let webView = field.webView, options.indices.contains(index), menu.settled else { return }
        let option = options[index]
        hide()
        Task {
            let profile = field.profile
            switch option {
            case .unlock:
                guard await verify("see your saved passwords for \(field.host)") else { return }
                guard let passwords = await PasswordVault.away({ try PasswordVault.load(profile: profile) }) else { return }
                SavedLogins.write(passwords.map(\.login), profile: profile)
                verifiedAt = Date()
                // Back to the field, now with its accounts.
                reshow(field)

            case .login(let login):
                guard await verify("fill your password on \(field.host)") else { return }
                guard let saved = await PasswordVault.away({ try PasswordVault.load(profile: profile) })?
                    .first(where: { $0.site == login.site && $0.username == login.username }) else { return }
                await fill(saved.username, saved.password, in: field)

            case .chrome(let login):
                guard await verify("fill your password on \(field.host)"),
                      let source = AppState.shared.profiles.first(where: { $0.id == profile }) else { return }
                do {
                    guard let password = try await ChromePasswords.shared.password(for: login, profile: source) else { return }
                    await fill(login.username, password, in: field)
                } catch {
                    PasswordVault.report(error)
                }

            case .passwordsApp:
                MacPasswords.open()

            case .reload:
                webView.reload()

            case .entry(let entry):
                let site = field.host.site
                Task.detached { FormEntries.record([(entry.field, entry.value)], site: site, profile: profile) }
                await run("return window.__atlastAutofill.fillEntry(value)", ["value": entry.value], in: webView, field.frame)

            case .card(let summary):
                guard await verify("fill your \(summary.network) ending in \(summary.last4) on \(field.host)"), Self.mayFill(field) else { return }
                let cards = await Task.detached { CardVault.load(profile: profile) }.value
                guard let card = cards.first(where: { $0.id == summary.id }), Self.mayFill(field) else { return }
                let values: [String: Any] = ["name": card.name, "number": card.number, "month": card.month, "year": card.year]
                // The field's frame, and frames from the same place that hold the rest of the card form.
                let origin = field.frame.securityOrigin
                var frames = [field.frame]
                frames += (cardFrames[ObjectIdentifier(webView)] ?? []).filter {
                    $0.securityOrigin.host == origin.host && $0.securityOrigin.protocol == origin.protocol && $0.securityOrigin.port == origin.port
                }
                for frame in frames { await run("return window.__atlastAutofill.fillCard(card, at)", ["card": values, "at": Self.place(field)], in: webView, frame) }
            }
        }
    }

    private func fill(_ username: String, _ password: String, in field: Field) async {
        guard let webView = field.webView, Self.mayFill(field) else { return }
        if Self.session(of: webView) != nil { filledForClaude.append(Filled(webView: webView, frame: field.frame)) }
        await run("return window.__atlastAutofill.fillLogin(username, password, at, forAI)",
                  ["username": username, "password": password, "at": Self.place(field), "forAI": Self.session(of: webView) != nil], in: webView, field.frame)
    }

    /// Asked right before anything secret goes in: while your Mac checked it was you, the question may have been answered
    /// and the AI gone on, or its code come into the page.
    private static func mayFill(_ field: Field) -> Bool {
        guard let webView = field.webView, let tab = tab(of: webView) else { return field.webView != nil }
        guard tab.guestCode.reach(on: field.host.site) == .none, tab.guestCode.pages == field.pages else { return false }
        return tab.delegate?.session.map { $0.question?.id == field.question && $0.isYours(tab) } ?? true
    }

    /// Where the field is, for the page's script to check it still is.
    private static func place(_ field: Field) -> [String: String] {
        ["page": field.page, "protocol": field.scheme + ":", "hostname": field.host, "port": field.port > 0 ? String(field.port) : ""]
    }

    /// After unlocking, the menu comes back under the same field.
    private func reshow(_ old: Field) {
        guard let webView = old.webView, let logins = SavedLogins.read(profile: old.profile) else { return }
        all = logins.on(old.host.site).filter { $0.fits(scheme: old.scheme) }.map(Option.login)
        field = Field(webView: webView, frame: old.frame, card: false, profile: old.profile, host: old.host, scheme: old.scheme, port: old.port,
                      page: old.page, pages: old.pages, question: old.question,
                      anchor: old.anchor, named: old.named, password: old.password)
        filter("", password: false)
        addFromChrome()
    }

    /// Touch ID or the Mac password; right after unlocking the list, choosing doesn't ask again.
    private func verify(_ reason: String) async -> Bool {
        if let verifiedAt, Date().timeIntervalSince(verifiedAt) < 30 {
            self.verifiedAt = nil
            return true
        }
        #if DEBUG
        if Atlast.isTestCopy, ProcessInfo.processInfo.environment["ATLAST_AUTOFILL_NOAUTH"] != nil { return true }
        #endif
        return await PasswordVault.verify(reason)
    }

    /// The Claude session a tab belongs to, if it's one of Claude's.
    private static func session(of webView: WKWebView) -> Session? { (webView.navigationDelegate as? TabDelegate)?.session }

    private static func tab(of webView: WKWebView) -> BrowserTab? { (webView.navigationDelegate as? TabDelegate)?.tab }

    /// Passwords you filled in Claude's tabs while it waited for you.
    private struct Filled { weak var webView: WKWebView?; let frame: WKFrameInfo }
    private var filledForClaude: [Filled] = []

    /// Claude goes on: any password filled for it that's still in a field (the sign-in didn't go through, or
    /// wasn't sent) is emptied, so Claude can't read it.
    func claudeGoesOn(_ session: Session) {
        hide()
        let mine = filledForClaude.filter { $0.webView.flatMap(Self.session(of:)) === session }
        filledForClaude.removeAll { entry in entry.webView == nil || mine.contains { $0.frame === entry.frame } }
        for entry in mine {
            guard let webView = entry.webView else { continue }
            webView.callAsyncJavaScript("window.__atlastAutofill && window.__atlastAutofill.clearPasswords()",
                                        arguments: [:], in: entry.frame, in: Self.world) { _ in }
        }
    }

    private static func profile(of webView: WKWebView) -> String? {
        let store = webView.configuration.websiteDataStore
        return AppState.shared.profiles.first { $0.dataStore === store || $0.dataStore.identifier == store.identifier }?.id
    }

    // MARK: Page script

    private static let script = """
    (() => {
      if (window.__atlastAutofill) return;
      // This page, and no other: one from before can come back, or another load at the same address.
      const here = Math.random().toString(36).slice(2) + performance.timeOrigin;
      const post = m => { try { webkit.messageHandlers.atlastAutofill.postMessage(m); } catch (e) {} };
      const hint = el => [el.name, el.id, el.placeholder, el.getAttribute('aria-label'), el.getAttribute('data-testid')]
        .filter(Boolean).join(' ').toLowerCase();
      const shown_ = el => el.getClientRects().length > 0;
      const usable = el => el instanceof HTMLInputElement && !el.disabled && !el.readOnly && shown_(el);
      const cardKind = el => {
        const ac = (el.getAttribute('autocomplete') || '').toLowerCase();
        const m = ac.match(/cc-(number|name|given-name|family-name|exp-month|exp-year|exp|csc|type)/);
        if (m) return m[1];
        const h = hint(el);
        if (/card.?num|cardnum|ccnum|cc-?number|n[uú]m\\w*.{0,12}(carte|tarjeta|cart[aã]o)|kartennummer/.test(h)) return 'number';
        if (/name.?on.?card|card.?holder|cc-?name/.test(h)) return 'name';
        if (/exp\\w*.?month|cc-?exp-?m|card.?month/.test(h)) return 'exp-month';
        if (/exp\\w*.?year|cc-?exp-?y|card.?year/.test(h)) return 'exp-year';
        if (/expir|exp.?date|cc-?exp|mm ?\\/ ?yy/.test(h)) return 'exp';
        if (/cvc|cvv|csc|security.?code/.test(h)) return 'csc';
        // Nothing in the field says so: the words beside it.
        const l = [...(el.labels || [])].map(label => label.textContent).join(' ').toLowerCase().slice(0, 80);
        if (!l) return null;
        if (/card num|n[uú]m\\w*.{0,12}(carte|tarjeta|cart[aã]o)|kartennummer/.test(l)) return 'number';
        if (/name on (the |your )?card|cardholder/.test(l)) return 'name';
        if (/mm ?\\/ ?(yy|aa|jj)/.test(l)) return 'exp';
        if (/\\b(cvc|cvv|csc)|security code/.test(l)) return 'csc';
        return null;
      };
      // What's typed in a field is kept under its name, as Chrome does: not passwords, cards, or codes.
      const entryKey = el => (el.getAttribute('name') || el.id || '').trim();
      // Fields that were ever a password's: "Show password" makes one look like any other.
      const secret = new WeakSet();
      const wasSecret = el => { if (el.type === 'password') secret.add(el); return secret.has(el); };
      new MutationObserver(list => { for (const m of list) if ((m.oldValue || '').toLowerCase() === 'password') secret.add(m.target); })
        .observe(document, { subtree: true, attributes: true, attributeFilter: ['type'], attributeOldValue: true });
      const entryField = el => {
        if (!(el instanceof HTMLInputElement) || el.disabled || el.readOnly) return false;
        if (!['text', 'email', 'tel', 'number', 'search', 'url'].includes(el.type) || cardKind(el) || wasSecret(el)) return false;
        const ac = (el.getAttribute('autocomplete') || '').toLowerCase();
        if (/off|one-time-code|password|cc-/.test(ac) || /otp|one.?time|verification.?code|2fa|totp|captcha|cvv|cvc|passw|passcode|passphrase|mot.?de.?passe|kennwort|contrase|senha/.test(hint(el))) return false;
        return entryKey(el) !== '';
      };
      const kind = el => {
        if (!usable(el)) return null;
        const ck = cardKind(el);
        if (ck) return ['csc', 'type'].includes(ck) ? null : 'card';
        const ac = (el.getAttribute('autocomplete') || '').toLowerCase();
        if (el.type === 'password') return /new-password/.test(ac) ? null : 'login';
        const entry = entryField(el) ? 'entry' : null;
        if (!['text', 'email', 'tel'].includes(el.type)) return entry;
        if (/username|email/.test(ac) || el.type === 'email') return 'login';
        const form = el.form;
        if (form && form.querySelector('input[type=password]')) return 'login';
        if (/user|login|e-?mail|identifier/.test(hint(el))) return 'login';
        return entry;
      };

      let current = null, last = null, shown = false, highlighted = -1, clicked = 0, tabbed = 0;
      // Whose password it asks for: a page that asked for the email first says it again above the password.
      const named = () => {
        const mail = /[^\\s@<>()"',;:]+@[^\\s@<>()"',;:]+\\.[a-z]{2,}/gi;
        const said = [...document.querySelectorAll('input')].filter(el => ['text', 'email', 'hidden'].includes(el.type)).map(el => el.value.slice(0, 200));
        return [...new Set([...said, (document.body ? document.body.innerText : '').slice(0, 20000)].flatMap(t => t.match(mail) || []))].slice(0, 20);
      };
      const report = (el, ev) => {
        const k = kind(el);
        if (!k) { if (shown) post({ type: 'hide' }); return; }
        current = last = el;
        const r = el.getBoundingClientRect();
        post({ type: 'show', page: here, kind: k, field: el.type === 'password' ? 'password' : 'username', value: el.value,
               key: el.type === 'password' ? '' : entryKey(el),
               named: el.type === 'password' ? named() : [],
               left: r.left, bottom: r.bottom, width: r.width, height: r.height,
               dx: ev ? r.left - ev.clientX : null, dy: ev ? r.bottom - ev.clientY : null });
      };
      // Only your own clicks and keys count: a page can make up events, and would open the menu and choose from it.
      document.addEventListener('mousedown', e => {
        if (!e.isTrusted) return;
        clicked = Date.now();
        const el = e.target;
        if (el instanceof HTMLInputElement) setTimeout(() => { if (document.activeElement === el) report(el, e); }, 0);
        else if (shown) post({ type: 'hide' });
      }, true);
      document.addEventListener('focusin', e => {
        // Shown for a click or Tab into the field, not when a page focuses it by itself.
        if (Date.now() - tabbed < 500 && Date.now() - clicked > 500) report(e.target, null);
      }, true);
      document.addEventListener('focusout', e => {
        if (e.target !== current) return;
        setTimeout(() => {
          if (document.activeElement === current) return;
          current = null;
          if (shown) post({ type: 'hide' });
        }, 200);
      }, true);
      document.addEventListener('keydown', e => {
        if (!e.isTrusted) return;
        if (e.key === 'Tab') tabbed = Date.now();
        if (e.target !== current && !(e.key === 'ArrowDown' && kind(e.target))) return;
        if (!shown) { if (e.key === 'ArrowDown' && kind(e.target)) { e.preventDefault(); report(e.target, null); } return; }
        if (['ArrowDown', 'ArrowUp', 'Escape'].includes(e.key) || (e.key === 'Enter' && highlighted >= 0)) {
          e.preventDefault();
          e.stopImmediatePropagation();
          post({ type: 'key', key: e.key });
        }
      }, true);
      document.addEventListener('input', e => {
        if (e.target instanceof HTMLInputElement) wasSecret(e.target);
        if (e.isTrusted && e.target === current) post({ type: 'input', value: current.value });
      }, true);
      addEventListener('scroll', () => { if (shown) post({ type: 'hide' }); }, true);
      addEventListener('pagehide', () => { if (shown) post({ type: 'hide' }); });

      // A frame holding card fields says so, for card forms split across frames.
      // Busy pages (feeds, mail) change all the time: each field is looked at once it shows, not on every change,
      // and fields that can't hold a card number aren't measured at all.
      let told = false;
      // A frame with only the code on the back has nothing to fill in, but it's part of paying.
      let paying = false;
      const looked = new WeakSet();
      const never = ['hidden', 'checkbox', 'radio', 'submit', 'button', 'file', 'image', 'reset', 'range', 'color', 'password'];
      const look = () => {
        if (told || !document.body) return;
        for (const el of document.getElementsByTagName('input')) {
          if (looked.has(el) || never.includes(el.type) || !usable(el)) continue;
          looked.add(el);
          if (cardKind(el)) paying = true;
          if (kind(el) === 'card') { told = true; post({ type: 'cards-here' }); break; }
        }
        if (paying) tellCard();
      };
      addEventListener('DOMContentLoaded', () => {
        look();
        let timer = null;
        new MutationObserver(() => { if (!told && !timer) timer = setTimeout(() => { timer = null; look(); }, 500); })
          .observe(document.documentElement, { childList: true, subtree: true });
      });

      // Paying: what's in the card fields as you leave them, for Shannon to offer to keep the card once it's sent. Of the
      // code on the back, only whether it's there.
      let cardTold = '';
      const tellCard = () => {
        if (!paying) look();
        if (!paying) return;
        const card = {};
        for (const el of document.querySelectorAll('input, select')) {
          if (el.disabled || !shown_(el)) continue;
          const k = cardKind(el);
          if (!k || k === 'type') continue;
          if (k === 'csc') {
            // Some boxes hold unseen fields for the rest of the card, for the browser to fill: an empty one says nothing.
            const unseen = el.getAttribute('aria-hidden') === 'true' || el.tabIndex < 0;
            if (el.value.trim()) card.coded = true; else if (!unseen) card.coded = card.coded || false;
            continue;
          }
          const picked = el instanceof HTMLSelectElement ? el.selectedOptions[0] : null;
          // "08 - August" says more than its value, which can be a count from 0.
          const value = picked ? (picked.value && /\\d|\\p{L}{3}/u.test(picked.text) ? picked.text : picked.value) : el.value;
          if (value.trim()) card[k] = value.trim();
        }
        const now = JSON.stringify(card);
        if (now === cardTold) return;
        cardTold = now;
        post({ type: 'card', card, hand: numberByHand ?? cardByHand });
      };
      // Whether you typed it, not Claude, whose typing is the page's own events.
      let numberByHand = null, cardByHand = false;
      const ofCard = el => (el instanceof HTMLInputElement || el instanceof HTMLSelectElement) && cardKind(el) !== null;
      for (const type of ['input', 'change']) document.addEventListener(type, e => {
        if (!ofCard(e.target)) return;
        // A page's script sends events of its own as you type: only another number is another hand's.
        const number = cardKind(e.target) === 'number', digits = e.target.value.replace(/\\D/g, '');
        if (e.isTrusted) { cardByHand = true; if (number) { numberByHand = true; handTyped = digits; } }
        else if (number && digits !== handTyped) numberByHand = false;
      }, true);
      let handTyped = '';
      for (const type of ['focusout', 'change']) document.addEventListener(type, e => { if (ofCard(e.target)) tellCard(); }, true);
      // The code is often last, and the page can be gone right after: said as soon as it's there.
      document.addEventListener('input', e => { if (e.target instanceof HTMLInputElement && cardKind(e.target) === 'csc') tellCard(); }, true);
      addEventListener('blur', () => { if (paying) tellCard(); });
      const sent = () => { if (paying) tellCard(); post({ type: 'sent' }); };

      // Signing in: when a form with a password is sent, say what was typed, then whether the form went
      // away (a sign-in that doesn't load a new page). Atlast offers to save it once it worked.
      const visiblePassword = () => [...document.querySelectorAll('input[type=password]')].some(el => el.getClientRects().length > 0);
      let sentKey = '', sentAt = 0;
      const collect = origin => {
        const form = origin && origin.closest ? origin.closest('form') : null;
        const scope = form && form.querySelector('input[type=password]') ? form : document;
        const all = [...scope.querySelectorAll('input')];
        const seen = all.filter(el => !el.disabled && el.getClientRects().length > 0);
        const userish = el => ['text', 'email', 'tel'].includes(el.type) && el.value.trim() && !cardKind(el);
        const filled = seen.filter(el => el.type === 'password' && el.value);
        if (!filled.length) {
          const user = seen.find(el => userish(el) && kind(el) === 'login');
          if (user) post({ type: 'username', username: user.value.trim() });
          return;
        }
        const fresh = filled.filter(el => /new-password/.test(el.autocomplete || ''));
        const n = filled.length;
        const pass = fresh[0] || (n >= 2 && filled[n - 1].value === filled[n - 2].value ? filled[n - 1] : filled[0]);
        const before = seen.slice(0, seen.indexOf(filled[0])).filter(userish);
        const named = all.find(el => el.type !== 'password' && /username|email/.test(el.autocomplete || '') && el.value.trim());
        const username = ((before.pop() || named || {}).value || '').trim();
        const key = username + '\\n' + pass.value;
        if (key === sentKey && Date.now() - sentAt < 3000) return;
        sentKey = key;
        sentAt = Date.now();
        post({ type: 'credentials', username, password: pass.value });
        for (const wait of [1500, 4000]) setTimeout(() => { if (!visiblePassword()) post({ type: 'gone' }); }, wait);
      };
      // Sending a form: what's in its fields, to offer again next time.
      let entriesSent = '', entriesAt = 0;
      const keep = origin => {
        // Something you sent, not a form a page filled in and sent by itself.
        if (navigator.userActivation && !navigator.userActivation.isActive) return;
        const form = origin && origin.closest ? origin.closest('form') : null;
        const fields = [...(form || document).querySelectorAll('input')]
          .filter(el => entryField(el) && el.getClientRects().length > 0 && el.value.trim())
          .map(el => [entryKey(el), el.value.trim()]);
        if (!fields.length) return;
        const key = JSON.stringify(fields);
        if (key === entriesSent && Date.now() - entriesAt < 3000) return;
        entriesSent = key; entriesAt = Date.now();
        post({ type: 'entries', fields });
      };
      document.addEventListener('submit', e => { collect(e.target); keep(e.target); sent(); }, true);
      document.addEventListener('click', e => {
        const button = e.target.closest && e.target.closest('button, input[type=submit], input[type=button], [role=button]');
        if (button) { collect(button); keep(button); }
        if (button || (e.target.closest && e.target.closest('a, input[type=image]'))) sent();
      }, true);
      document.addEventListener('keydown', e => {
        if (e.key === 'Enter' && e.target instanceof HTMLInputElement) { collect(e.target); keep(e.target); sent(); }
      }, true);
      if (window === window.top) {
        addEventListener('load', () => setTimeout(() => post({ type: 'page', password: visiblePassword() }), 800));
      }

      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      const set = (el, value) => {
        el.focus();
        if (el instanceof HTMLSelectElement) el.value = value; else setter.call(el, value);
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
        el.blur();
      };
      const months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
      const pick = (select, test) => { const o = [...select.options].find(test); return o ? o.value : null; };

      // The page can go elsewhere while your Mac checks it's you: only the site you picked on is filled in.
      const stillAt = (at, frame) => {
        if (!frame && at.page !== here) return false;
        try { const now = new URL(self.origin); return now.protocol === at.protocol && now.hostname === at.hostname && now.port === at.port; }
        catch (e) { return false; }
      };
      const filledPasswords = new Set();
      // In an AI's tab one doesn't stay behind in the page you signed in on: going back brings that page back as it was.
      addEventListener('pagehide', () => { for (const el of filledPasswords) setter.call(el, ''); filledPasswords.clear(); });
      window.__atlastAutofill = {
        state(isShown, index) { shown = isShown; highlighted = index; },
        asksForMore() {
          const seen = [...document.querySelectorAll('input')].filter(el => !['hidden', 'checkbox', 'radio', 'submit', 'button'].includes(el.type) && el.getClientRects().length > 0);
          return seen.some(el => el.type === 'password' || /one-time-code/.test(el.autocomplete || '') || ['number', 'csc'].includes(cardKind(el))
              || /\\botp|one.?time|totp|2fa|mfa|passcode|verif\\w*.?code|auth\\w*.?code|security.?code/.test(hint(el)))
            || seen.filter(el => el.maxLength === 1).length >= 4;
        },
        clearPasswords() {
          for (const el of filledPasswords) if (el.isConnected && el.value) set(el, '');
          filledPasswords.clear();
        },
        fillLogin(username, password, at, forAI) {
          if (!stillAt(at)) return false;
          const anchor = last && last.isConnected ? last : null;
          const scope = (anchor && anchor.form) || document;
          const inputs = [...scope.querySelectorAll('input')].filter(usable);
          const pass = inputs.find(el => el.type === 'password' && !/new-password/.test(el.autocomplete || ''));
          let user = anchor && anchor.type !== 'password' ? anchor : null;
          if (!user) {
            const before = pass ? inputs.slice(0, inputs.indexOf(pass)) : inputs;
            user = before.filter(el => ['text', 'email', 'tel'].includes(el.type)).pop() || null;
          }
          if (user && username) set(user, username);
          if (pass) { set(pass, password); if (forAI) filledPasswords.add(pass); }
          const end = pass || user;
          if (end) end.focus();
          return !!end;
        },
        fillEntry(value) {
          const el = last && last.isConnected ? last : null;
          if (!el) return false;
          setter.call(el, value);
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
          el.focus();
          return true;
        },
        fillCard(card, at) {
          if (!stillAt(at, true)) return 0;
          const mm = String(card.month).padStart(2, '0'), yyyy = String(card.year), yy = yyyy.slice(-2);
          const parts = (card.name || '').trim().split(/\\s+/);
          let filled = 0;
          for (const el of document.querySelectorAll('input, select')) {
            if (el.disabled || !shown_(el)) continue;
            const k = cardKind(el);
            let value = null;
            if (el instanceof HTMLSelectElement) {
              if (k === 'exp-month') value = pick(el, o => Number(o.value) === card.month || Number(o.text) === card.month
                || o.text.trim().toLowerCase().startsWith(months[card.month - 1]));
              else if (k === 'exp-year') value = pick(el, o => [yyyy, yy].includes(o.value.trim()) || [yyyy, yy].includes(o.text.trim()));
            } else if (k === 'number') value = card.number;
            else if (k === 'name') value = card.name;
            else if (k === 'given-name') value = parts[0];
            else if (k === 'family-name') value = parts.slice(1).join(' ');
            else if (k === 'exp-month') value = mm;
            else if (k === 'exp-year') value = el.maxLength === 2 ? yy : yyyy;
            else if (k === 'exp') {
              const ph = (el.placeholder || '').toLowerCase();
              value = mm + (ph.includes(' / ') ? ' / ' : '/') + (/yyyy|aaaa/.test(ph) ? yyyy : yy);
            }
            if (!value) continue;
            set(el, value);
            filled++;
          }
          return filled;
        },
      };
    })();
    """
}

// MARK: - The menu under the field

/// A panel that never takes focus from the page, so the field keeps the cursor while the menu is up.
private final class MenuPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
private final class AutofillMenu {
    private var panel: MenuPanel?
    private var anchor = NSRect.zero
    var visible: Bool { panel?.isVisible ?? false }
    private var shownAt = Date.distantPast
    /// It has been there long enough to be read.
    var settled: Bool { Date.now.timeIntervalSince(shownAt) > 0.4 }

    /// What the menu looks like, for the debug channel.
    func picture() -> Data? {
        guard let view = panel?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    func show(_ autofill: Autofill, below anchor: NSRect, in window: NSWindow) {
        self.anchor = anchor
        if !visible { shownAt = .now }
        let panel = self.panel ?? {
            let panel = MenuPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = true
            panel.becomesKeyOnlyIfNeeded = true
            self.panel = panel
            return panel
        }()
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        refresh(autofill)
        panel.orderFront(nil)
    }

    var place: String { panel.map { "menu y \(Int($0.frame.minY))–\(Int($0.frame.maxY)) field y \(Int(anchor.minY))–\(Int(anchor.maxY))" } ?? "" }

    func refresh(_ autofill: Autofill) {
        guard let panel else { return }
        let width = min(max(anchor.width, 304), 380)
        let whole = AutofillMenuView.height(autofill.options, host: autofill.host), gap: CGFloat = 6, edge: CGFloat = 4
        // Under the field, always, as tall as there's room for: the rest is a scroll away. Over it only for a field at
        // the very foot of the screen.
        let screen = panel.parent?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? anchor.insetBy(dx: 0, dy: -400)
        let below = anchor.minY - gap - screen.minY - edge, above = screen.maxY - anchor.maxY - gap - edge
        let under = below >= min(whole, 150) || below >= above
        let height = min(whole, AutofillMenuView.tallest, max(under ? below : above, 80))
        let view = AutofillMenuView(options: autofill.options, host: autofill.host, highlighted: autofill.highlighted, arrowed: autofill.arrowed,
                                    list: autofill.list, size: CGSize(width: width, height: height),
                                    choose: { autofill.choose($0) }, hover: { autofill.hover($0) }, forget: { autofill.forget($0) })
        // The same view with other rows, or the list would jump back to its top as the pointer moves over it.
        if let host = panel.contentView as? ClickThroughHost<AutofillMenuView> { host.rootView = view } else { panel.contentView = ClickThroughHost(rootView: view) }
        let x = min(max(anchor.minX, screen.minX + edge), screen.maxX - width - edge)
        panel.setFrame(NSRect(x: x, y: under ? anchor.minY - gap - height : anchor.maxY + gap, width: width, height: height), display: true)
    }

    func hide() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }
}

private struct AutofillMenuView: View {
    let options: [Autofill.Option]
    let host: String
    let highlighted: Int
    let arrowed: Int?
    let list: UUID
    let size: CGSize
    let choose: (Int) -> Void
    let hover: (Int) -> Void
    let forget: (Int) -> Void

    /// Six rows and a half over the foot: the cut one says there's more.
    static let tallest: CGFloat = 287
    private static let pad: CGFloat = 6, heading: CGFloat = 28, foot: CGFloat = 41

    private static func asks(_ options: [Autofill.Option]) -> Bool { options.contains { !$0.isEntry && $0 != .reload } }

    static func height(_ options: [Autofill.Option], host: String) -> CGFloat {
        2 * pad + options.reduce(0) { $0 + rowHeight($1, host: host) } + (elsewhere(options, host: host) == nil ? 0 : heading) + (asks(options) ? foot : 0)
    }

    private static func rowHeight(_ option: Autofill.Option, host: String) -> CGFloat { subtitle(option, host: host) == nil ? 36 : 46 }

    /// Where the accounts of the site's other addresses start, after some of this one's.
    private static func elsewhere(_ options: [Autofill.Option], host: String) -> Int? {
        guard options.first?.login != nil, let i = options.indices.dropFirst().first(where: { i in options[i].login.map { $0.host != host } ?? false }),
              options[..<i].contains(where: { $0.login?.host == host }) else { return nil }
        return i
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let elsewhere = Self.elsewhere(options, host: host)
        VStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                            if index == elsewhere {
                                Text("Elsewhere on \(host.site)").font(Look.label).foregroundStyle(.look(Look.muted))
                                    .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(height: Self.heading, alignment: .center)
                            }
                            Button { choose(index) } label: { row(option, selected: index == highlighted) }
                                .buttonStyle(.plain)
                                .onHover { if $0 { hover(index) } }
                                .overlay(alignment: .trailing) {
                                    if option.isEntry, index == highlighted {
                                        LookIcon("xmark", "Forget this one", size: 11, box: 28) { forget(index) }.padding(.trailing, 6)
                                    }
                                }
                                .id(index)
                        }
                    }
                    .padding(.horizontal, Self.pad)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(list)
                .onChange(of: arrowed) { if let arrowed { scroll.scrollTo(arrowed) } }
            }
            .padding(.top, Self.pad)
            .padding(.bottom, Self.asks(options) ? 0 : Self.pad)
            if Self.asks(options) { footer.padding(.horizontal, Self.pad).padding(.bottom, Self.pad) }
        }
        .frame(width: size.width, height: size.height)
        .background(shape.fill(.look(Look.card)))
        .overlay(shape.strokeBorder(.look(Look.hairline)))
        .clipShape(shape)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(.look(Look.hairline)).frame(height: 1).padding(.bottom, 6)
            HStack(spacing: 8) {
                Image(systemName: "touchid").font(.system(size: 13)).accessibilityHidden(true)
                Text("Your Mac checks it’s you first").font(Look.label)
                Spacer(minLength: 4)
                Button("Manage") { SettingsView.open(options.contains { if case .card = $0 { true } else { false } } ? "cards" : "passwords") }
                    .buttonStyle(.look(.quiet, height: 28))
            }
            .foregroundStyle(.look(Look.muted))
            .padding(.leading, 10)
            .frame(height: 28)
        }
    }

    private func row(_ option: Autofill.Option, selected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(option)).font(.system(size: 14)).foregroundStyle(.look(Look.muted)).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title(option)).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle)
                if let subtitle = Self.subtitle(option, host: host) { Text(subtitle).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight(option, host: host))
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(selected ? 1 : 0))
        .contentShape(.rect)
    }

    private func symbol(_ option: Autofill.Option) -> String {
        switch option {
        case .login, .chrome: "person"
        case .passwordsApp: "key"
        case .card: "creditcard"
        case .unlock: "key"
        case .entry: "clock.arrow.circlepath"
        case .reload: "arrow.clockwise"
        }
    }

    private func title(_ option: Autofill.Option) -> String {
        switch option {
        case .passwordsApp: "Open Passwords…"
        case .login(let login), .chrome(let login): login.username.isEmpty ? "(no username)" : login.username
        case .card(let card): "\(card.nickname.isEmpty ? card.network : card.nickname) •••• \(card.last4)"
        case .unlock: "Saved passwords"
        case .reload: "Reload the page to fill in"
        case .entry(let entry): entry.value
        }
    }

    private static func subtitle(_ option: Autofill.Option, host: String) -> String? {
        switch option {
        case .login(let login), .chrome(let login): login.host == host ? nil : login.host
        case .passwordsApp(let host): "Nothing saved here or in Chrome for \(host)"
        case .card(let card):
            [String(format: "Expires %02d/%02d", card.month, card.year % 100), card.name].filter { !$0.isEmpty }.joined(separator: ", ")
        case .unlock(let host): "Unlock to see your accounts for \(host)"
        case .entry: nil
        case .reload: "The AI ran code here that could read it"
        }
    }
}
