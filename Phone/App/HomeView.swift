import SwiftUI

/// The app, once your Mac is connected: the chats and the places beside them, with their bar at the bottom.
struct HomeView: View {
    @Bindable var link: MacLink
    @State private var way = Way()
    /// Kept as you left them.
    @State private var been: Set<Place> = [.chats]
    @AppStorage("profile") private var profile = ""

    private var list: ChatList { link.list ?? ChatList() }

    var body: some View {
        NavigationStack(path: $way.path) {
            content
                .background(Ink.page.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: UUID.self) { ChatView(link: link, chat: $0).environment(way) }
        }
        .environment(way)
        .environment(\.openURL, OpenURLAction { way.open($0) })
        .sheet(item: $way.sheet) { sheet in
            Group {
                switch sheet {
                case .new(let project): NewChatView(link: link, project: project)
                case .account: AccountView(link: link)
                case .schedule(let id): ScheduleView(link: link, id: id)
                }
            }
            .environment(way).foregroundStyle(Ink.text).tint(Ink.text)
        }
        .fullScreenCover(item: $way.shown) { shown in
            Group {
                switch shown {
                case .page(let page): PageView(link: link, opened: page)
                case .video(let video): ViewerView(link: link, video: video)
                }
            }
            // The next one starts anew, also when it takes this one's place.
            .id(shown.id)
            .environment(way).foregroundStyle(Ink.text).tint(Ink.text)
        }
        .onChange(of: way.shown?.id) { leavePage() }
        .onChange(of: way.path) { _, path in link.chat = path.last }
        .onChange(of: way.looksAt) { _, place in link.place = place }
        .onChange(of: way.place) { _, place in been.insert(place) }
        .onChange(of: link.started) { _, chat in
            guard let chat else { return }
            way.go(to: chat)
            link.openedStarted()
        }
        .onChange(of: link.reach) { openWhatYouCameFor() }
        .onChange(of: link.list) { openWhatYouCameFor() }
        .onChange(of: link.cameFor, initial: true) { openWhatYouCameFor() }
        #if DEBUG
        .task { Demo.go(way, link) }
        .task { await Tried.follow(way, link) }
        #endif
    }

    /// Not by the page itself as it goes: the next one is there before it's gone, and lost its own.
    private func leavePage() {
        if case .page = way.shown { return }
        link.sight.close()
        link.sayHereSoon()
    }

    /// The notification can't say which chat: when there's only one it can be, that one opens.
    private func openWhatYouCameFor() {
        guard let state = link.cameFor, link.reach == .near || link.reach == .far else { return }
        link.cameFor = nil
        let those = list.chats.filter { $0.state == state && $0.isUnlisted != true }
        if those.count == 1 { way.go(to: those[0].id) } else if !those.isEmpty { (way.path, way.sheet, way.shown, way.searches, way.place) = ([], nil, nil, false, .chats); profile = "" }
    }

