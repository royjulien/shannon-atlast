import SwiftUI
import WebKit

struct ImportRequest: Identifiable {
    let id = UUID()
    /// A Chrome folder name to preselect (for "Import Again").
    var chromeID: String?
}

/// Progress of a Chrome import (one or several profiles). It's Shannon's, not the sheet's that shows it: the sheet
/// can be closed and the import goes on, and opening it again shows how far it is.
@MainActor @Observable
final class ChromeImportJob {
    static let shared = ChromeImportJob()

    enum Phase: Equatable { case choosing, running, finished, failed(String) }
    enum State { case waiting, working, done, failed }

    struct Step: Identifiable {
        let id: String
        let title: String
        var detail = ""
        var state = State.waiting
    }

    struct Result: Identifiable {
        var id: String { profile.id }
        let profile: Profile
        let summary: String
    }

    var phase = Phase.choosing
    var steps: [Step] = []
    var profile: Profile?
    var position = 0
    var total = 0
    var results: [Result] = []
    /// What was picked, to carry on from where it failed.
    var sources: [ChromeProfile] = []
    /// Asked once per sheet: importing more profiles right after doesn't ask again.
    var verified = false
    /// Chrome's key, read once per sheet.
    @ObservationIgnored var key: Data?
    /// Sheets on it, in any window.
    @ObservationIgnored var watchers = 0

    /// A sheet opens on it: on what's going on, or didn't work while nobody looked; else from the start.
    func open() {
        watchers += 1
        if watchers > 1 { return }
        switch phase {
        case .running, .failed: return
        case .choosing, .finished: startOver()
        }
    }

    func close() {
        watchers -= 1
        if watchers == 0, phase != .running { startOver() }
    }

    private func startOver() {
        phase = .choosing
        (results, sources, verified, key, profile) = ([], [], false, nil, nil)
    }

    func reset() {
        steps = [
            Step(id: "verify", title: "Confirm it's you"),
            Step(id: "read", title: "Read Chrome's data"),
            Step(id: "logins", title: "Sign-ins"),
            Step(id: "passwords", title: "Passwords and cards"),
            Step(id: "history", title: "History"),
            Step(id: "bookmarks", title: "Bookmarks"),
            Step(id: "tabs", title: "Open tabs"),
        ]
        profile = nil
        phase = .running
    }

    func set(_ id: String, _ state: State, _ detail: String? = nil) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[index].state = state
        if let detail { steps[index].detail = detail }
    }
}

extension Browser {
    /// Brings Chrome profiles over, one after another, after a single Touch ID or password check.
    /// Each becomes a profile of its own; importing the same Chrome profile again refreshes it.
    func importChrome(_ sources: [ChromeProfile], job: ChromeImportJob) async {
        guard !sources.isEmpty, job.phase != .running else { return }
        job.sources = sources
        job.results = []
        job.total = sources.count
        job.position = 1
        job.reset()
        #if DEBUG
        if ChromeStandIn.on { job.verified = true }
        #endif
        if !job.verified {
            job.set("verify", .working, "Touch ID or your Mac password")
            let reason = sources.count == 1 ? "import “\(sources[0].name)” from Chrome"
                                            : "import \(sources.count) profiles from Chrome"
            guard await PasswordVault.verify(reason) else {
                job.phase = .choosing
                return
            }
            job.verified = true
        }
        job.set("verify", .done, "")
        do {
            let key: Data
            if let known = job.key { key = known } else {
                job.set("read", .working, "macOS asks to let Shannon use Chrome’s key")
                key = try await Task.detached { try ChromeImporter.safeStorageKey() }.value
                job.key = key
            }
            // While one is put in its place, the next is read.
            func reading(_ i: Int) -> Task<ChromeData, Error>? {
                sources.indices.contains(i) ? Task.detached { [source = sources[i]] in try ChromeImporter.read(source, key: key) } : nil
            }
            var next = reading(0)
            for (index, source) in sources.enumerated() {
                job.position = index + 1
                job.reset()
                job.set("verify", .done, "")
                job.set("read", .working, "")
                guard let now = next else { break }
                let data = try await now.value
                next = reading(index + 1)
                job.set("read", .done, "")
                await bring(data, from: source, job: job)
            }
            job.phase = .finished
        } catch {
            job.set("read", .failed, "")
            job.phase = .failed(error.localizedDescription)
            // Nobody's looking: this needs you.
            if job.watchers == 0 { (app.windows.compactMap(\.browser).first { $0 === self } ?? app.windows.compactMap(\.browser).first)?.importRequest = ImportRequest() }
        }
    }

