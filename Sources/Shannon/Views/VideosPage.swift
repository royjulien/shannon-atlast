import AppKit
import AVKit
import SwiftUI
import WebKit
import AtlastKit
import ShannonCore

// MARK: - Videos

/// Every video your chats made, whichever AI, by project. A click plays one right here; "Open chat" goes back to the
/// chat that made it.
struct VideosPage: View {
    let windowID: UUID
    let model: AppModel
    @State private var query = ""
    @State private var everything = false
    @State private var opened: Set<String> = []
    @AppStorage("videosBy") private var by = VideoGroup.By.project
    private var shelf: VideoShelf { .shared }

    /// Of a longer group, this many show until you ask for the rest.
    private static let few = 8

    var body: some View {
        let all = shelf.videos, words = query.trimmingCharacters(in: .whitespaces)
        // Looking for one by name looks everywhere.
        let extra = all.lazy.filter { !$0.finished }.count, showsAll = everything || !words.isEmpty || extra == all.count
        Group {
            if all.isEmpty {
                VStack(spacing: 0) {
                    PlaceBar(title: "Videos") { EmptyView() }
                    if shelf.firstLook { PlaceLooking(words: "Looking through your chats…") }
                    else { LookEmpty("No videos yet", "Ask any of your AIs for one. What your chats make shows up here.", symbol: "film") }
                }
            } else {
                let groups = VideoGroup.make(showsAll ? all : all.filter(\.finished), by: by, query: words, model: model)
                PlacePage(title: "Videos") {
                    PlaceSearch(prompt: "Search", text: $query)
                } content: {
                    let intro = Text("Videos your chats made, still on this Mac.").font(Look.body).foregroundStyle(.look(Look.muted))
                    let bySwitch = LookSwitch(VideoGroup.By.allCases.map { .init($0, $0.title, help: $0.help) }, on: by) { by = $0 }.fixedSize()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { intro.fixedSize(); Spacer(minLength: 12); bySwitch }
                        VStack(alignment: .leading, spacing: 12) { intro; bySwitch }
                    }
                    if groups.isEmpty {
                        Text("Nothing matches “\(words)”.").font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 24).frame(maxWidth: .infinity)
                    }
                    ForEach(groups) { group in
                        let whole = opened.contains(group.id) || !words.isEmpty || group.cards.count <= Self.few + 1
                        VStack(alignment: .leading, spacing: 20) {
                            PlaceHeading(title: group.title, detail: group.cards.count == 1 ? "1 video" : "\(group.cards.count) videos")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 420), spacing: 20, alignment: .top)], alignment: .leading, spacing: 24) {
                                ForEach(whole ? group.cards[...] : group.cards.prefix(Self.few)) { VideoCard(card: $0, windowID: windowID, model: model) }
                            }
                            if !whole {
                                Button("Show all \(group.cards.count)") { withAnimation(.snappy(duration: 0.18)) { _ = opened.insert(group.id) } }
                                    .buttonStyle(.look(.quiet, height: 28)).accessibilityLabel("Show all \(group.cards.count) videos of \(group.title)")
                            }
                        }
                        .padding(.top, 8)
                    }
                    if extra > 0, extra < all.count, words.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Rectangle().fill(.look(Look.hairline)).frame(height: 1).padding(.bottom, 8)
                            Text(everything ? "Clips, older versions and downloads your chats worked with are shown too." : extra == 1 ? "One more is a clip, an older version or a download a chat worked with." : "\(extra) more are clips, older versions and downloads your chats worked with.")
                                .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                            Button(everything ? "Hide them" : "Show them too") { withAnimation(.snappy(duration: 0.18)) { everything.toggle() } }.buttonStyle(.look(.quiet, height: 28))
                        }
                        .padding(.top, 8)
                    }
                }
            }
        }
        // A video that a chat finishes while you're here comes up by itself.
        .task {
            model.lookForPastChats()
            while !Task.isCancelled {
                await shelf.refresh(folders: model.foldersInUse)
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

/// Videos under one heading.
struct VideoGroup: Identifiable {
    enum By: String, CaseIterable {
        case project, chat
        var title: String { self == .project ? "By project" : "By chat" }
        var help: String { self == .project ? "Under the project each was made in" : "Under the chat that made each" }
    }

    /// A video with what's said about it.
    struct Card: Identifiable {
        let video: MadeVideo, title: String, chat: String?, project: String?
        var id: String { video.path }
    }

    let id: String, title: String
    var cards: [Card] = []

    /// The group with the newest video first, and in each the newest first (as `videos` come).
    @MainActor static func make(_ videos: [MadeVideo], by: By, query: String, model: AppModel) -> [VideoGroup] {
        var chats: [String: String?] = [:], order: [String] = [], groups: [String: VideoGroup] = [:]
        let twice = Dictionary(grouping: videos, by: \.name).filter { $1.count > 1 }
        for video in videos {
            if chats[video.session] == nil { chats[video.session] = .some(model.chatTitle(of: video)) }
            let chat = chats[video.session] ?? nil
            // Where the file is, else where its chat works.
            let folder = video.url.deletingLastPathComponent().path
            let project = Project.holding(folder: folder, in: model.projects) ?? video.folder.flatMap { Project.holding(folder: $0, in: model.projects) }
            let own = video.folder.flatMap { $0 == NSHomeDirectory() ? nil : URL(fileURLWithPath: $0).lastPathComponent }
            let place = project?.name ?? own
            // "Orbit" four times says nothing: "Studio/Orbit".
            let title = twice[video.name] == nil ? video.name : URL(fileURLWithPath: folder).lastPathComponent + "/" + video.name
            guard query.isEmpty || [title, chat ?? "", place ?? ""].contains(where: { $0.localizedCaseInsensitiveContains(query) }) else { continue }
            let id = by == .chat ? "c" + video.session : project.map { "p" + $0.id.uuidString } ?? "f" + (own == nil ? "" : video.folder ?? "")
            if groups[id] == nil {
                order.append(id)
                groups[id] = VideoGroup(id: id, title: by == .chat ? chat ?? "A chat with no name" : place ?? "No project")
            }
            groups[id]?.cards.append(Card(video: video, title: title, chat: chat, project: place))
        }
        return order.compactMap { groups[$0] }
    }
}

private struct VideoCard: View {
    let card: VideoGroup.Card
    let windowID: UUID
    let model: AppModel
    @AppStorage("videosBy") private var by = VideoGroup.By.project
    @State private var about: VideoPictures.About?
    @State private var hovering = false

    private var video: MadeVideo { card.video }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.medium, style: .continuous), day = Made.day(video.changed)
        let from = by == .project ? card.chat : card.project
        Button(action: play) {
            VStack(alignment: .leading, spacing: 10) {
                Color.look(Look.raised)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        if let picture = about?.picture {
                            // A tall one whole, between black sides, as it plays.
                            Color.black.overlay { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit) }
                        } else {
                            Image(systemName: "film").font(.system(size: 24)).foregroundStyle(.look(Look.faint))
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if let seconds = about?.seconds {
                            Text(VideoPictures.clock(seconds)).font(Look.label.monospacedDigit()).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.black.opacity(0.7), in: .rect(cornerRadius: 5))
                                .padding(8)
                        }
                    }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(.look(hovering ? Look.fieldEdge : Look.hairline)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(card.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 6) {
                        if AIAccounts.shared.added.count > 1 { AIBadge(ai: video.ai, size: 14) }
                        Text(from ?? day.prefix(1).uppercased() + day.dropFirst()).lineLimit(1)
                        if from != nil { Text(day).foregroundStyle(.look(Look.faint)).lineLimit(1).fixedSize() }
                    }
                    .font(Look.body).foregroundStyle(.look(Look.muted))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .help(Folder.short(video.path))
        .accessibilityLabel([card.title, about?.seconds.map(VideoPictures.clock), from, day].compactMap { $0 }.joined(separator: ". "))
        // Over the picture, a button of its own: back to the chat.
        .overlay(alignment: .top) {
            Color.clear.aspectRatio(16 / 9, contentMode: .fit).allowsHitTesting(false).overlay(alignment: .bottomTrailing) {
                Button("Open chat", action: openChat).buttonStyle(.look(.plain, height: 28)).padding(8)
                    .opacity(hovering ? 1 : 0).allowsHitTesting(hovering)
                    .help(card.chat.map { "Back to “\($0)”, which made it" } ?? "Back to the chat that made it")
                    .accessibilityLabel("Open the chat that made \(card.title)")
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        // Into a page's upload box, a message, the Finder.
        .onDrag { NSItemProvider(contentsOf: video.url) ?? NSItemProvider() }
        .contextMenu {
            Button("Play", action: play)
            Button("Open Its Chat", action: openChat)
            Divider()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([video.url]) }
            Button("Copy Video") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([video.url as NSURL]) }
            Divider()
            Button("Remove from Videos") { withAnimation(.snappy(duration: 0.15)) { VideoShelf.shared.remove(video) } }
        }
        .task(id: video) {
            about = VideoPictures.shared.known(video)
            if about == nil { about = await VideoPictures.shared.about(video) }
        }
    }

    private func play() { withAnimation(.snappy(duration: 0.18)) { model.watch(video, in: windowID) } }
    private func openChat() { model.openChat(of: video, in: windowID) }
}

/// A video playing inside Videos: its name and its chat above it, and a way back to the list.
struct VideoViewer: View {
    let video: MadeVideo
    let windowID: UUID
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                LookIcon("chevron.left", "Back to Videos", keys: "⌘W") { withAnimation(.snappy(duration: 0.18)) { model.stopWatching(in: windowID) } }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(video.name).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle)
                    Text([model.chatTitle(of: video), Made.day(video.changed)].compactMap { $0 }.joined(separator: ", "))
                        .font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1)
                }
                Spacer(minLength: 8)
                LookIcon("folder", "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([video.url]) }
                ShareLink(item: video.url) { LookIconLabel(symbol: "square.and.arrow.up", size: 13) }.buttonStyle(.pointer).help("Share").accessibilityLabel("Share")
                Button("Open chat") { model.openChat(of: video, in: windowID) }
                    .buttonStyle(.look(.main, height: 28))
                    .help("Back to the chat that made it")
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 8)
            .frame(height: 44)
            // Its empty part still moves the window, as a title bar does.
            .background(TitleBarArea())
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            if video.url.pathExtension.lowercased() == "webm" { WebVideo(url: video.url) } else { VideoPlayer(url: video.url) }
        }
        .id(video.path)
    }
}

/// macOS's own player: Space, the arrow keys, full screen, picture in picture.
private struct VideoPlayer: NSViewRepresentable {
    let url: URL

    /// Takes the keyboard once it's in the window: Space pauses right away.
    private final class Player: AVPlayerView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(self) }
        }
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = Player()
        // The keyboard may stay in it (AppModel.isInPlace).
        view.identifier = NSUserInterfaceItemIdentifier(PlaceKeys.identifier)
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = true
        let player = AVPlayer(url: url)
        #if DEBUG
        // A copy being tested makes no sound.
        if ProcessInfo.processInfo.environment["SHANNON_BACKGROUND"] != nil { player.isMuted = true }
        #endif
        view.player = player
        player.play()
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player?.pause(); view.player = nil }
}

/// A `.webm`, which macOS's player doesn't take: Safari's engine plays it.
private struct WebVideo: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.websiteDataStore = .nonPersistent()
        settings.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: settings)
        view.underPageBackgroundColor = .black
        view.loadFileURL(url, allowingReadAccessTo: url)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
    static func dismantleNSView(_ view: WKWebView, coordinator: ()) { view.loadHTMLString("", baseURL: nil) }
}
