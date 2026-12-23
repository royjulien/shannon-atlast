import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

// MARK: - Library

/// Everything Claude made in your chats on this Mac: pages, designs, docs, as pictures. A click opens one right
/// here; "Open chat" goes back to the chat that made it.
struct LibraryPage: View {
    let windowID: UUID
    let model: AppModel
    @State private var query = ""
    @State private var kind: MadeThing.Kind?
    private var library: ClaudeLibrary { .shared }

    var body: some View {
        let all = library.things
        if all.isEmpty {
            VStack(spacing: 0) {
                PlaceBar(title: "Library", ai: .claude) { EmptyView() }
                if library.firstLook { PlaceLooking(words: "Looking through your chats…") }
                else { LookEmpty("Nothing here yet", "Pages, designs and docs Claude makes in your chats show up here.", symbol: "books.vertical") }
            }
        } else {
            let kinds = MadeThing.Kind.allCases.filter { k in all.contains { $0.kind == k } }
            let shown = Made.filter(all, kind: kind, query: query, model: model)
            PlacePage(title: "Library", ai: .claude) {
                PlaceSearch(prompt: "Search", text: $query)
            } content: {
                let intro = Text("Pages, designs and docs Claude made in your chats.").font(Look.body).foregroundStyle(.look(Look.muted))
                if kinds.count > 1 {
                    let kindSwitch = LookSwitch([.init(Optional<MadeThing.Kind>.none, "All")] + kinds.map { .init(Optional($0), Made.plural($0)) }, on: kind) { kind = $0 }.fixedSize()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { intro.fixedSize(); Spacer(minLength: 12); kindSwitch }
                        VStack(alignment: .leading, spacing: 12) { intro; kindSwitch }
                    }
                } else { intro }
                MadeGrid(things: shown, windowID: windowID, model: model, emptyText: query.isEmpty ? "Nothing of this kind yet." : "Nothing matches “\(query)”.")
            }
        }
    }
}

/// What the Library says about the things in it.
@MainActor
enum Made {
    static func symbol(_ kind: MadeThing.Kind) -> String {
        switch kind {
        case .design: "paintpalette"
        case .page: "doc.richtext"
        case .doc: "doc.text"
        }
    }

    static func plural(_ kind: MadeThing.Kind) -> String {
        switch kind {
        case .design: "Designs"
        case .page: "Pages"
        case .doc: "Docs"
        }
    }

    /// "Shop, today": its project, and when it last changed.
    static func from(_ thing: MadeThing, model: AppModel) -> String {
        let project = thing.folder.map { Project.holding(folder: $0, in: model.projects)?.name ?? URL(fileURLWithPath: $0).lastPathComponent }
        let day = day(thing.changed)
        return project.map { "\($0), \(day)" } ?? day.prefix(1).uppercased() + day.dropFirst()
    }

    /// "today", "yesterday", "December 18", "December 18, 2025".
    nonisolated static func day(_ date: Date, calendar: Calendar = .current, now: Date = .now) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: before) { return "yesterday" }
        let style = Date.FormatStyle.dateTime.month(.wide).day()
        return date.formatted(calendar.component(.year, from: date) == calendar.component(.year, from: now) ? style : style.year())
    }

    static func filter(_ things: [MadeThing], kind: MadeThing.Kind?, query: String, model: AppModel) -> [MadeThing] {
        let words = query.trimmingCharacters(in: .whitespaces)
        return things.filter { thing in
            (kind == nil || thing.kind == kind)
                && (words.isEmpty || thing.title.localizedCaseInsensitiveContains(words)
                    || (model.chatTitle(session: thing.session)?.localizedCaseInsensitiveContains(words) ?? false))
        }
    }
}

/// The things Claude made, each a picture with its name.
struct MadeGrid: View {
    let things: [MadeThing]
    let windowID: UUID
    let model: AppModel
    var emptyText = ""

