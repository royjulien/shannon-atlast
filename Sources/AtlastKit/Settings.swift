import AppKit
import SwiftUI
import WebKit

/// The browser's parts of Settings: whole pages (passwords, cards and privacy, per profile), and groups Shannon
/// puts in its own pages ("general.browser" in General, "claude.apps" in Claude).
struct SettingsView: View {
    let pane: String

    var body: some View {
        switch pane {
        case "passwords": PasswordsPane()
        case "cards": CardsPane()
        case "entries": EntriesPane()
        case "privacy": PrivacyPane()
        case "claude.apps": OtherClaudesGroup()
        default: BrowserGroup()
        }
    }

    /// Opens Settings on a pane, from anywhere in the app.
    @MainActor static func open(_ pane: String) {
        AppState.shared.openSettings?(pane)
        NSApp.activate()
    }
}

// MARK: - Profile picker

/// The profile a data pane shows; remembered between panes.
private struct ProfilePicker: View {
    @Binding var profile: String
    var body: some View {
        LookPick("Profile", AppState.shared.profiles.map { ($0.id, $0.name) }, selection: $profile)
        .onAppear {
            if !AppState.shared.profiles.contains(where: { $0.id == profile }) {
                profile = AppState.shared.profiles.first?.id ?? ""
            }
        }
    }
}

/// Touch ID once for a minute of revealing and copying, as in Chrome's password manager.
@MainActor
private enum Unlock {
    static var until = Date.distantPast
    static func verify(_ reason: String) async -> Bool {
        if Date() < until { return true }
        guard await PasswordVault.verify(reason) else { return false }
        until = Date().addingTimeInterval(60)
        return true
    }
}

// MARK: - General

/// General: Shannon as your browser.
private struct BrowserGroup: View {
    @AppStorage("downloads.folder") private var folder = ""
    @AppStorage(Profile.ownWindowsKey) private var ownWindows = false
    @AppStorage(LoadingAhead.key, store: Atlast.defaults) private var loadAhead = true
    private var ads: AdBlocking { .shared }

