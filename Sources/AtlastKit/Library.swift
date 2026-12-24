import SwiftUI

public enum LibraryList: String, CaseIterable, Sendable { case history, bookmarks, downloads }

/// Where you've been, what you kept and what you downloaded, in one place over the window, whatever it
/// shows. A star keeps a page; a click opens one.
struct LibraryView: View {
    let list: LibraryList
    @Environment(Browser.self) private var browser
    /// The profile it lists: the one you're in, until you pick another here.
    @State private var profileID: String?
    @State private var query = ""
    @FocusState private var searching: Bool

    private var profile: Profile { browser.profiles.first { $0.id == profileID } ?? browser.currentProfile.home }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                LookSwitch([.init(.history, "History", symbol: "clock", help: "History (⌘Y)"),
                            .init(.bookmarks, "Bookmarks", symbol: "star", help: "Bookmarks (⌥⌘B)"),
                            .init(LibraryList.downloads, "Downloads", symbol: "arrow.down.to.line")], on: list) { browser.library = $0 }
                Spacer(minLength: 8)
                if list == .downloads {
                    Button("Open folder") { OtherApp.open(DownloadCenter.folder) }.buttonStyle(.look)
                    if DownloadCenter.shared.items.contains(where: { $0.state != .running }) {
                        Button("Clear list") { DownloadCenter.shared.clear() }.buttonStyle(.look).help("The files stay where they are")
                    }
                } else {
                    picker
                }
                LookIcon("xmark", "Close", keys: "esc") { browser.library = nil }
            }
            if list != .downloads {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(.look(Look.muted))
                    TextField("", text: $query)
                        .textFieldStyle(.plain).focused($searching)
                        .lookPrompt(list == .history ? "Search history" : "Search bookmarks", query)
                        .font(Look.reading)
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    switch list {
                    case .history: history
                    case .bookmarks: bookmarks
                    case .downloads: downloads
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 30, y: 14))
        .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.hairline)))
        .onAppear { searching = true }
        .onChange(of: list) { query = ""; searching = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("History, bookmarks and downloads")
    }

    private var picker: some View {
        Menu {
            Picker("Profile", selection: Binding(get: { profile.id }, set: { profileID = $0 })) {
                ForEach(browser.profiles) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.inline)
        } label: { ProfileLabel(profile: profile) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Which profile’s \(list == .history ? "history" : "bookmarks")")
            .accessibilityLabel("Profile: \(profile.name)")
    }

    /// In the profile it's from; in the tab you're on if that's empty, else a new one.
    private func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        browser.library = nil
        let target: Browser
        if browser.currentProfile.home !== profile {
            browser.showProfile(profile)
            target = browser.window(showing: profile) ?? browser
        } else { target = browser }
        target.open(url)
    }

    // MARK: The lists

    @ViewBuilder private var history: some View {
        let visits = browser.history.search(query.trimmingCharacters(in: .whitespaces), profile: profile.id)
        let kept = Set(profile.bookmarks.flatMap(\.links).map(\.url))
        if visits.isEmpty {
            empty("clock", query.isEmpty ? "No pages yet" : "Nothing found", query.isEmpty ? "Pages you visit in \(profile.name) show up here." : "No page in \(profile.name)’s history matches.")
        }
        ForEach(Self.days(visits), id: \.title) { day in
            VStack(alignment: .leading, spacing: 2) {
                heading(day.title)
                ForEach(day.visits) { visit in
                    LibraryRow(title: visit.title.isEmpty ? Self.host(visit.url) : visit.title, detail: Self.host(visit.url), url: visit.url,
                               trailing: visit.date.formatted(date: .omitted, time: .shortened), starred: kept.contains(visit.url),
                               star: { profile.toggleBookmark(visit.url, title: visit.title) }, open: { open(visit.url) })
                        .contextMenu { Button("Remove from History") { browser.history.remove(visit, profile: profile.id) } }
                }
            }
        }
    }

    @ViewBuilder private var bookmarks: some View {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        let shelves = Self.shelves(profile.bookmarks).compactMap { shelf -> (title: String, links: [Bookmark])? in
            let links = needle.isEmpty ? shelf.links : shelf.links.filter { $0.title.lowercased().contains(needle) || ($0.url ?? "").lowercased().contains(needle) }
            return links.isEmpty ? nil : (shelf.title, links)
        }
        if shelves.isEmpty {
            empty("star", needle.isEmpty ? "No bookmarks yet" : "Nothing found", needle.isEmpty ? "Click the star in the address bar to keep a page." : "No bookmark in \(profile.name) matches.")
        }
        ForEach(Array(shelves.enumerated()), id: \.offset) { _, shelf in
            VStack(alignment: .leading, spacing: 2) {
                heading(shelf.title)
                ForEach(shelf.links) { link in
                    let url = link.url ?? ""
                    LibraryRow(title: link.title.isEmpty ? Self.host(url) : link.title, detail: Self.host(url), url: url, trailing: "", starred: true,
                               star: { profile.removeBookmark(link.id) }, open: { open(url) })
                }
            }
        }
    }

    @ViewBuilder private var downloads: some View {
        let items = DownloadCenter.shared.items
        if items.isEmpty { empty("arrow.down.to.line", "No downloads yet", "Files you download go to \(DownloadCenter.folder.lastPathComponent).") }
        VStack(spacing: 2) { ForEach(items) { DownloadRow(item: $0) } }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Look.labelStrong).foregroundStyle(.look(Look.muted)).padding(.leading, 2).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }

    private func empty(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(.look(Look.muted))
            Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
            Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    // MARK: Sorting

    /// "Today", "Yesterday", then each day by name.
    static func days(_ visits: [Visit], calendar: Calendar = .current) -> [(title: String, visits: [Visit])] {
        var out: [(title: String, visits: [Visit])] = []
        // A page you went back to all day is one row, at the last time.
        var seen = Set<String>()
        for visit in visits {
            let title = calendar.isDateInToday(visit.date) ? "Today" : calendar.isDateInYesterday(visit.date) ? "Yesterday"
                : visit.date.formatted(.dateTime.weekday(.wide).month(.wide).day())
            guard seen.insert(title + visit.url).inserted else { continue }
            if out.last?.title == title { out[out.count - 1].visits.append(visit) } else { out.append((title, [visit])) }
        }
        return out
    }

    /// The links kept loose, then each folder's, by its path.
    static func shelves(_ bookmarks: [Bookmark], path: String = "") -> [(title: String, links: [Bookmark])] {
        let loose = bookmarks.filter { $0.url != nil }
        var out = loose.isEmpty ? [] : [(path.isEmpty ? "Bookmarks" : path, loose)]
        for folder in bookmarks where folder.url == nil {
            out += shelves(folder.children ?? [], path: path.isEmpty ? folder.title : "\(path) / \(folder.title)")
        }
        return out
    }

    nonisolated static func host(_ address: String) -> String {
        guard let url = URL(string: address) else { return address }
        if url.isFileURL { return url.lastPathComponent }
        guard let host = url.host() else { return address }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

private struct LibraryRow: View {
    let title: String
    let detail: String
    let url: String
    let trailing: String
    let starred: Bool
    let star: () -> Void
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Favicon(url: URL(string: url), title: title)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1)
                        Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(trailing).font(Look.label.monospacedDigit()).foregroundStyle(.look(Look.muted))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(url)
            LookIcon(starred ? "star.fill" : "star", starred ? "Remove bookmark" : "Bookmark", size: 13, tint: starred ? Look.done : nil, action: star)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(height: 46)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hovering ? 1 : 0))
        .onHover { hovering = $0 }
    }
}

