import SwiftUI

/// The pages, designs and docs your chats made.
struct LibraryPlace: View {
    let link: MacLink
    @Environment(Way.self) private var way
    private var things: [Places.Thing] { link.places?.things ?? [] }

    var body: some View {
        PlacePage("Library") { SearchButton() } content: {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)], spacing: 22) {
                ForEach(things) { thing in
                    Button { way.shown = .thing(thing) } label: { ThingTile(link: link, thing: thing) }.buttonStyle(.plain)
                }
            }
            .padding(.top, 20)
            if things.isEmpty { Waiting(link: link, isReading: link.places?.isReadingThings != false, title: "Nothing here yet", words: "Ask a chat for a page, a design or a doc, and you’ll find it here.") }
        }
    }
}

struct ThingTile: View {
    let link: MacLink, thing: Places.Thing
    var isWide = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MadePicture(link: link, key: thing.picture, symbol: thing.kind.symbol).clipShape(.rect(cornerRadius: isWide ? 18 : 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: isWide ? 18 : 14, style: .continuous).strokeBorder(Ink.line))
            VStack(alignment: .leading, spacing: 1) {
                Text(thing.title).font(isWide ? .body.weight(.semibold) : .subheadline.weight(.semibold)).lineLimit(1)
                Text(thing.chat ?? thing.from).font(isWide ? .subheadline : .footnote).foregroundStyle(Ink.muted).lineLimit(1)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension Places.Thing.Kind {
    var symbol: String { switch self { case .design: "paintpalette"; case .page: "doc.richtext"; case .doc: "doc.text" } }
}

/// Nothing to show: still coming, or nothing there.
struct Waiting: View {
    let link: MacLink, isReading: Bool, title: String, words: String

    var body: some View {
        VStack(spacing: 8) {
            if isReading, link.reach != .silent {
                VoiceRing(mode: .working).frame(width: 40, height: 40).padding(.bottom, 8)
                Text("Asking your Mac").foregroundStyle(Ink.muted)
            } else {
                Text(isReading ? "Your Mac isn’t answering" : title).font(Ink.title(22))
                Text(isReading ? "This shows once it’s back." : words).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 320).frame(maxWidth: .infinity).padding(.top, 90)
    }
}

/// The videos your chats made.
struct VideosPlace: View {
    let link: MacLink
    @Environment(Way.self) private var way
    private var videos: [Places.Video] { link.places?.videos ?? [] }

    var body: some View {
        PlacePage("Videos") { SearchButton() } content: {
            LazyVStack(spacing: 24) {
                ForEach(videos) { video in
                    Button { way.shown = .video(video) } label: { VideoTile(link: link, video: video) }.buttonStyle(.plain)
                }
            }
            .padding(.top, 20)
            if videos.isEmpty { Waiting(link: link, isReading: link.places?.isReadingVideos != false, title: "No videos yet", words: "Ask a chat for one, and you can watch it here.") }
        }
    }
}

struct VideoTile: View {
    let link: MacLink, video: Places.Video

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MadePicture(link: link, key: video.picture, symbol: "film", shape: 16.0 / 9)
                .overlay(alignment: .bottomLeading) {
                    Image(systemName: "play.fill").font(.system(size: 16)).foregroundStyle(.white).frame(width: 40, height: 40).background(Circle().fill(.black.opacity(0.72))).padding(12)
                }
                .overlay(alignment: .bottomTrailing) {
                    if let seconds = video.seconds {
                        Text(seconds.clock).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.72))).padding(12)
                    }
                }
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(video.name).fontWeight(.semibold).lineLimit(1)
                Text(video.chat ?? video.from).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(1)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Play \(video.name)", video.seconds?.clock, video.chat].compactMap { $0 }.joined(separator: ", "))
    }
}

extension Double {
    /// "0:22", "12:05", "1:02:09".
    var clock: String {
        let all = isFinite ? max(0, Int(rounded())) : 0
        return all < 3600 ? "\(all / 60):" + String(format: "%02d", all % 60) : "\(all / 3600):" + String(format: "%02d:%02d", all / 60 % 60, all % 60)
    }
}

