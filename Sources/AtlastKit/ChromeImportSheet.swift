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
        job.set("logins", .done, "\(added.formatted()) cookies from \(sites.formatted()) sites · site data for \(stored.formatted())")
        FaviconStore.shared.save(data.favicons)

        job.set("passwords", .working)
        let id = profile.id, passwords = data.passwords
        var savedPasswords = 0
        do {
            // Ones saved here stay.
            try await Task.detached { try PasswordVault.add(passwords, profile: id) }.value
            savedPasswords = passwords.count
        } catch {
            job.set("passwords", .failed, error.localizedDescription)
        }

        let cards = data.cards
        var savedCards = 0
        do {
            try await Task.detached { try CardVault.save(cards, profile: id) }.value
            savedCards = cards.count
        } catch {
            job.set("passwords", .failed, error.localizedDescription)
        }
        let entries = data.entries
        await Task.detached { FormEntries.importChrome(entries, profile: id) }.value
        if job.steps.first(where: { $0.id == "passwords" })?.state != .failed {
            job.set("passwords", .done, "\(savedPasswords.formatted()) passwords, \(savedCards.formatted()) cards, \(entries.count.formatted()) form entries · shown when you click a field")
        }

        history.merge(data.history, profile: profile.id)
        job.set("history", .done, "\(data.history.count.formatted()) pages")

        profile.bookmarks = data.bookmarks
        profile.saveBookmarks()
        let links = data.bookmarks.flatMap(\.links).count
        job.set("bookmarks", .done, "\(links.formatted()) bookmarks · ⌥⌘B")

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
        ].joined(separator: " · ")))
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
        DialogFrame("Add profiles from Chrome", width: 580, close: { if job.phase != .running { close() } }) {
            Text("Each Chrome profile you pick gets a profile of its own here, with its sign-ins, passwords, history, bookmarks and open tabs.")
                .font(Look.reading).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            switch job.phase {
            case .choosing: chooser
            case .finished where job.total > 1: summary
            default: progress
            }
        } leading: {
            if job.phase == .finished {
                Button("Import more") { selection = []; job.phase = .choosing }.buttonStyle(.look(.plain, height: 34))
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
            ContentUnavailableView("No Chrome profiles", systemImage: "person.crop.circle.badge.questionmark",
                                   description: Text("Google Chrome isn’t on this Mac."))
                .frame(height: 220)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(chromeProfiles.count) Chrome profiles").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    if !notYetImported.isEmpty {
                        let all = Set(notYetImported.map(\.id))
                        Button(selection.isSuperset(of: all) ? "Deselect all" : "Select all not here yet") {
                            selection = selection.isSuperset(of: all) ? [] : all
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                    }
                }
                .padding(.horizontal, 4)
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(chromeProfiles) { profile in
                            ChromeProfileRow(profile: profile, picture: pictures[profile.id],
                                             imported: browser.profile(forChrome: profile) != nil,
                                             selected: selection.contains(profile.id))
                                .onTapGesture {
                                    if selection.contains(profile.id) { selection.remove(profile.id) } else { selection.insert(profile.id) }
                                }
                        }
                    }
                    .padding(4)
                }
                .frame(height: min(CGFloat(chromeProfiles.count) * 52 + 8, 380))
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
            }

            Label {
                Text(job.verified
                     ? "You've already confirmed it's you; these go straight through."
                     : "You'll confirm once with Touch ID or your Mac password. macOS then asks to let Shannon use Chrome's “Chrome Safe Storage” key: enter your password and choose Always Allow.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "lock.shield")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let profile = job.profile {
                HStack(spacing: 10) {
                    ProfileAvatar(name: profile.name, tint: profile.tint, picture: profile.picture, size: 28)
                    Text(profile.name).font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if job.total > 1 {
                        Text("\(job.position) of \(job.total)").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 4)
            }
            ForEach(job.steps) { step in
                HStack(spacing: 10) {
                    Group {
                        switch step.state {
                        case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
                        case .working: ProgressView().controlSize(.small)
                        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.look(Look.done))
                        case .failed: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.look(Look.needsYou))
                        }
                    }
                    .frame(width: 18)
                    Text(step.title).font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text(step.detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(height: 22)
            }
            if case .failed(let message) = job.phase {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.look(Look.needsYou))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
    }

    /// After several profiles: one line each.
    private var summary: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(job.results) { result in
                    HStack(spacing: 12) {
                        ProfileAvatar(name: result.profile.name, tint: result.profile.tint, picture: result.profile.picture, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(result.profile.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(result.summary).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.look(Look.done))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 48)
                }
            }
            .padding(4)
        }
        .frame(height: min(CGFloat(job.results.count) * 52 + 8, 380))
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
    }

    @ViewBuilder
    private var footer: some View {
        switch job.phase {
        case .choosing:
            Button("Cancel", action: close).buttonStyle(.look(.plain, height: 34))
            Button(importTitle) { start(selected) }.buttonStyle(.look(.main, height: 34)).disabled(selected.isEmpty)
        case .running:
            Button("Importing…") {}.buttonStyle(.look(.main, height: 34)).disabled(true)
        case .finished:
            Button("Done", action: close).buttonStyle(.look(.plain, height: 34))
            if let profile = job.results.first?.profile {
                Button("Open \(profile.name)") { browser.switchProfile(profile); close() }.buttonStyle(.look(.main, height: 34))
            }
        case .failed:
            Button("Back") { job.phase = .choosing }.buttonStyle(.look(.plain, height: 34))
            Button("Try again") {
                // Carry on from the profile that failed.
                let done = Set(job.results.compactMap { $0.profile.chromeID })
                start(selected.filter { !done.contains($0.id) })
            }
            .buttonStyle(.look(.main, height: 34))
        }
    }

    private var importTitle: String {
        if selected.count > 1 { return "Import \(selected.count) Profiles" }
        if let one = selected.first, browser.profile(forChrome: one) != nil { return "Import Again" }
        return "Import"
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            ProfileAvatar(name: profile.name, tint: Color(argb: profile.color), picture: picture, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(profile.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if !profile.email.isEmpty {
                    Text(profile.email).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if imported {
                Text("Here already")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18))
                .foregroundStyle(.look(selected ? Look.done : Look.quiet))
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 8)
                    .fill(scheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.95))
            }
        }
        .contentShape(.rect)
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