    var body: some View {
        SettingsGroup("Browser", footer: "Ad servers are from Peter Lowe’s list (pgl.yoyo.org). Sites you pay or sign in with are never touched.") {
            SettingsLine("Block ads and trackers", "Pages load faster. The shield in the address bar turns it off for a site") {
                Toggle("Block ads and trackers", isOn: Binding(get: { ads.enabled }, set: { ads.enabled = $0 })).settingsSwitch()
            }
            SettingsLine("Load pages ahead", "A site you use often starts loading as you type its name") {
                Toggle("Load pages ahead", isOn: $loadAhead).settingsSwitch()
            }
            SettingsLine("Each profile in its own window", "Picking another profile opens its window, or goes to it") {
                Toggle("Each profile in its own window", isOn: $ownWindows).settingsSwitch()
            }
            SettingsLine("Downloads", DownloadCenter.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) {
                HStack(spacing: 8) {
                    if !folder.isEmpty { Button("Reset") { folder = "" }.buttonStyle(.look(.quiet)) }
                    Button("Change") { choose() }
                }
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = DownloadCenter.folder
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { folder = url.path }
    }
}

/// Claude: other apps that can use Shannon's browser.
private struct OtherClaudesGroup: View {
    @Environment(Browser.self) private var browser
    @State private var copied = false

    var body: some View {
        SettingsGroup("Other apps that can use this browser", footer: "Chats in Shannon always use it. These let other apps use it too, signed in as you are here.") {
            SettingsLine("Claude desktop", desktopDetail) { desktopControl }
            SettingsLine("Another app", "Any app that speaks MCP, with this command") {
                Button(copied ? "Copied" : "Copy command") { browser.connector.copySetup(); copied = true }.help(ClaudeConnector.command)
            }
        }
        .onAppear { browser.connector.refresh() }
    }

    private var desktopDetail: String {
        if case .failed(let message) = browser.connector.desktop { return message }
        return browser.connector.desktopNeedsRestart ? "Restart Claude to finish" : "Chats in the Claude app"
    }

    @ViewBuilder private var desktopControl: some View {
        let connector = browser.connector
        if connector.desktopNeedsRestart { Button("Restart Claude") { connector.restartDesktop() } }
        switch connector.desktop {
        case .checking, .connecting: ProgressView().controlSize(.small)
        case .connected: SettingsValue("On")
        case .notInstalled: SettingsValue("Not installed")
        case .notConnected, .failed: Button("Turn on") { connector.connectDesktop() }
        }
    }
}

// MARK: - Passwords

private struct PasswordsPane: View {
    @AppStorage("settings.profile") private var profile = ""
    @State private var query = ""
    @State private var logins: [SavedLogin]?
    @State private var locked = false
    @State private var revealed: [SavedLogin: String] = [:]
    @State private var never: [String] = []
    /// Accounts only Chrome has, which fill from there.
    @State private var fromChrome = 0

    private var current: Profile? { AppState.shared.profiles.first { $0.id == profile } }

    var body: some View {
        VStack(spacing: 0) {
            SettingsTitle("Passwords") {
                if logins?.isEmpty == false { LookField("Search", text: $query, symbol: "magnifyingglass", height: 32).frame(width: 170) }
                ProfilePicker(profile: $profile)
            }
            if locked {
                LookEmpty("Your passwords are locked", "Unlock once to see this profile’s list.", symbol: "lock") {
                    Button("Unlock") { unlock() }.buttonStyle(.look(.main))
                }
            } else if let logins, !logins.isEmpty || !never.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if !logins.isEmpty {
                            let shown = filtered(logins)
                            VStack(alignment: .leading, spacing: 8) {
                                if shown.isEmpty { Text("Nothing matches “\(query)”.").font(Look.body).foregroundStyle(.look(Look.muted)) }
                                else { SettingsRows(shown) { row($0) } }
                                SettingsNote("\(logins.count == 1 ? "1 password" : "\(logins.count.formatted()) passwords"), kept in your Mac’s keychain. Seeing or copying one asks for Touch ID. Claude never sees them.")
                            }
                        }
                        NeverKept(sites: never) { site in
                            never.removeAll { $0 == site }
                            PasswordSaver.setNever(never, profile: profile)
                        }
                        importLine
                    }
                    .settingsMargins()
                    .padding(.bottom, 32)
                }
            } else {
                LookEmpty("No passwords yet", "Sign in to a site and Shannon offers to keep the password.", symbol: "key") {
                    VStack(spacing: 12) {
                        if let first = PasswordImport.installed.first { Button("Bring them from \(first.name)") { bring(first) }.buttonStyle(.look(.main)) }
                        importMenu
                        if fromChrome > 0 { SettingsNote(chromeNote) }
                    }
                }
            }
        }
        .task(id: profile) {
            fromChrome = 0
            guard let current else { return }
            let saved = Set((SavedLogins.read(profile: profile) ?? []).map { $0.site + "\n" + $0.username })
            let chrome = await ChromePasswords.shared.logins(profile: current)
            fromChrome = Set(chrome.map { $0.site + "\n" + $0.username }).subtracting(saved).count
        }
        .onAppear(perform: load)
        .onChange(of: profile) { revealed = [:]; load() }
        .onDisappear { revealed = [:] }
    }

    private var chromeNote: String { "\(fromChrome.formatted()) more in Chrome. Shannon offers them when you sign in to a site." }

    private var importLine: some View {
        HStack(spacing: 12) {
            if fromChrome > 0 { SettingsNote(chromeNote) }
            Spacer(minLength: 8)
            importMenu
        }
    }

    private func bring(_ browser: PasswordImport.Browser) {
        guard let target = current else { return }
        Task { await PasswordImport.fromBrowser(browser, into: target); load() }
    }

    private var importMenu: some View {
        Menu {
            ForEach(PasswordImport.installed) { browser in Button("From \(browser.name)…") { bring(browser) } }
            Button("From Safari or the Passwords App…") {
                guard let target = current else { return }
                Task { await PasswordImport.fromPasswordsApp(into: target); load() }
            }
            Divider()
            Button("From a File (Firefox, 1Password, Bitwarden…)…") {
                guard let target = current else { return }
                Task { await PasswordImport.fromFile(into: target); load() }
            }
        } label: { Text("From another browser") }
            .menuStyle(.button).buttonStyle(.look).menuIndicator(.hidden).fixedSize()
            .help("From another browser or password app")
    }

    private func ask(_ login: SavedLogin) {
        Task {
            if await Dialogs.shared.confirm("Delete this password?", "\(login.username.isEmpty ? "The account" : login.username) on \(login.host) won’t be filled in any more.",
                                            action: "Delete password", danger: true) { delete(login) }
        }
    }

    private func row(_ login: SavedLogin) -> some View {
        HStack(spacing: 12) {
            FaviconView(host: login.host)
            VStack(alignment: .leading, spacing: 1) {
                Text(login.host).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1)
                Text(login.username.isEmpty ? "No user name" : login.username)
                    .font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1).textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Text(revealed[login] ?? "••••••••")
                .font(revealed[login] == nil ? Look.label : Look.code).foregroundStyle(.look(Look.muted))
                .textSelection(.enabled)
                .lineLimit(1)
                .frame(maxWidth: 180, alignment: .trailing)
            HStack(spacing: 0) {
                LookIcon(revealed[login] == nil ? "eye" : "eye.slash", revealed[login] == nil ? "Show the password" : "Hide the password", size: 13) { reveal(login) }
                LookIcon("doc.on.doc", "Copy the password", size: 13) { copy(login) }
                LookIcon("trash", "Delete", size: 13) { ask(login) }
            }
        }
    }

    private func filtered(_ logins: [SavedLogin]) -> [SavedLogin] {
        let sorted = logins.sorted { $0.host == $1.host ? $0.username < $1.username : $0.host < $1.host }
        guard !query.isEmpty else { return sorted }
        let text = query.lowercased()
        return sorted.filter { $0.host.lowercased().contains(text) || $0.username.lowercased().contains(text) }
    }

    private func load() {
        never = PasswordSaver.never(profile: profile)
        logins = SavedLogins.read(profile: profile)
        locked = logins == nil && PasswordVault.exists(profile: profile)
    }

    private func unlock() {
        let profile = profile
        Task {
            guard await Unlock.verify("see your saved passwords") else { return }
            do {
                let all = try await Task.detached { try PasswordVault.load(profile: profile) }.value
                SavedLogins.write(all.map(\.login), profile: profile)
            } catch {
                PasswordVault.report(error)
            }
            load()
        }
    }

    private func password(for login: SavedLogin, _ reason: String) async -> String? {
        guard await Unlock.verify(reason) else { return nil }
        let profile = profile
        do {
            return try await Task.detached { try PasswordVault.load(profile: profile) }.value
                .first { $0.site == login.site && $0.username == login.username }?.password
        } catch {
            PasswordVault.report(error)
            return nil
        }
    }

    private func reveal(_ login: SavedLogin) {
        if revealed[login] != nil { revealed[login] = nil; return }
        Task { revealed[login] = await password(for: login, "show your password for \(login.host)") }
    }

    private func copy(_ login: SavedLogin) {
        Task {
            guard let password = await password(for: login, "copy your password for \(login.host)") else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(password, forType: .string)
        }
    }

    private func delete(_ login: SavedLogin) {
        let profile = profile
        revealed[login] = nil
        Task {
            do {
                try await Task.detached {
                    var all = try PasswordVault.load(profile: profile)
                    all.removeAll { $0.site == login.site && $0.username == login.username }
                    try PasswordVault.save(all, profile: profile)
                }.value
            } catch {
                PasswordVault.report(error)
            }
            load()
        }
    }
}