    /// Puts what one Chrome profile has in its place here. Its parts have nothing to do with each other, so they go
    /// side by side, and what's slow is done away from the window.
    private func bring(_ data: ChromeData, from source: ChromeProfile, job: ChromeImportJob) async {
        let profile = adopt(source)
        job.profile = profile
        async let sites = bringSignIns(data, into: profile, job: job)
        async let secrets = bringPasswords(data, into: profile, job: job)
        async let icons: Void = FaviconStore.shared.save(data.favicons)

        job.set("history", .working)
        await history.merge(data.history, profile: profile.id)
        job.set("history", .done, "\(data.history.count.formatted()) pages")

        profile.bookmarks = Bookmark.merging(data.bookmarks, into: profile.bookmarks)
        profile.saveBookmarks()
        let links = data.bookmarks.flatMap(\.links).count
        job.set("bookmarks", .done, "\(links.formatted()) bookmarks")

        let (siteCount, (savedPasswords, savedCards), _) = await (sites, secrets, icons)

        // Last: a tab opened before its sign-in is here would be signed out.
        let open = Set(profile.tabs.compactMap(\.address))
        let fresh = data.tabs.filter { !open.contains($0.url) }
        for imported in fresh {
            let tab = makeTab(in: profile)
            tab.pendingURL = imported.url
            tab.pendingTitle = imported.title
            profile.tabs.append(tab)
        }
        if profile.selectedTabID == nil { profile.selectedTabID = profile.tabs.first?.id }
        save(profile)
        job.set("tabs", .done, "\(fresh.count.formatted()) tabs, loaded when you open them")

        job.results.append(.init(profile: profile, summary: [
            "\(siteCount.formatted()) sites signed in", "\(savedPasswords.formatted()) passwords", "\(savedCards.formatted()) cards",
            "\(data.history.count.formatted()) pages", "\(links.formatted()) bookmarks", "\(fresh.count.formatted()) tabs",
        ].joined(separator: ", ")))
    }

    /// Cookies, and what sites keep of their own. Returns how many sites have cookies.
    private func bringSignIns(_ data: ChromeData, into profile: Profile, job: ChromeImportJob) async -> Int {
        job.set("logins", .working)
        let records = data.cookies
        let (cookies, sites) = await Task.detached {
            (records.compactMap(\.cookie), Set(records.map { $0.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }).count)
        }.value
        if !cookies.isEmpty { await profile.dataStore.httpCookieStore.setCookies(cookies) }
        let total = data.storage.count
        job.set("logins", .working, "Site data for \(total.formatted()) sites")
        let stored = await SiteStorage.write(data.storage, into: profile.dataStore) { done in
            job.set("logins", .working, "Site data for \(done.formatted()) of \(total.formatted()) sites")
        }
        job.set("logins", .done, "\(cookies.count.formatted()) cookies from \(sites.formatted()) sites, site data for \(stored.formatted())")
        return sites
    }

    /// Passwords, cards and what you typed in forms. Ones saved here stay. Returns how many passwords and cards.
    private func bringPasswords(_ data: ChromeData, into profile: Profile, job: ChromeImportJob) async -> (Int, Int) {
        job.set("passwords", .working)
        let id = profile.id, passwords = data.passwords, cards = data.cards, entries = data.entries
        let (savedPasswords, savedCards, problem) = await Task.detached {
            var saved = (passwords: 0, cards: 0), problem: String?
            do { try PasswordVault.add(passwords, profile: id); saved.passwords = passwords.count } catch { problem = error.localizedDescription }
            do { try CardVault.add(cards, profile: id); saved.cards = cards.count } catch { problem = error.localizedDescription }
            FormEntries.importChrome(entries, profile: id)
            return (saved.passwords, saved.cards, problem)
        }.value
        if let problem { job.set("passwords", .failed, problem) } else {
            job.set("passwords", .done, "\(savedPasswords.formatted()) passwords, \(savedCards.formatted()) cards, \(entries.count.formatted()) form entries")
        }
        return (savedPasswords, savedCards)
    }
}

struct ChromeImportSheet: View {
    let request: ImportRequest
    @Environment(Browser.self) private var browser
    let close: () -> Void
    @State private var chromeProfiles: [ChromeProfile] = []
    @State private var pictures: [String: NSImage] = [:]
    @State private var selection: Set<String> = []
    private var job: ChromeImportJob { .shared }

    private var selected: [ChromeProfile] { chromeProfiles.filter { selection.contains($0.id) } }
    private var notYetImported: [ChromeProfile] { chromeProfiles.filter { browser.profile(forChrome: $0) == nil } }

