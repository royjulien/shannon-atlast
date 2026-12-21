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
        Picker("Profile", selection: $profile) {
            ForEach(AppState.shared.profiles) { Text($0.name).tag($0.id) }
        }
        .labelsHidden()
        .fixedSize()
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

/// General: Shannon as the browser for the rest of the Mac.
private struct BrowserGroup: View {
    @AppStorage("downloads.folder") private var folder = ""
    @AppStorage(ProfileSwitcher.ownWindowsKey) private var ownWindows = false
    @AppStorage(LoadingAhead.key, store: Atlast.defaults) private var loadAhead = true
    private var ads: AdBlocking { .shared }
    @State private var isDefault = false

    var body: some View {
        SettingsGroup("Browser") {
            SettingsLine("Default browser", isDefault ? "Links in Mail, Messages and other apps open in Shannon." : "Links in Mail, Messages and other apps open in another browser.") {
                if isDefault {
                    Label("Shannon", systemImage: "checkmark").foregroundStyle(.secondary)
                } else {
                    Button("Make Default…") {
                        Task {
                            for scheme in ["http", "https"] {
                                try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: scheme)
                            }
                            check()
                        }
                    }
                }
            }
            SettingsLine("Open profiles in their own window", "Picking another profile opens it in a window of its own, or goes to the one it has.") {
                Toggle("Open profiles in their own window", isOn: $ownWindows).settingsSwitch()
            }
            SettingsLine("Block ads and trackers", "Pages load faster. Google, Shopify, QuickBooks, PayPal, Stripe and Claude are never touched; a site that needs its ads gets them back from the shield in the address bar. Ad servers list by Peter Lowe (pgl.yoyo.org).") {
                Toggle("Block ads and trackers", isOn: Binding(get: { ads.enabled }, set: { ads.enabled = $0 })).settingsSwitch()
            }
            SettingsLine("Load pages ahead", "A site you’ve been to starts loading as the address bar completes to it, and a link’s site is reached as you point at it.") {
                Toggle("Load pages ahead", isOn: $loadAhead).settingsSwitch()
            }
            SettingsLine("Downloads", DownloadCenter.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) {
                if !folder.isEmpty { Button("Reset") { folder = "" } }
                Button("Change…") { choose() }
            }
        }
        .onAppear(perform: check)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in check() }
    }

    private func check() {
        isDefault = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)?.standardizedFileURL
            == Bundle.main.bundleURL.standardizedFileURL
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
        SettingsGroup("Other apps", footer: "Chats in Shannon always use its browser. These let other apps use it too, signed in as your profiles.") {
            SettingsLine("Claude desktop", desktopDetail) { desktopControl }
            SettingsLine("Another app", "Any app that supports MCP, with this command.") {
                Button(copied ? "Copied" : "Copy Command") { browser.connector.copySetup(); copied = true }.help(ClaudeConnector.command)
            }
        }
        .onAppear { browser.connector.refresh() }
    }

    private var desktopDetail: String {
        if case .failed(let message) = browser.connector.desktop { return message }
        return browser.connector.desktopNeedsRestart ? "Restart Claude to finish." : "Chats in the Claude app."
    }

    @ViewBuilder private var desktopControl: some View {
        let connector = browser.connector
        if connector.desktopNeedsRestart { Button("Restart Claude") { connector.restartDesktop() } }
        switch connector.desktop {
        case .checking, .connecting: ProgressView().controlSize(.small)
        case .connected: Label("On", systemImage: "checkmark").foregroundStyle(.secondary)
        case .notInstalled: Text("Not installed").foregroundStyle(.secondary)
        case .notConnected, .failed: Button("Turn On") { connector.connectDesktop() }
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
                TextField("Search", text: $query).textFieldStyle(.roundedBorder).frame(width: 150)
                ProfilePicker(profile: $profile)
            }
            if locked {
                ContentUnavailableView {
                    Label("Passwords are locked", systemImage: "lock")
                } description: {
                    Text("Unlock once with Touch ID to list this profile's accounts.")
                } actions: {
                    Button("Unlock") { unlock() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let logins, !logins.isEmpty || !never.isEmpty {
                List {
                    Section {
                        ForEach(filtered(logins), id: \.self) { login in row(login) }
                    } footer: {
                        Text("\(logins.count) saved · kept in your Mac's keychain. Showing or copying a password asks for Touch ID. Claude never sees them.")
                            .font(Look.label).foregroundStyle(.secondary)
                    }
                    if !never.isEmpty {
                        Section("Never saved for") {
                            ForEach(never, id: \.self) { site in
                                HStack {
                                    Text(site)
                                    Spacer()
                                    Button("Remove") {
                                        never.removeAll { $0 == site }
                                        PasswordSaver.setNever(never, profile: profile)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, 18, for: .scrollContent)
            } else {
                ContentUnavailableView("No saved passwords", systemImage: "key",
                                       description: Text("Sign in to a site and Shannon offers to save the password."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                if fromChrome > 0 {
                    Text("\(fromChrome.formatted()) more in Chrome, offered when you sign in to a site")
                        .font(Look.label).foregroundStyle(.secondary)
                }
                Spacer()
                Menu("Import Passwords") {
                    ForEach(PasswordImport.installed) { browser in
                        Button("From \(browser.name)…") {
                            guard let target = current else { return }
                            Task { await PasswordImport.fromBrowser(browser, into: target); load() }
                        }
                    }
                    Button("From Safari or the Passwords App…") {
                        guard let target = current else { return }
                        Task { await PasswordImport.fromPasswordsApp(into: target); load() }
                    }
                    Divider()
                    Button("From a File (Firefox, 1Password, Bitwarden…)…") {
                        guard let target = current else { return }
                        Task { await PasswordImport.fromFile(into: target); load() }
                    }
                }
                .fixedSize()
                .help("Bring passwords over from another browser or password app")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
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

    private func ask(_ login: SavedLogin) {
        Task {
            if await Dialogs.shared.confirm("Delete this password?", "\(login.username.isEmpty ? "The account" : login.username) on \(login.host) won’t be filled in any more.",
                                            action: "Delete password", danger: true) { delete(login) }
        }
    }

    private func row(_ login: SavedLogin) -> some View {
        HStack(spacing: 10) {
            FaviconView(host: login.host)
            VStack(alignment: .leading, spacing: 2) {
                Text(login.host).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(login.username.isEmpty ? "(no username)" : login.username)
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
            }
            Spacer()
            Text(revealed[login] ?? "••••••••")
                .font(.system(size: 12, design: revealed[login] == nil ? .default : .monospaced))
                .textSelection(.enabled)
                .lineLimit(1)
                .frame(maxWidth: 160, alignment: .trailing)
            Button { reveal(login) } label: { Image(systemName: revealed[login] == nil ? "eye" : "eye.slash") }
                .buttonStyle(.borderless).help(revealed[login] == nil ? "Show" : "Hide")
            Button { copy(login) } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless).help("Copy password")
            Button { ask(login) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).help("Delete")
        }
        .padding(.vertical, 2)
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

// MARK: - Cards

private struct CardsPane: View {
    @AppStorage("settings.profile") private var profile = ""
    @State private var cards: [CardSummary] = []

    var body: some View {
        VStack(spacing: 0) {
            SettingsTitle("Cards") { ProfilePicker(profile: $profile) }
            if cards.isEmpty {
                ContentUnavailableView("No saved cards", systemImage: "creditcard",
                                       description: Text("Cards come from Chrome: use Import Again in the profile menu. Cards kept only in a Google account can't be brought over."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        ForEach(cards, id: \.id) { card in
                            HStack(spacing: 10) {
                                Image(systemName: "creditcard.fill").foregroundStyle(.secondary).frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(card.nickname.isEmpty ? card.network : card.nickname) •••• \(card.last4)")
                                        .font(.system(size: 13, weight: .medium))
                                    Text([String(format: "Expires %02d/%02d", card.month, card.year % 100), card.name]
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.system(size: 12)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button { ask(card) } label: { Image(systemName: "trash") }
                                    .buttonStyle(.borderless).help("Delete")
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        Text("Filled after Touch ID when you click a card field. The security code is never saved.")
                            .font(Look.label).foregroundStyle(.secondary)
                    }
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, 18, for: .scrollContent)
            }
        }
        .onAppear(perform: load)
        .onChange(of: profile) { load() }
    }

    private func ask(_ card: CardSummary) {
        Task {
            if await Dialogs.shared.confirm("Delete this card?", "\(card.network) ending in \(card.last4) won’t be filled in any more.", action: "Delete card", danger: true) { delete(card) }
        }
    }

    private func load() { cards = CardVault.summaries(profile: profile) }

    private func delete(_ card: CardSummary) {
        let profile = profile
        Task {
            await Task.detached {
                let rest = CardVault.load(profile: profile).filter { $0.id != card.id }
                try? CardVault.save(rest, profile: profile)
            }.value
            load()
        }
    }
}

// MARK: - Form entries

/// What you typed in forms, offered again under the same fields (see `FormEntries`).
private struct EntriesPane: View {
    @AppStorage("settings.profile") private var profile = ""
    @State private var entries: [FormEntry] = []
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            SettingsTitle("Form Entries") {
                HStack(spacing: 8) {
                    if !entries.isEmpty { TextField("Search", text: $search).textFieldStyle(.roundedBorder).frame(width: 150) }
                    ProfilePicker(profile: $profile)
                }
            }
            if entries.isEmpty {
                ContentUnavailableView("Nothing saved yet", systemImage: "character.cursor.ibeam",
                                       description: Text("What you type in a form (an ID, an order number, an address) is offered again the next time you click that field. Chrome’s are brought over with the rest when you import."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        ForEach(shown, id: \.self) { entry in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.value).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                    Text("\(entry.site ?? "From Chrome") · \(entry.field)").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Button { forget(entry) } label: { Image(systemName: "trash") }
                                    .buttonStyle(.borderless).help("Forget")
                            }
                            .padding(.vertical, 2)
                        }
                    } footer: {
                        HStack {
                            Text("Offered when you click a field of the same name: this site’s first. Passwords, cards and codes are never kept.")
                                .font(Look.label).foregroundStyle(.secondary)
                            Spacer()
                            Button("Forget All…", role: .destructive, action: askClear)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, 18, for: .scrollContent)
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
            if await Dialogs.shared.confirm("Forget all form entries?", "\(entries.count.formatted()) entries won’t be offered any more.", action: "Forget All", danger: true) {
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
    @State private var history = false
    @State private var done: String?

    var body: some View {
        SettingsPage("Privacy", accessory: { ProfilePicker(profile: $profile) }) {
            SettingsGroup("Clear browsing data", footer: "Passwords and cards have their own pages.") {
                SettingsLine("Time range") {
                    Picker("Time range", selection: $range) {
                        Text("The last hour").tag(0)
                        Text("Today").tag(1)
                        Text("All time").tag(2)
                    }
                    .labelsHidden().fixedSize()
                }
                SettingsLine("History") { Toggle("History", isOn: $history).settingsSwitch() }
                SettingsLine("Cookies and site data", "Signs you out of most sites in this profile.") {
                    Toggle("Cookies and site data", isOn: $cookies).settingsSwitch()
                }
                SettingsLine("Cached images and files") { Toggle("Cached images and files", isOn: $cache).settingsSwitch() }
                HStack {
                    if let done { Text(done).font(.system(size: 12)).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Clear Data") { clear() }.disabled(!cookies && !cache && !history)
                }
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
            done = "Cleared."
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
                Image(systemName: "globe").foregroundStyle(.secondary)
            }
        }
        .frame(width: 16, height: 16)
    }
}