    var body: some View {
        if things.isEmpty {
            Text(emptyText).font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 24).frame(maxWidth: .infinity)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 420), spacing: 20, alignment: .top)], alignment: .leading, spacing: 24) {
                ForEach(things) { MadeCard(thing: $0, windowID: windowID, model: model) }
            }
        }
    }
}

private struct MadeCard: View {
    let thing: MadeThing
    let windowID: UUID
    let model: AppModel
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.medium, style: .continuous)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                Color.look(Look.raised)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay {
                        if let picture = MadePictures.shared.picture(of: thing) {
                            Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            MadeDrawing(thing: thing)
                        }
                    }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(.look(hovering ? Look.fieldEdge : Look.hairline)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(thing.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Text(Made.from(thing, model: model)).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .accessibilityLabel("\(thing.title). \(Made.from(thing, model: model))")
        // Over the picture, a button of its own: back to the chat.
        .overlay(alignment: .top) {
            Color.clear.aspectRatio(16 / 10, contentMode: .fit).allowsHitTesting(false).overlay(alignment: .bottomTrailing) {
                Button("Open chat", action: openChat).buttonStyle(.look(.plain, height: 28)).padding(8)
                    .opacity(hovering ? 1 : 0).allowsHitTesting(hovering)
                    .help(model.chatTitle(session: thing.session).map { "Back to “\($0)”, which made it" } ?? "Back to the chat that made it")
                    .accessibilityLabel("Open the chat that made \(thing.title)")
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .contextMenu {
            Button("Open", action: open)
            Button("Open Its Chat", action: openChat)
            Divider()
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(thing.url.absoluteString, forType: .string)
            }
            Divider()
            Button("Remove from Library") { withAnimation(.snappy(duration: 0.15)) { ClaudeLibrary.shared.remove(thing) } }
        }
    }

    private func open() { withAnimation(.snappy(duration: 0.18)) { model.view(thing, in: windowID) } }
    private func openChat() { model.openChat(session: thing.session, folder: thing.folder, in: windowID) }
}

/// What stands for something Shannon hasn't shown yet: a page, a design or a sheet of paper, drawn, in colors that
/// stay its own.
private struct MadeDrawing: View {
    let thing: MadeThing

    /// Two colors that go together.
    private static let pairs: [(UInt32, UInt32)] = [(0x8B3F2C, 0x8E9C86), (0xC99A3B, 0x5B7DA8), (0x3E6B57, 0xD9A08B), (0x3E6FD0, 0xE2C08D), (0x6B4E9B, 0xA9BFA2), (0xB4553A, 0x3B5B73)]
    private static let papers: [UInt32] = [0xDDE1DA, 0xE8D3BC, 0xD5DCE6, 0xE6D9E0]

    var body: some View {
        let number = thing.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        let pair = Self.pairs[number % Self.pairs.count], paper = Self.papers[number % Self.papers.count]
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 160, y: size.height / 100)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ hex: UInt32, _ radius: CGFloat = 0) {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius), with: .color(Color(nsColor: NSColor(hex: hex))))
            }
            switch thing.kind {
            case .page:
                box(0, 0, 160, 100, 0xF6F2EC)
                box(14, 16, 74, 9, 0x22201D, 1); box(14, 29, 48, 9, 0x22201D, 1)
                box(14, 52, 40, 34, pair.0, 2); box(60, 52, 40, 34, pair.1, 2); box(106, 52, 40, 34, pair.0, 2)
            case .design:
                box(0, 0, 160, 100, 0xE9E3DA)
                box(16, 16, 58, 68, 0xFDFBF8, 2); box(24, 24, 42, 24, pair.0, 1); box(24, 54, 30, 5, 0x22201D); box(24, 64, 42, 3, 0xCFC6BB); box(24, 71, 34, 3, 0xCFC6BB)
                box(86, 16, 58, 30, pair.1, 2); box(86, 54, 26, 30, 0xFDFBF8, 2); box(118, 54, 26, 30, pair.0, 2)
            case .doc:
                box(0, 0, 160, 100, paper)
                box(46, 14, 68, 86, 0xFDFBF8)
                box(56, 24, 30, 7, 0x22201D)
                box(56, 38, 48, 4, 0xCFC6BB); box(56, 48, 48, 4, 0xCFC6BB); box(56, 58, 32, 4, 0xCFC6BB)
            }
        }
    }
}