/// The sites you said never to for.
private struct NeverKept: View {
    let sites: [String]
    let askAgain: (String) -> Void

    var body: some View {
        if !sites.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SettingsHeading("Never kept for")
                SettingsRows(sites) { site in
                    HStack {
                        Text(site).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Ask again") { askAgain(site) }.buttonStyle(.look(.quiet))
                    }
                }
            }
        }
    }
}

// MARK: - Cards

private struct CardsPane: View {
    @AppStorage("settings.profile") private var profile = ""
    @State private var cards: [CardSummary] = []
    @State private var never: [String] = []
    @State private var adding = false

    var body: some View {
        VStack(spacing: 0) {
            SettingsTitle("Cards") {
                if !cards.isEmpty || !never.isEmpty, !adding { Button("Add a card") { adding = true } }
                ProfilePicker(profile: $profile)
            }
            if cards.isEmpty, never.isEmpty, !adding {
                LookEmpty("No cards yet", "Pay with one on a site and Shannon offers to keep it, or add it here. Claude never sees it.", symbol: "creditcard") {
                    Button("Add a card") { adding = true }.buttonStyle(.look(.main))
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if adding { CardForm(add: add) { adding = false } }
                        if !cards.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                SettingsRows(cards) { row($0) }
                                SettingsNote("Filled in after Touch ID, when you click a card field. The code on the back is never kept.")
                            }
                        }
                        NeverKept(sites: never) { site in
                            never.removeAll { $0 == site }
                            CardSaver.setNever(never, profile: profile)
                        }
                    }
                    .settingsMargins()
                    .padding(.bottom, 32)
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: profile) { adding = false; load() }
        .onChange(of: CardSaver.shared.changes) { load() } // one kept on a page, with this open
    }

    private func row(_ card: CardSummary) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "creditcard").font(.system(size: 14, weight: .medium)).foregroundStyle(.look(Look.muted)).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(card.nickname.isEmpty ? card.network : card.nickname) •••• \(card.last4)").font(Look.bodyOn).foregroundStyle(.look(Look.text))
                Text([String(format: "Until %02d/%02d", card.month, card.year % 100), card.name].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
            }
            Spacer(minLength: 8)
            LookIcon("trash", "Delete", size: 13) { ask(card) }
        }
    }

    private func add(_ card: SavedCard) {
        let profile = profile
        Task {
            do {
                try await Task.detached { try CardVault.save(CardVault.all(profile: profile) + [card], profile: profile) }.value
                adding = false
            } catch { PasswordVault.report(error, "Cards") }
            load()
        }
    }

    private func ask(_ card: CardSummary) {
        Task {
            if await Dialogs.shared.confirm("Delete this card?", "\(card.network) ending in \(card.last4) won’t be filled in any more.", action: "Delete card", danger: true) { delete(card) }
        }
    }

    private func load() {
        cards = CardVault.summaries(profile: profile)
        never = CardSaver.never(profile: profile)
    }

    private func delete(_ card: CardSummary) {
        let profile = profile
        Task {
            do { try await Task.detached { try CardVault.save(CardVault.all(profile: profile).filter { $0.id != card.id }, profile: profile) }.value }
            catch { PasswordVault.report(error, "Cards") }
            load()
        }
    }
}