    @ViewBuilder private var content: some View {
        if link.isGone {
            Says("This iPhone was disconnected", "Someone disconnected it in Shannon’s Settings on your Mac. Scan a new code to connect it again.") {
                Button("Connect Again") { link.disconnect() }.buttonStyle(WideButton(isMain: true))
            }
        } else if link.list == nil {
            VStack(spacing: 18) {
                VoiceRing(mode: .working).frame(width: 56, height: 56)
                Text(link.reach == .silent ? "Your Mac isn’t answering" : "Looking for your Mac").font(Ink.title(24))
                if link.reach == .silent {
                    Text(link.trouble ?? "It may be asleep, or Shannon isn’t open on it.").foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                    Button("Try Again") { link.tryAgain() }.buttonStyle(WideButton(isMain: true)).padding(.top, 8)
                    Button("Connect Another Way") { link.disconnect() }.buttonStyle(WideButton())
                }
            }
            .padding(32).frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if way.searches {
            SearchView(link: link).transition(.opacity)
        } else {
            ZStack {
                ForEach(Place.bar.filter { been.contains($0) || $0 == way.place }, id: \.self) { place in
                    view(of: place).opacity(place == way.place ? 1 : 0).allowsHitTesting(place == way.place).accessibilityHidden(place != way.place)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { PlaceBar(link: link) }
            .ignoresSafeArea(.keyboard, edges: way.place == .design ? [] : .bottom)
        }
    }

    @ViewBuilder private func view(of place: Place) -> some View {
        switch place {
        case .library: LibraryPlace(link: link)
        case .videos: VideosPlace(link: link)
        case .design: DesignPlace(link: link)
        case .scheduled: ScheduledPlace(link: link)
        default: ChatsPlace(link: link)
        }
    }
}

/// The same places as in the Mac's sidebar, and New Chat beside them.
private struct PlaceBar: View {
    let link: MacLink
    @Environment(Way.self) private var way
    @Namespace private var space

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Place.bar, id: \.self) { place in
                    let isHere = way.place == place
                    Button { withAnimation(.snappy(duration: 0.2)) { way.place = place } } label: {
                        VStack(spacing: 3) {
                            Image(systemName: place.symbol).font(.system(size: 20, weight: .medium)).frame(height: 24)
                                .overlay(alignment: .topTrailing) {
                                    if place == .chats, !isHere, needsYou { VoiceRing(.needsYou).frame(width: 13, height: 13).offset(x: 7, y: -3) }
                                }
                            Text(place.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .foregroundStyle(isHere ? Ink.text : Ink.muted)
                        .background { if isHere { Capsule().fill(Ink.chosen).matchedGeometryEffect(id: "here", in: space) } }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(place == .chats && needsYou ? "Chats, one needs you" : place.name)
                    .accessibilityAddTraits(isHere ? .isSelected : [])
                    .accessibilityShowsLargeContentViewer { Label(place.name, systemImage: place.symbol) }
                }
            }
            .padding(4)
            .background(Capsule().fill(Ink.bar).shadow(color: .black.opacity(0.22), radius: 14, y: 8))
            .overlay(Capsule().strokeBorder(Ink.line))
            Button { way.sheet = .new(project: nil) } label: {
                Image(systemName: "plus").font(.system(size: 22, weight: .semibold)).foregroundStyle(Ink.mainInk).frame(width: 62, height: 62)
                    .background(Circle().fill(Ink.main).shadow(color: .black.opacity(0.22), radius: 14, y: 8)).contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New Chat")
            .accessibilityShowsLargeContentViewer { Label("New Chat", systemImage: "plus") }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2)
        .frame(maxWidth: .infinity)
        // What scrolls behind fades out, so no word is ever read through the bar.
        .background(LinearGradient(stops: [.init(color: Ink.page.opacity(0), location: 0), .init(color: Ink.page, location: 0.5)], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false))
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private var needsYou: Bool { link.list?.chats.contains { $0.state == .needsYou } == true }
}

/// A place's page: its name in the brand's letters, and what's in it.
struct PlacePage<Beside: View, Content: View>: View {
    let title: String
    var about: String?
    @ViewBuilder var beside: Beside
    @ViewBuilder let content: Content

    init(_ title: String, about: String? = nil, @ViewBuilder beside: () -> Beside = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title; self.about = about; self.beside = beside(); self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack { Text(title).font(Ink.title(34, .largeTitle)).tracking(-0.3).accessibilityAddTraits(.isHeader); Spacer(minLength: 8); beside }.frame(minHeight: 44)
                if let about { Text(about).font(.subheadline).foregroundStyle(Ink.muted).padding(.top, 2) }
                content
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        // Nothing is read behind the clock.
        .overlay(alignment: .top) { Ink.page.frame(height: 0).background(Ink.page.ignoresSafeArea(edges: .top)) }
    }
}

/// A place with nothing in it, or something to know first.
struct Says<Actions: View>: View {
    let title: String, words: String
    @ViewBuilder let actions: Actions
    init(_ title: String, _ words: String, @ViewBuilder actions: () -> Actions = { EmptyView() }) { self.title = title; self.words = words; self.actions = actions() }

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(Ink.title(24)).multilineTextAlignment(.center)
            Text(words).foregroundStyle(Ink.muted).multilineTextAlignment(.center).padding(.bottom, 10)
            actions
        }
        .padding(32).frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// "Project", over what it names.
struct Heading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted).accessibilityAddTraits(.isHeader) }
}

/// Rows that go together.
struct Box<Content: View>: View {
    @ViewBuilder let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 16) }
                    row
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.card))
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
    }
}

extension View {
    /// A row in a `Box`.
    func boxRow(_ height: CGFloat = 52) -> some View {
        padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: height, alignment: .leading).contentShape(.rect)
    }
}

/// One of a few, side by side.
struct Segments<Value: Hashable>: View {
    let name: String, all: [(value: Value, title: String)]
    @Binding var chosen: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(all, id: \.value) { one in
                let isIt = one.value == chosen
                Button { chosen = one.value } label: {
                    Text(one.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(isIt ? Ink.text : Ink.muted)
                        .frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isIt ? Ink.card : .clear)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(isIt ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.raised))
        .accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}

struct CircleButton: View {
    let name: String, symbol: String, action: () -> Void
    init(_ name: String, _ symbol: String, action: @escaping () -> Void) { self.name = name; self.symbol = symbol; self.action = action }
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).background(Circle().fill(Ink.raised)).contentShape(.circle) }
            .buttonStyle(.plain).accessibilityLabel(name)
    }
}