/// A design or page Claude made, open inside the Library: its name and where it's from above it, a way back to the
/// list, to its chat, or into the browser's tabs.
struct MadeViewer: View {
    let viewed: AppModel.Viewed
    let place: WindowStage.Place
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let thing = viewed.thing
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                LookIcon("chevron.left", "Back to \(place.title)", keys: "⌘W") { withAnimation(.snappy(duration: 0.18)) { model.closeViewer(in: windowID) } }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(thing.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Text(Made.from(thing, model: model)).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1)
                }
                Spacer(minLength: 8)
                LookIcon("arrow.clockwise", "Reload") { viewed.page.reload() }
                LookIcon("arrow.up.right.square", "Open it as a web tab") { model.moveViewerToTabs(in: windowID) }
                Button("Beside its chat") { withAnimation(.snappy(duration: 0.2)) { model.openBeside(in: windowID) } }
                    .buttonStyle(.look(.main, height: 28))
                    .help("The chat that made it on the left, this on the right, kept together: it reloads when Claude changes it")
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 8)
            .frame(height: 44)
            // Its empty part still moves the window, as a title bar does.
            .background(TitleBarArea())
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            viewed.page.view
        }
        .id(thing.id)
    }
}

// MARK: - Design

/// Ask for a design in a new session; the designs Claude made are under it.
struct DesignPage: View {
    let windowID: UUID
    let model: AppModel
    @State private var idea = ""
    @FocusState private var focused: Bool
    private var library: ClaudeLibrary { .shared }

    var body: some View {
        let designs = library.things.filter { $0.kind == .design }
        if designs.isEmpty {
            VStack(spacing: 0) {
                PlaceBar(title: "Design", ai: .claude) { EmptyView() }
                ask.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            PlacePage(title: "Design", ai: .claude) { EmptyView() } content: {
                ask.frame(maxWidth: .infinity).padding(.top, 28).padding(.bottom, 28)
                PlaceHeading(title: "Your designs")
                MadeGrid(things: designs, windowID: windowID, model: model)
            }
        }
    }

    private var ask: some View {
        VStack(spacing: 10) {
            LookEmptyIcon("pencil").padding(.bottom, 8)
            Text("What should Claude draw?").title().foregroundStyle(.look(Look.text)).accessibilityAddTraits(.isHeader)
            Text("Say it in your own words. A page, a poster, a new screen for your app.").font(Look.body).foregroundStyle(.look(Look.muted))
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 8) {
                LookWords("A page for the spring sale…", text: $idea, lines: 1...6)
                    .font(Look.reading)
                    .focused($focused)
                    .onSubmit(start)
                    .padding(.leading, 8)
                    .frame(minHeight: Composer.row)
                    .accessibilityLabel("What to design")
                SendOrStop(stops: false, doing: "", act: start)
            }
            .padding(8)
            .modifier(ComposerBox())
            .frame(maxWidth: 560)
            .padding(.top, 10)
            Text(whereItStarts).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
        }
        .multilineTextAlignment(.center)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
    }

    /// "Starts a new session in Shop": the project of the session you're on.
    private var whereItStarts: String {
        let project = model.window(windowID)?.activeTab.flatMap(model.project(ofTab:))
        return "Starts a new session" + (project.map { " in \($0.name)" } ?? "")
    }

    private func start() {
        let words = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        idea = ""
        // A design to look at, not changes to the project the session starts in.
        model.newSession(in: windowID, message: "Design this as a visual design I can look at, without changing this project’s files: " + words, anyAI: false)
    }
}
