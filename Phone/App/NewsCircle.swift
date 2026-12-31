import SwiftUI

/// A browser profile, as on the Mac: its picture, or its letter on its color.
struct ProfilePicture: View {
    let link: MacLink, profile: String, size: CGFloat

    var body: some View {
        let its = link.list?.profiles.first { $0.id == profile }
        Group {
            if let key = its?.picture, let image = link.pictures.picture(key) { Image(uiImage: image).resizable().scaledToFill() } else {
                Text(String(its?.name.first ?? "?").uppercased()).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: size, height: size).background(its?.color.map { Ink.pair($0, $0) } ?? Ink.pair(0x6B4E9B, 0x6B4E9B))
            }
        }
        .frame(width: size, height: size).clipShape(.circle)
        .onAppear { if let key = its?.picture, link.pictures.want(key) { link.sayHereSoon() } }
        .onDisappear { if let key = its?.picture { link.pictures.leave(key) } }
        .accessibilityHidden(true)
    }
}

/// A profile's picture in the color of what its chats do.
struct RingPicture: View {
    let link: MacLink, profile: String, color: Color
    var size: CGFloat = 26

    var body: some View {
        ProfilePicture(link: link, profile: profile, size: size - max(6, size * 0.24)).frame(width: size, height: size)
            .overlay(Circle().strokeBorder(color, lineWidth: max(1.8, size * 0.075)))
    }
}

/// The circle at the top, wherever you are: what a chat asks for a few seconds, then that something waits, or how many
/// chats work. Nothing to say, nothing there.
struct NewsCircle: View {
    let link: MacLink, news: NewsWatch
    /// In a chat only the circle, without a word beside it.
    var isSmall = false

    static func isShown(_ face: BarNews.Face) -> Bool { face.ring != .quiet }

    var body: some View {
        let face = news.face
        Button { news.open() } label: {
            HStack(spacing: 8) {
                if face.profiles.isEmpty { VoiceRing(mode: face.ring.mode).frame(width: 16, height: 16) } else {
                    HStack(spacing: -7) {
                        ForEach(face.profiles, id: \.self) { RingPicture(link: link, profile: $0, color: face.ring == .needsYou ? Ink.needsYou : Ink.done).background(Circle().fill(isSmall ? .clear : Ink.raised)) }
                    }
                }
                if !isSmall {
                    if face.telling != nil, let words = news.words { Text(words).font(.subheadline.weight(.medium)).lineLimit(1) }
                    else if let count = face.count { Text("\(count)").font(.subheadline.weight(.semibold)).monospacedDigit() }
                }
            }
            .padding(.leading, face.profiles.isEmpty ? 11 : 5).padding(.trailing, face.profiles.isEmpty || face.telling != nil || face.count != nil ? 12 : 5)
            .frame(height: 36)
            .background { if !isSmall { Capsule().fill(Ink.raised) } }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel(label).accessibilityHint("Shows the chats")
    }

    private var label: String {
        let asking = news.chats.count { $0.state == .asking }, working = news.chats.count { $0.state == .working }
        if let words = news.words { return words }
        return asking > 0 ? NewsPanel.title(asking) : working == 1 ? "1 chat works" : "\(working) chats work"
    }
}

/// Under the circle: the one chat that asks, answered right there, or all that ask, work and are done. You stay where you are.
struct NewsPanel: View {
    let link: MacLink, news: NewsWatch
    let page: NewsWatch.Page
    /// How tall it can be.
    let room: CGFloat
    @State private var height: CGFloat = 0

    static func title(_ asking: Int) -> String { asking == 0 ? "Nothing needs you" : asking == 1 ? "1 needs you" : "\(asking) need you" }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        ScrollView {
            Group {
                switch page {
                case .chat(let id): OneChat(link: link, news: news, id: id).id(id)
                case .all: AllNews(link: link, news: news)
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, room))
        .background(shape.fill(Ink.card)).clipShape(shape).overlay(shape.strokeBorder(Ink.edge))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { news.page = nil }
    }
}

private struct Line: View { var body: some View { Rectangle().fill(Ink.line).frame(height: 1) } }

private struct OneChat: View {
    let link: MacLink, news: NewsWatch, id: UUID
    @Environment(Way.self) private var way
    /// Answered here: it says so, until you close it.
    @State private var isSent = false