/// A card typed in by you: its number, when it ends, the name on it.
private struct CardForm: View {
    let add: (SavedCard) -> Void
    let cancel: () -> Void
    @State private var number = ""
    @State private var expires = ""
    @State private var name = ""
    @State private var nickname = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LookField("Card number", text: $number, symbol: "creditcard", focus: $focused, submit: save)
                .onChange(of: number) { _, new in number = CardEntry.spaced(new) }
            HStack(spacing: 10) {
                LookField("Ends, like 08/29", text: $expires, submit: save).frame(width: 150)
                    .onChange(of: expires) { old, new in expires = CardEntry.date(new, was: old) }
                LookField("Name on the card", text: $name, submit: save)
            }
            LookField("What you call it, if you like", text: $nickname, submit: save)
            HStack(spacing: 8) {
                if let problem { SettingsNote(problem) }
                Spacer(minLength: 8)
                Button("Cancel", action: cancel).buttonStyle(.look(.quiet))
                Button("Add card", action: save).buttonStyle(.look(.main)).disabled(card == nil)
            }
        }
        .padding(14)
        .settingsBox()
        .onAppear { focused = true }
        .onExitCommand(perform: cancel)
    }

    private var card: SavedCard? { CardEntry.card(number: number, expires: expires, name: name, nickname: nickname) }

    /// Only once enough is typed to say so.
    private var problem: String? {
        let digits = number.filter(\.isNumber)
        if digits.count >= 13, !CardEntry.valid(digits) { return "Check the number: a digit is off." }
        if expires.count == 5, CardEntry.month(expires) == nil { return "That month doesn’t exist, or the card has ended." }
        return nil
    }

    private func save() { if let card { add(card) } }
}