// MARK: - Keeping pages

struct Bookmark: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var url: String?
    /// Set for folders.
    var children: [Bookmark]?

    init(title: String, url: String? = nil, children: [Bookmark]? = nil) {
        self.title = title
        self.url = url
        self.children = children
    }

    /// Every bookmark (not folder) in this tree.
    var links: [Bookmark] { url != nil ? [self] : (children ?? []).flatMap(\.links) }

    /// The tree without the links `drop` picks; folders stay, even empty.
    static func removing(_ drop: (Bookmark) -> Bool, from list: [Bookmark]) -> [Bookmark] {
        list.compactMap { item in
            if item.url != nil { return drop(item) ? nil : item }
            var folder = item
            folder.children = removing(drop, from: item.children ?? [])
            return folder
        }
    }
}

extension Bookmark {
    /// `new` (a browser brought over again) with the ones kept here: those stay, where they are. A page kept
    /// anywhere isn't added twice, and the rest goes into the folder of the same name.
    static func merging(_ new: [Bookmark], into saved: [Bookmark]) -> [Bookmark] {
        guard !saved.isEmpty else { return new }
        let kept = Set(saved.flatMap(\.links).compactMap(\.url))
        return adding(removing({ $0.url.map(kept.contains) == true }, from: new), to: saved)
    }

    private static func adding(_ new: [Bookmark], to saved: [Bookmark]) -> [Bookmark] {
        new.reduce(into: saved) { all, item in
            guard !item.links.isEmpty else { return }
            if item.url == nil, let same = all.firstIndex(where: { $0.url == nil && $0.title == item.title }) {
                all[same].children = adding(item.children ?? [], to: all[same].children ?? [])
            } else { all.append(item) }
        }
    }
}

extension Profile {
    func hasBookmark(_ address: String) -> Bool { bookmarks.contains { $0.links.contains { $0.url == address } } }

    /// The star: keeps a page (last, outside any folder), or lets it go, from every folder it's in.
    func toggleBookmark(_ address: String, title: String) {
        if hasBookmark(address) { bookmarks = Bookmark.removing({ $0.url == address }, from: bookmarks) }
        else { bookmarks.append(Bookmark(title: title, url: address)) }
        saveBookmarks()
    }

    func removeBookmark(_ id: UUID) {
        bookmarks = Bookmark.removing({ $0.id == id }, from: bookmarks)
        saveBookmarks()
    }
}

extension Browser {
    /// Opens an address you picked somewhere: in your tab if it's empty, else in a new one.
    func open(_ url: URL) {
        if focusedClaudeTab == nil, canvas == nil, let tab = currentProfile.selectedTab, tab.address == nil, !tab.isLoading {
            tab.webView.load(URLRequest(url: url))
            onShowPage?()
        } else {
            newTab(url: url)
        }
    }
}