    var body: some View {
        if let list = link.list, let chat = list.chats.first(where: { $0.id == id }) {
            let elsewhere = list.profiles.count > 1 && chat.profile != news.home, profile = list.profiles.first { $0.id == chat.profile }?.name
            let state = link.state(of: chat), sent = isSent && state != .done
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        if elsewhere { RingPicture(link: link, profile: chat.profile, color: sent || state == .working ? Ink.work : state == .done ? Ink.done : Ink.needsYou, size: 34) }
                        else { VoiceRing(sent ? .working : state).frame(width: 18, height: 18) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(chat.title).fontWeight(.semibold).lineLimit(2)
                            let place = News(false, chat, in: list).place
                            if !place.isEmpty { Text(place).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(1) }
                        }
                    }
                    if sent { Text(elsewhere ? "Sent. \(AIName.of(chat.ai)) goes on in \(profile ?? "its profile"). You stay here." : "Sent. \(AIName.of(chat.ai)) goes on.").foregroundStyle(Ink.muted) }
                    else if state == .needsYou { AskParts(link: link, chat: chat, isWide: true, done: { isSent = true }, open: { open(chat) }) }
                    else { Text(chat.said ?? (state == .done ? "It’s done." : chat.doing ?? "It works on it.")).lineLimit(8) }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                Line()
                ViewThatFits(in: .horizontal) {
                    HStack { opener(chat, profile: elsewhere ? profile ?? "its profile" : nil).fixedSize(); Spacer(minLength: 12); others }
                    VStack(alignment: .leading, spacing: 0) { opener(chat, profile: elsewhere ? profile ?? "its profile" : nil); others }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted).buttonStyle(.plain).padding(.horizontal, 18)
            }
        } else { Text("This chat isn’t on your Mac any more.").foregroundStyle(Ink.muted).padding(18).frame(maxWidth: .infinity, alignment: .leading) }
    }

    private func opener(_ chat: ChatList.Chat, profile: String?) -> some View {
        Button { open(chat) } label: { HStack(spacing: 6) { Text(profile.map { "Open this chat in \($0)" } ?? "Open this chat"); Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }.frame(minHeight: 48).contentShape(.rect) }
    }
    @ViewBuilder private var others: some View {
        if news.chats.contains(where: { $0.id != id }) { Button { news.page = .all } label: { Text("Other chats").frame(minHeight: 48).contentShape(.rect) }.fixedSize() }
    }

    private func open(_ chat: ChatList.Chat) { news.page = nil; way.go(to: chat.id) }
}

/// The question, what it means, and the ways to answer it.
struct AskParts: View {
    let link: MacLink, chat: ChatList.Chat
    /// Alone under the circle: everything it says, and a field for your own words.
    var isWide = false
    var done: () -> Void = {}
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let question = link.question(of: chat) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(question.title).font(isWide ? .title3.weight(.semibold) : .body.weight(.semibold))
                    if let more = question.more { Text(more).font(.subheadline).foregroundStyle(Ink.muted) }
                }
                .fixedSize(horizontal: false, vertical: true)
                if let code = question.code { CodeText(code, wraps: true, on: Ink.page) }
                AnswerPills(link: link, chat: chat.id, question: question, showsDetails: isWide, done: done)
                if question.takesWords {
                    if isWide || question.options.isEmpty { QuickField(prompt: question.options.isEmpty ? "Your answer" : "Something else") { words, _ in link.give(.answer(chat: chat.id, question: question.id, words)); done() } }
                }
            } else {
                Text(chat.asks ?? "It needs you").font(isWide ? .title3.weight(.semibold) : .body.weight(.semibold)).lineLimit(isWide ? 8 : 3)
                Button("Answer in the Chat", action: open).buttonStyle(Pill(isMain: true))
            }
        }
    }
}

/// The answers side by side, on as many rows as they need.
struct AnswerPills: View {
    let link: MacLink, chat: UUID, question: Talk.Question
    var showsDetails = false
    var done: () -> Void = {}

    var body: some View {
        if showsDetails, question.options.contains(where: { $0.detail != nil && $0.detail != $0.label }) {
            VStack(spacing: 8) {
                ForEach(question.options) { option in
                    Button { pick(option) } label: {
                        VStack(spacing: 2) { Text(option.short); if let detail = option.detail, detail != option.label { Text(detail).font(.footnote).fontWeight(.regular).opacity(0.75) } }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Pill(isMain: option.isMain))
                }
            }
        } else {
            Wrap(spacing: 8) { ForEach(question.options) { option in Button(option.short) { pick(option) }.buttonStyle(Pill(isMain: option.isMain)) } }
        }
    }

    private func pick(_ option: Talk.Option) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        link.give(.pick(chat: chat, question: question.id, option: option.id, label: option.label))
        done()
    }
}

struct Pill: ButtonStyle {
    var isMain = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(isMain ? Ink.mainInk : Ink.text)
            .padding(.horizontal, 18).padding(.vertical, 10).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(isMain ? Ink.main : Ink.raised))
            .opacity(configuration.isPressed ? 0.7 : 1).contentShape(.rect)
    }
}

/// A line to write in, and its arrow.
struct QuickField: View {
    let prompt: String
    var isWriting: Binding<Bool>?
    /// An answer to a question is words only.
    var takesPhotos = false
    let send: (String, [Data]) -> Void
    @State private var photos = Photos()
    @State private var draft = ""
    @State private var turn = 0
    @State private var isIn = false