/// What's typed for a card, checked and put in shape.
enum CardEntry {
    /// "4242424242424242" → "4242 4242 4242 4242"; Amex's in 4, 6 and 5.
    static func spaced(_ text: String) -> String {
        let digits = Array(text.filter(\.isNumber).prefix(19))
        let amex = digits.count >= 2 && digits[0] == "3" && (digits[1] == "4" || digits[1] == "7")
        var out = ""
        for (i, d) in digits.enumerated() {
            if amex ? (i == 4 || i == 10) : (i > 0 && i % 4 == 0) { out.append(" ") }
            out.append(d)
        }
        return out
    }

    /// "0829" → "08/29", and deleting the slash takes the digit before it.
    static func date(_ text: String, was old: String) -> String {
        var digits = String(text.filter(\.isNumber).prefix(4))
        if old.hasSuffix("/"), text == String(old.dropLast()) { digits = String(digits.dropLast()) }
        if digits.count == 1, let d = digits.first, d > "1" { digits = "0" + digits }
        return digits.count >= 2 ? digits.prefix(2) + "/" + digits.dropFirst(2) : digits
    }

    /// The month and year in "08/29", if that's still to come.
    static func month(_ text: String, now: Date = Date()) -> (month: Int, year: Int)? {
        let parts = text.split(separator: "/")
        guard parts.count == 2, let month = Int(parts[0]), (1...12).contains(month), parts[1].count == 2, let short = Int(parts[1]) else { return nil }
        let year = 2000 + short, today = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now)
        guard (year, month) >= (today.year ?? 0, today.month ?? 0) else { return nil }
        return (month, year)
    }

    /// The check every card number carries (Luhn).
    static func valid(_ digits: String) -> Bool {
        guard (13...19).contains(digits.count) else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { sum, pair in
            let d = pair.element.wholeNumberValue ?? 0
            return sum + (pair.offset % 2 == 0 ? d : d * 2 > 9 ? d * 2 - 9 : d * 2)
        }
        return sum % 10 == 0
    }

    static func card(number: String, expires: String, name: String, nickname: String) -> SavedCard? {
        let digits = number.filter(\.isNumber)
        guard valid(digits), let end = month(expires) else { return nil }
        return SavedCard(name: name.trimmingCharacters(in: .whitespaces), number: digits, month: end.month, year: end.year,
                         nickname: nickname.trimmingCharacters(in: .whitespaces), lastUsed: nil)
    }
}

// MARK: - Form entries

/// What you typed in forms, offered again under the same fields (see `FormEntries`).
private struct EntriesPane: View {
    @AppStorage("settings.profile") private var profile = ""
    @State private var entries: [FormEntry] = []
    @State private var search = ""
    @Environment(Browser.self) private var browser
    @Environment(\.closeSettings) private var close