/// Something new for Claude to draw, and the designs there are.
struct DesignPlace: View {
    let link: MacLink
    @Environment(Way.self) private var way
    @AppStorage("newChatProject") private var project = ""
    @AppStorage("profile") private var profile = ""
    @State private var words = ""
    @State private var photos = Photos()
    @State private var isWriting = false

    private var designs: [Places.Thing] { (link.places?.things ?? []).filter { $0.kind == .design } }
    private var projects: [ChatList.Project] { link.list?.projects(in: profile) ?? [] }
    private var picked: ChatList.Project? { projects.picked(project) }
    private var idea: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Designs are Claude's.
    private var hasClaude: Bool { link.list?.ais.contains { $0.id == "claude" } != false }

    var body: some View {
        PlacePage("Design") { SearchButton() } content: {
            VStack(alignment: .leading, spacing: 6) {
                Text("What should Claude draw?").fontWeight(.semibold)
                WordsField(text: $words, turn: 0, name: "What should Claude draw?", isWriting: $isWriting, leads: true, lines: 3...8, photos: photos)
                    .overlay(alignment: .topLeading) { if words.isEmpty { Text("Say it in your own words. A page, a poster, a new screen for your app.").foregroundStyle(Ink.faint).allowsHitTesting(false).accessibilityHidden(true) } }
                PhotoStrip(photos: photos).padding(.horizontal, -8)
                HStack(spacing: 4) {
                    Menu {
                        Picker("Project", selection: Binding(get: { picked?.id.uuidString ?? "none" }, set: { project = $0 })) { ForEach(projects) { Text($0.name).tag($0.id.uuidString) }; Text("No project").tag("none") }
                    } label: {
                        HStack(spacing: 8) {
                            if let picked { RoundedRectangle(cornerRadius: 3).fill(Ink.pair(picked.dark, picked.light)).frame(width: 10, height: 10) }
                            Text(picked?.name ?? "No project").lineLimit(1)
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                        }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.text).padding(.horizontal, 14).frame(minHeight: 44).background(Capsule().fill(Ink.raised))
                    }
                    .accessibilityLabel("Project, \(picked?.name ?? "none")")
                    Spacer(minLength: 8)
                    PhotoButton(photos: photos)
                    Button("Start Designing", systemImage: "arrow.up", action: start).labelStyle(.iconOnly).buttonStyle(RoundButton()).disabled(idea.isEmpty || photos.isLoading || !hasClaude)
                }
                .padding(.top, 4)
                if !hasClaude { Text("Sign in to Claude on your Mac first.").font(.footnote).foregroundStyle(Ink.muted) }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.card))
            .padding(.top, 18)
            if let problem = link.problems[nil] { ProblemCard(text: problem) { link.dismissProblem(nil) }.padding(.top, 12) }
            if !designs.isEmpty {
                Heading("Your designs").padding(.top, 30).padding(.bottom, 12)
                LazyVStack(spacing: 22) {
                    ForEach(designs) { thing in
                        Button { way.shown = .thing(thing) } label: { ThingTile(link: link, thing: thing, isWide: true) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func start() {
        isWriting = false
        let home = picked.map { p in p.profiles.first { $0 == profile } ?? p.profiles.first ?? profile } ?? (profile.isEmpty ? nil : profile)
        link.give(.design(project: picked?.id, profile: home, idea, photos: photos.take()))
        words = ""
        // It opens as soon as the Mac has started it; until then it's at the top of the chats.
        way.place = .chats
    }
}

extension ChatList {
    /// Those of a browser profile, or all of them.
    func projects(in profile: String) -> [Project] { profiles.contains { $0.id == profile } && profiles.count > 1 ? projects.filter { $0.profiles.contains(profile) } : projects }
}

extension [ChatList.Project] {
    /// The one you chose last, or the first; nil when you chose none ("none").
    func picked(_ id: String) -> ChatList.Project? { first { $0.id.uuidString == id } ?? (id == "none" ? nil : first) }
}