    var body: some View {
        DialogFrame("Bring your Chrome over", width: 560, close: close) {
            Text("Each Chrome profile gets one of its own here, with its sign-ins, passwords, cards, history, bookmarks and open tabs.")
                .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            switch job.phase {
            case .choosing: chooser
            case .finished where job.total > 1: summary
            default: progress
            }
        } leading: {
            if job.phase == .finished {
                Button("Bring more over") { selection = []; job.phase = .choosing }.buttonStyle(.look)
            }
        } buttons: { footer }
        .onAppear { job.open() }
        .onDisappear { job.close() }
        .task {
            chromeProfiles = ChromeProfile.all()
            if let id = request.chromeID { selection = [id] }
            for profile in chromeProfiles {
                if let url = profile.picture { pictures[profile.id] = NSImage(contentsOf: url) }
            }
        }
    }

    @ViewBuilder
    private var chooser: some View {
        if chromeProfiles.isEmpty {
            LookEmpty("No Chrome here", "Google Chrome isn’t on this Mac, or it has no profiles yet.", symbol: "person.crop.circle").frame(height: 240)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(chromeProfiles.count == 1 ? "One Chrome profile" : "\(chromeProfiles.count) Chrome profiles").font(Look.bodyStrong).foregroundStyle(.look(Look.muted))
                    Spacer()
                    if !notYetImported.isEmpty, chromeProfiles.count > 1 {
                        let all = Set(notYetImported.map(\.id)), has = selection.isSuperset(of: all)
                        LookLink(has ? "Pick none" : "Pick all that aren’t here yet") { selection = has ? [] : all }
                    }
                }
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(chromeProfiles) { profile in
                            if profile.id != chromeProfiles.first?.id { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
                            ChromeProfileRow(profile: profile, picture: pictures[profile.id],
                                             imported: browser.profile(forChrome: profile) != nil,
                                             selected: selection.contains(profile.id)) {
                                if selection.contains(profile.id) { selection.remove(profile.id) } else { selection.insert(profile.id) }
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(CGFloat(chromeProfiles.count) * 53, 340))
                .settingsBox()
            }
            Text(job.verified
                 ? "You’ve already shown it’s you, so these go straight through."
                 : "Your Mac checks it’s you once. Then it asks to let Shannon use Chrome’s “Chrome Safe Storage” key: type your Mac password and pick Always Allow.")
                .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let profile = job.profile {
                HStack(spacing: 10) {
                    ProfileAvatar(name: profile.name, tint: profile.tint, picture: profile.picture, size: 28)
                    Text(profile.name).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                    Spacer()
                    if job.total > 1 { Text("\(job.position) of \(job.total)").font(Look.body).foregroundStyle(.look(Look.muted)) }
                }
            }
            ForEach(job.steps) { step in
                HStack(spacing: 12) {
                    Group {
                        switch step.state {
                        case .waiting: Circle().strokeBorder(.look(Look.fieldEdge), lineWidth: 1.5).frame(width: 14, height: 14)
                        case .working: ProgressView().controlSize(.small)
                        case .done: Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.look(Look.running))
                        case .failed: Image(systemName: "exclamationmark.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(.look(Look.danger))
                        }
                    }
                    .frame(width: 18)
                    .accessibilityHidden(true)
                    Text(step.title).font(Look.body).foregroundStyle(.look(step.state == .waiting ? Look.muted : Look.text))
                    Spacer()
                    Text(step.detail).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1)
                }
                .frame(height: 22)
            }
            if job.phase == .running {
                Text("You can close this. It carries on, and you can use Shannon meanwhile.")
                    .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
            }
            if case .failed(let message) = job.phase {
                Text(message).font(Look.body).foregroundStyle(.look(Look.danger)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .settingsBox()
    }

    /// After several profiles: one line each.
    private var summary: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(job.results) { result in
                    if result.id != job.results.first?.id { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
                    HStack(spacing: 12) {
                        ProfileAvatar(name: result.profile.name, tint: result.profile.tint, picture: result.profile.picture, size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(result.profile.name).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                            Text(result.summary).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.look(Look.running)).accessibilityLabel("Done")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(CGFloat(job.results.count) * 76, 360))
        .settingsBox()
    }

    @ViewBuilder
    private var footer: some View {
        switch job.phase {
        case .choosing:
            Button("Cancel", action: close).buttonStyle(.look)
            Button(importTitle) { start(selected) }.buttonStyle(.look(.main)).disabled(selected.isEmpty)
        case .running:
            Button("Close, and carry on", action: close).buttonStyle(.look)
        case .finished:
            Button("Done", action: close).buttonStyle(.look)
            if let profile = job.results.first?.profile {
                Button("Open \(profile.name)") { browser.switchProfile(profile); close() }.buttonStyle(.look(.main))
            }
        case .failed:
            Button("Back") { job.phase = .choosing }.buttonStyle(.look)
            Button("Try again") {
                // Carry on from the profile that failed.
                let done = Set(job.results.compactMap { $0.profile.chromeID })
                start(job.sources.filter { !done.contains($0.id) })
            }
            .buttonStyle(.look(.main))
        }
    }

    private var importTitle: String {
        if selected.count > 1 { return "Bring \(selected.count) over" }
        if let one = selected.first, browser.profile(forChrome: one) != nil { return "Bring it over again" }
        return "Bring it over"
    }

    private func start(_ profiles: [ChromeProfile]) {
        Task { [browser, job] in await browser.importChrome(profiles, job: job) }
    }
}

private struct ChromeProfileRow: View {
    let profile: ChromeProfile
    let picture: NSImage?
    let imported: Bool
    let selected: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                LookCheck(on: selected)
                ProfileAvatar(name: profile.name, tint: Color(argb: profile.color), picture: picture, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.name).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                    if !profile.email.isEmpty { Text(profile.email).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1) }
                }
                Spacer()
                if imported { Text("Here already").font(Look.body).foregroundStyle(.look(Look.muted)) }
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(.look(Look.on).opacity(hovering ? 0.5 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A profile's account picture, or its colour with the first letter of its name.
struct ProfileAvatar: View {
    let name: String
    let tint: Color
    let picture: NSImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let picture {
                Image(nsImage: picture).resizable().interpolation(.high).scaledToFill()
            } else {
                tint.overlay(
                    Text(String(name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.45, weight: .semibold))
                        .foregroundStyle(.white)
                )
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}

/// Writes imported localStorage into a profile's store. Each site's storage is reached by opening a
/// blank page that WebKit treats as being on that site, so nothing is downloaded and no site runs.
@MainActor
enum SiteStorage {
    /// Returns how many sites got their data; `progress` hears it on the way.
    static func write(_ storage: [String: [String: String]], into store: WKWebsiteDataStore, progress: @escaping @MainActor (Int) -> Void = { _ in }) async -> Int {
        guard !storage.isEmpty else { return 0 }
        let work = Work(storage, progress)
        let pages = (0..<min(lanes, storage.count)).map { _ in page(in: store) }
        let tasks = pages.map { page in Task { await work.fill(from: page) } }
        for task in tasks { await task.value }
        return work.written
    }

    /// Pages at work side by side. More than three gain nothing: they all wait for the same storage.
    private static let lanes = 3

    /// The sites still to do.
    @MainActor private final class Work {
        private var left: [(origin: String, items: [String: String])]
        private(set) var written = 0
        private let progress: @MainActor (Int) -> Void

        init(_ storage: [String: [String: String]], _ progress: @escaping @MainActor (Int) -> Void) {
            left = storage.map { ($0.key, $0.value) }
            self.progress = progress
        }

        func fill(from webView: WKWebView) async {
            let loader = BlankLoader()
            webView.navigationDelegate = loader
            defer { webView.navigationDelegate = nil }
            while let (origin, items) = left.popLast() {
                guard let base = URL(string: origin + "/"), await loader.load(webView, base: base) else { continue }
                // Values already in Atlast (you signed in here since) are kept.
                let script = """
                for (const [k, v] of Object.entries(items)) {
                  try { if (localStorage.getItem(k) === null) localStorage.setItem(k, v); } catch (e) {}
                }
                return location.origin;
                """
                let there = try? await webView.callAsyncJavaScript(script, arguments: ["items": items], in: nil, contentWorld: .defaultClient)
                guard there as? String == origin else { continue }
                written += 1
                if written % 50 == 0 { progress(written) }
            }
        }
    }

    private static func page(in store: WKWebsiteDataStore) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        if let pool = stayingPut() { config.setValue(pool, forKey: "processPool") }
        return WKWebView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), configuration: config)
    }

    /// WebKit starts a new process for each site a page goes to: sixty milliseconds of the window's own time, for
    /// each of what may be two thousand sites. No site runs in these pages, so one process can do them all. nil: this
    /// macOS doesn't offer it, and it's done the slow way.
    private static func stayingPut() -> WKProcessPool? {
        let key = "processSwapsOnNavigation", make = NSSelectorFromString("_initWithConfiguration:")
        guard let type = NSClassFromString("_WKProcessPoolConfiguration") as? NSObject.Type, WKProcessPool.instancesRespond(to: make) else { return nil }
        let choice = type.init()
        guard choice.responds(to: NSSelectorFromString("setProcessSwapsOnNavigation:")) else { return nil }
        choice.setValue(false, forKey: key)
        guard let blank = (WKProcessPool.self as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() else { return nil }
        return blank.perform(make, with: choice)?.takeRetainedValue() as? WKProcessPool
    }

    private final class BlankLoader: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Bool, Never>?

        func load(_ webView: WKWebView, base: URL) async -> Bool {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                webView.loadHTMLString("<!doctype html><title></title>", baseURL: base)
            }
        }

        private func finish(_ ok: Bool) {
            continuation?.resume(returning: ok)
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(false) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(false) }
        // This site is lost, not the others after it.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(false) }
    }
}