    var body: some View {
        VStack(spacing: 0) {
            SettingsTitle("Form entries") {
                if !entries.isEmpty { LookField("Search", text: $search, symbol: "magnifyingglass", height: 32).frame(width: 170) }
                ProfilePicker(profile: $profile)
            }
            if entries.isEmpty {
                LookEmpty("Nothing kept yet", "Names and order numbers you type show up under the same field next time.", symbol: "text.cursor") {
                    if AtlastHost.hasChrome {
                        Button("Bring them from Chrome") {
                            close?()
                            browser.importRequest = ImportRequest()
                        }
                        .buttonStyle(.look(.main))
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if shown.isEmpty { Text("Nothing matches “\(search)”.").font(Look.body).foregroundStyle(.look(Look.muted)) }
                        else {
                            SettingsRows(shown) { entry in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(entry.value).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle)
                                        Text("\(entry.site ?? "From Chrome"), \(entry.field)").font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    LookIcon("trash", "Forget it", size: 13) { forget(entry) }
                                }
                            }
                        }
                        HStack(alignment: .top, spacing: 12) {
                            SettingsNote("Offered when you click a field of the same name. Passwords, cards and codes are never kept here.")
                            Spacer(minLength: 8)
                            Button("Forget all", action: askClear).buttonStyle(.look(.quietDanger))
                        }
                        .padding(.top, 4)
                    }
                    .settingsMargins()
                    .padding(.bottom, 32)
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: profile) { load() }
    }

    private var shown: [FormEntry] {
        let q = search.lowercased()
        let list = q.isEmpty ? entries : entries.filter { "\($0.value) \($0.site ?? "") \($0.field)".lowercased().contains(q) }
        return Array(list.prefix(500))
    }

    private func load() { entries = FormEntries.all(profile: profile).sorted { $0.lastUsed > $1.lastUsed } }

    private func forget(_ entry: FormEntry) {
        FormEntries.remove(entry, profile: profile)
        load()
    }

    private func askClear() {
        Task {
            if await Dialogs.shared.confirm("Forget all of them?", "\(entries.count == 1 ? "The one you typed" : "All \(entries.count.formatted())") won’t be offered any more.", action: "Forget all", danger: true) {
                FormEntries.clear(profile: profile)
                load()
            }
        }
    }
}

// MARK: - Privacy

private struct PrivacyPane: View {
    @Environment(Browser.self) private var browser
    @AppStorage("settings.profile") private var profile = ""
    @State private var range = 0
    @State private var cookies = false
    @State private var cache = true
    @State private var history = true
    @State private var done: String?

    var body: some View {
        SettingsPage("Privacy", accessory: { ProfilePicker(profile: $profile) }) {
            SettingsGroup("Clear what you browsed", footer: "Passwords, cards and form entries have their own pages.") {
                SettingsLine("From") {
                    LookSwitch([.init(0, "Last hour"), .init(1, "Today"), .init(2, "All time")], on: range, box: Look.card) { range = $0; done = nil }
                }
                SettingsLine("History") { Toggle("History", isOn: $history).settingsSwitch() }
                SettingsLine("Cookies", "Signs you out of most sites") { Toggle("Cookies", isOn: $cookies).settingsSwitch() }
                SettingsLine("Saved pictures and files") { Toggle("Saved pictures and files", isOn: $cache).settingsSwitch() }
                SettingsLine("Clear now", done) { Button("Clear") { clear() }.disabled(!cookies && !cache && !history) }
            }
        }
        .onChange(of: profile) { done = nil }
    }

    private func clear() {
        guard let target = AppState.shared.profiles.first(where: { $0.id == profile }) else { return }
        let since: Date = switch range {
        case 0: .now.addingTimeInterval(-3600)
        case 1: Calendar.current.startOfDay(for: .now)
        default: .distantPast
        }
        if history { browser.history.clear(since: since, profile: profile) }
        var types = Set<String>()
        let caches: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache]
        if cache { types.formUnion(caches) }
        if cookies { types.formUnion(WKWebsiteDataStore.allWebsiteDataTypes().subtracting(caches)) }
        Task {
            if !types.isEmpty { await target.dataStore.removeData(ofTypes: types, modifiedSince: since) }
            done = "Cleared"
        }
    }
}

/// A site's icon from the favicon cache, or a globe.
private struct FaviconView: View {
    let host: String
    var body: some View {
        Group {
            if let image = FaviconStore.shared.cached(host) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: "globe").foregroundStyle(.look(Look.faint))
            }
        }
        .frame(width: 16, height: 16)
    }
}
