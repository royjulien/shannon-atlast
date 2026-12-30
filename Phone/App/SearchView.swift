import SwiftUI

/// Finds a chat, a page, a video or a schedule by its name.
struct SearchView: View {
    let link: MacLink
    @Environment(Way.self) private var way
    @State private var query = ""
    @FocusState private var isWriting: Bool

    private var words: [String] { query.split(whereSeparator: \.isWhitespace).map(String.init) }
    private func has(_ texts: String?...) -> Bool {
        let all = texts.compactMap { $0 }.joined(separator: " ")
        return words.allSatisfy { all.localizedStandardContains($0) }
    }

    var body: some View {
        let chats = words.isEmpty ? [] : (link.list?.chats ?? []).filter { $0.isUnlisted != true && has($0.title, project($0.project)) }
        let things = words.isEmpty ? [] : (link.places?.things ?? []).filter { has($0.title, $0.chat) }
        let videos = words.isEmpty ? [] : (link.places?.videos ?? []).filter { has($0.name, $0.chat) }
        let schedules = words.isEmpty ? [] : (link.places?.schedules ?? []).filter { has($0.name, project($0.project)) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if !chats.isEmpty { group("Chats") { ForEach(chats) { chat in row(chat.title, project(chat.project)) { VoiceRing(chat.state).frame(width: 16, height: 16) } action: { way.go(to: chat.id) } } } }
                if !things.isEmpty { group("Library") { ForEach(things.prefix(30)) { thing in row(thing.title, thing.chat.map { "From " + $0 } ?? thing.from) { icon(.library) } action: { way.shown = .thing(thing) } } } }
                if !videos.isEmpty { group("Videos") { ForEach(videos.prefix(30)) { video in row(video.name, video.chat.map { "From " + $0 } ?? video.from) { icon(.videos) } action: { way.shown = .video(video) } } } }
                if !schedules.isEmpty { group("Scheduled") { ForEach(schedules) { one in row(one.name, one.words) { icon(.scheduled) } action: { way.sheet = .schedule(one.id) } } } }
                if !words.isEmpty, chats.isEmpty, things.isEmpty, videos.isEmpty, schedules.isEmpty {
                    VStack(spacing: 4) { Text("Nothing found").fontWeight(.semibold); Text("Try a word from the chat’s name.").font(.subheadline).foregroundStyle(Ink.muted) }
                        .frame(maxWidth: .infinity).padding(.top, 120)
                }
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 24)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 4) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted).accessibilityHidden(true)
                    TextField("Search", text: $query, prompt: Text("Search").foregroundStyle(Ink.faint)).focused($isWriting).submitLabel(.search).autocorrectionDisabled().accessibilityLabel("Search chats, pages, videos and schedules")
                    if !query.isEmpty { Button("Clear", systemImage: "xmark.circle.fill") { query = ""; isWriting = true }.labelStyle(.iconOnly).foregroundStyle(Ink.faint).frame(width: 32, height: 44).buttonStyle(.plain) }
                }
                .padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.raised))
                Button("Cancel") { withAnimation(.snappy(duration: 0.2)) { way.searches = false } }.fontWeight(.semibold).buttonStyle(.plain).padding(.leading, 12).frame(minHeight: 44)
            }
            .padding(.horizontal, 20).padding(.vertical, 8).background(Ink.page.ignoresSafeArea())
        }
        .onAppear { if way.path.isEmpty { isWriting = true } }
    }

    private func project(_ id: UUID?) -> String? { link.list?.projects.first { $0.id == id }?.name }
    private func icon(_ place: Place) -> some View { Image(systemName: place.symbol).font(.system(size: 18)).foregroundStyle(Ink.text) }

    private func group(_ title: String, @ViewBuilder rows: () -> some View) -> some View { VStack(alignment: .leading, spacing: 4) { Heading(title); rows() } }

    private func row(_ title: String, _ more: String?, @ViewBuilder icon: () -> some View, action: @escaping () -> Void) -> some View {
        Button { isWriting = false; action() } label: {
            HStack(spacing: 14) {
                icon().frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).lineLimit(1)
                    if let more { Text(more).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 56).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}