    private var words: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if takesPhotos { PhotoStrip(photos: photos) }
            HStack(alignment: .bottom, spacing: 4) {
                WordsField(text: $draft, turn: turn, name: prompt, isWriting: $isIn, photos: takesPhotos ? photos : nil)
                    .overlay(alignment: .topLeading) { if draft.isEmpty { Text(prompt).foregroundStyle(Ink.faint).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) } }
                    .padding(.vertical, 11).padding(.leading, 16)
                Button("Send", systemImage: "arrow.up") {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    send(words, takesPhotos ? photos.take() : [])
                    draft = ""
                    turn += 1
                }
                .labelStyle(.iconOnly).buttonStyle(RoundButton()).disabled(photos.isLoading || (words.isEmpty && (!takesPhotos || photos.chosen.isEmpty)))
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Ink.raised))
        .onChange(of: isIn) { isWriting?.wrappedValue = isIn }
        .onDisappear { isWriting?.wrappedValue = false }
    }
}

private struct AllNews: View {
    let link: MacLink, news: NewsWatch
    @AppStorage("profile") private var profile = ""
    @Environment(Way.self) private var way

    var body: some View {
        let groups = BarNews.grouped(news.chats), asking = news.chats.count { $0.state == .asking }
        let byProfile = groups.count > 1 || groups.first.map { $0.id != news.home } == true
        VStack(alignment: .leading, spacing: 0) {
            Text(NewsPanel.title(asking)).font(Ink.title(24)).accessibilityAddTraits(.isHeader).padding(.horizontal, 18).padding(.vertical, 13)
            if byProfile {
                ForEach(groups) { group in
                    Line()
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 13) {
                            RingPicture(link: link, profile: group.id, color: group.state.color, size: 30)
                            Text(link.list?.profiles.first { $0.id == group.id }?.name ?? "").fontWeight(.semibold).lineLimit(1).accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 8)
                            if group.id == news.home { Text("You’re here").font(.subheadline).foregroundStyle(Ink.muted) }
                            else { Button { profile = group.id; news.page = nil; way.home() } label: { Text("Open").font(.subheadline.weight(.medium)).foregroundStyle(Ink.muted).frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(.rect) }.buttonStyle(.plain) }
                        }
                        .frame(minHeight: 48)
                        rows(group.chats(.asking) + group.chats(.working) + group.chats(.done), ringsAsking: false)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 6)
                }
            } else if let group = groups.first {
                let asks = group.chats(.asking)
                if !asks.isEmpty { Line(); VStack(alignment: .leading, spacing: 0) { rows(asks, ringsAsking: true) }.padding(.horizontal, 18).padding(.vertical, 8) }
                ForEach([(BarNews.State.working, "Working now"), (.done, "Done")], id: \.1) { state, title in
                    let chats = group.chats(state)
                    if !chats.isEmpty {
                        Line()
                        VStack(alignment: .leading, spacing: 0) { Heading(title).padding(.top, 14).padding(.bottom, 2); rows(chats, ringsAsking: true) }.padding(.horizontal, 18).padding(.bottom, 8)
                    }
                }
            }
        }
    }

    private func rows(_ chats: [BarNews.Chat], ringsAsking: Bool) -> some View {
        ForEach(chats) { one in if let chat = link.list?.chats.first(where: { $0.id == one.id }) { NewsRow(link: link, news: news, chat: chat, state: one.state, isRinged: ringsAsking || one.state != .asking) } }
    }
}

/// A chat: what it asks, with its answers; or what it does now; or what it came back with.
private struct NewsRow: View {
    let link: MacLink, news: NewsWatch, chat: ChatList.Chat, state: BarNews.State, isRinged: Bool
    @Environment(Way.self) private var way
    @Environment(\.dynamicTypeSize) private var size

    private var isAnswered: Bool { chat.state == .needsYou && state == .working }
    private var beside: String {
        if isAnswered { return "Sent" }
        return state == .working ? chat.doing ?? "Working" : chat.said?.split(separator: "\n").first.map(String.init) ?? "Done"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Group { if isRinged { VoiceRing(mode: state.mode).frame(width: 14, height: 14) } else { Color.clear.frame(width: 14, height: 14) } }.frame(width: 30, height: 22)
            VStack(alignment: .leading, spacing: state == .asking ? 10 : 0) {
                Button(action: open) {
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        Text(chat.title).font(state == .asking ? .subheadline : .body.weight(.medium)).foregroundStyle(state == .asking ? Ink.muted : Ink.text).lineLimit(1)
                            .frame(maxWidth: state == .asking ? .infinity : nil, alignment: .leading).layoutPriority(1)
                        if state == .asking { if let at = chat.at { TimelineView(.everyMinute) { Text(at.short($0.date)) }.fixedSize() } }
                        else { Text(beside).lineLimit(1).frame(maxWidth: .infinity, alignment: size.isAccessibilitySize ? .leading : .trailing) }
                    }
                    .font(.subheadline).foregroundStyle(Ink.muted).frame(minHeight: state == .asking ? 22 : nil).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityHint("Opens the chat")
                if state == .asking { AskParts(link: link, chat: chat, open: open) }
            }
        }
        .padding(.vertical, state == .asking ? 8 : 11)
    }

    private func open() { news.page = nil; way.go(to: chat.id) }
}
