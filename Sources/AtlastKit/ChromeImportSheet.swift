import SwiftUI
import WebKit

struct ImportRequest: Identifiable {
    let id = UUID()
    /// A Chrome folder name to preselect (for "Import Again").
    var chromeID: String?
}

/// Progress of a Chrome import (one or several profiles), shown in the sheet.
@MainActor @Observable
final class ChromeImportJob {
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
    /// Asked once per sheet: importing more profiles right after doesn't ask again.
    var verified = false
    /// Chrome's key, read once per sheet.
    @ObservationIgnored var key: Data?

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
        guard !sources.isEmpty else { return }
        job.results = []
        job.total = sources.count
        job.position = 1
        job.reset()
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
        for (index, source) in sources.enumerated() {
            job.position = index + 1
            job.reset()
            job.set("verify", .done, "")
            if let failure = await importOne(source, job: job) {
                job.phase = .failed(failure)
                return
            }
        }
        job.phase = .finished
    }

    /// Imports one profile; returns why it failed, if it did.
    private func importOne(_ source: ChromeProfile, job: ChromeImportJob) async -> String? {
        job.set("read", .working, job.key == nil ? "macOS asks to let Shannon use Chrome’s key" : "")
        let cached = job.key
        let key: Data, data: ChromeData
        do {
            (key, data) = try await Task.detached {
                let key = try cached ?? ChromeImporter.safeStorageKey()
                return (key, try ChromeImporter.read(source, key: key))
            }.value
        } catch {
            job.set("read", .failed, "")
            return error.localizedDescription
        }
        job.key = key
        job.set("read", .done, "")

        let profile = adopt(source)
        job.profile = profile

        job.set("logins", .working)
        let store = profile.dataStore.httpCookieStore
        var added = 0
        for record in data.cookies {
            guard let cookie = record.cookie else { continue }
            await store.setCookie(cookie)
            added += 1
            if added % 250 == 0 { job.set("logins", .working, "\(added) of \(data.cookies.count) cookies") }
        }
        let sites = Set(data.cookies.map { $0.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }).count
        job.set("logins", .working, "Site data for \(data.storage.count) sites")
        let stored = await SiteStorage.write(data.storage, into: profile.dataStore)
        job.set("logins", .done, "\(added.formatted()) cookies from \(sites.formatted()) sites, site data for \(stored.formatted())")
        FaviconStore.shared.save(data.favicons)

        job.set("passwords", .working)
        let id = profile.id, passwords = data.passwords
        var savedPasswords = 0
        do {
            // Ones saved here stay, and so do cards and bookmarks.
            try await Task.detached { try PasswordVault.add(passwords, profile: id) }.value
            savedPasswords = passwords.count
        } catch {
            job.set("passwords", .failed, error.localizedDescription)
        }

        let cards = data.cards
        var savedCards = 0
        do {
            try await Task.detached { try CardVault.add(cards, profile: id) }.value
            savedCards = cards.count
        } catch {
            job.set("passwords", .failed, error.localizedDescription)
        }
        let entries = data.entries
        await Task.detached { FormEntries.importChrome(entries, profile: id) }.value
        if job.steps.first(where: { $0.id == "passwords" })?.state != .failed {
            job.set("passwords", .done, "\(savedPasswords.formatted()) passwords, \(savedCards.formatted()) cards, \(entries.count.formatted()) form entries. They show when you click a field")
        }

        history.merge(data.history, profile: profile.id)
        job.set("history", .done, "\(data.history.count.formatted()) pages")

        profile.bookmarks = Bookmark.merging(data.bookmarks, into: profile.bookmarks)
        profile.saveBookmarks()
        let links = data.bookmarks.flatMap(\.links).count
        job.set("bookmarks", .done, "\(links.formatted()) bookmarks")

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
            "\(sites.formatted()) sites signed in", "\(savedPasswords.formatted()) passwords", "\(savedCards.formatted()) cards",
            "\(data.history.count.formatted()) pages", "\(links.formatted()) bookmarks", "\(fresh.count.formatted()) tabs",
        ].joined(separator: ", ")))
        return nil
    }
}

struct ChromeImportSheet: View {
    let request: ImportRequest
    @Environment(Browser.self) private var browser
    let close: () -> Void
    @State private var chromeProfiles: [ChromeProfile] = []
    @State private var pictures: [String: NSImage] = [:]
    @State private var selection: Set<String> = []
    @State private var job = ChromeImportJob()

    private var selected: [ChromeProfile] { chromeProfiles.filter { selection.contains($0.id) } }
    private var notYetImported: [ChromeProfile] { chromeProfiles.filter { browser.profile(forChrome: $0) == nil } }

    var body: some View {
        DialogFrame("Bring your Chrome over", width: 560, close: { if job.phase != .running { close() } }) {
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
            Button("Bringing it over…") {}.buttonStyle(.look(.main)).disabled(true)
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
                start(selected.filter { !done.contains($0.id) })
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
        Task { await browser.importChrome(profiles, job: job) }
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
    /// Returns how many sites got their data.
    static func write(_ storage: [String: [String: String]], into store: WKWebsiteDataStore) async -> Int {
        guard !storage.isEmpty else { return 0 }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), configuration: config)
        let loader = BlankLoader()
        webView.navigationDelegate = loader
        var written = 0
        for (origin, items) in storage {
            guard let base = URL(string: origin + "/"), await loader.load(webView, base: base) else { continue }
            // Values already in Atlast (you signed in here since) are kept.
            let script = """
            for (const [k, v] of Object.entries(items)) {
              try { if (localStorage.getItem(k) === null) localStorage.setItem(k, v); } catch (e) {}
            }
            return location.origin;
            """
            if let result = try? await webView.callAsyncJavaScript(script, arguments: ["items": items], in: nil, contentWorld: .defaultClient),
               result as? String == origin {
                written += 1
            }
        }
        webView.navigationDelegate = nil
        return written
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
    }
}
