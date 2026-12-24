import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

extension AppModel {
    /// The project of the chat you're in, by the name you gave it, else its folder's.
    func panelProject(in windowID: UUID) -> String? {
        guard let tab = window(windowID)?.activeTab else { return nil }
        if let project = project(ofTab: tab) { return project.name }
        return currentDirectory(of: tab).flatMap { $0 == NSHomeDirectory() || $0 == "/" ? nil : ($0 as NSString).lastPathComponent }
    }
}

/// The right panel's one subject: the project the chat on screen works in. Its pull request when there is one, what
/// changed (or all its files), then, at the foot, sending the changes.
struct ProjectPanel: View {
    let windowID: UUID
    let model: AppModel
    /// Back to the chat, in a window with room for one of the two.
    let back: (() -> Void)?

    var body: some View {
        let tab = model.window(windowID)?.activeTab
        let start = tab.flatMap(model.currentDirectory(of:))
        let pane = tab?.focusedPaneID
        // Where the chat works on it, which can be another copy of the project than the one it started in.
        let folder = pane.flatMap(model.projectFolder(ofPane:))
        let name = model.panelProject(in: windowID)
        Group {
            if let start, let pane {
                Group {
                    switch folder.map(PullRequestDesk.shared.place(of:)) {
                    case .looking, nil:
                        PanelShell(name: name, back: back) { VoiceRing(mode: .loading).frame(width: 22, height: 22).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    case .nothing: nothing(name)
                    case .project(let desk):
                        ProjectFiles(desk: desk, name: name ?? (desk.root as NSString).lastPathComponent, windowID: windowID, model: model, pane: pane, back: back).id(desk.root)
                    }
                }
                .task(id: [start, folder, model.agents[pane]?.workFolder]) {
                    // What changed shows as it happens; GitHub is asked once a minute (PullRequestDesk).
                    while !Task.isCancelled {
                        model.lookAtProject(ofPane: pane)
                        try? await Task.sleep(for: .seconds(NSApp.isActive ? 5 : 30))
                    }
                }
                // A turn that ended may have changed files, pushed, or fixed a check.
                .onChange(of: model.agents[pane]?.status, initial: true) { was, now in
                    guard now == .idle, let folder else { return }
                    // What it was asked to put right, it has had its turn for.
                    if case .project(let desk) = PullRequestDesk.shared.place(of: folder), desk.askedToFix != nil { desk.askedToFix = nil }
                    if was != now { model.lookAtProject(ofPane: pane, now: true) }
                }
            } else { nothing(name) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func nothing(_ name: String?) -> some View {
        PanelShell(name: name, back: back) { NothingChanged(name: name) }
    }
}

private struct NothingChanged: View {
    let name: String?
    var body: some View {
        LookEmpty("Nothing changed yet", name.map { "Files Claude changes in \($0) show up here." } ?? "Files Claude changes in a project show up here.", symbol: "arrow.triangle.branch")
    }
}

/// The panel's first row: the project, its branch, and what a button does about all of it.
private struct PanelShell<Buttons: View, Content: View>: View {
    let name: String?
    var branch: String?
    let back: (() -> Void)?
    var backName = "Back to the chat"
    @ViewBuilder var buttons: Buttons
    @ViewBuilder var content: Content

    init(name: String?, branch: String? = nil, back: (() -> Void)?, backName: String = "Back to the chat", @ViewBuilder buttons: () -> Buttons = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.name = name; self.branch = branch; self.back = back; self.backName = backName; self.buttons = buttons(); self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let back { LookIcon("chevron.left", backName, action: back).padding(.leading, -8) }
                Image(systemName: "folder").font(.system(size: 14, weight: .medium)).foregroundStyle(.look(Look.muted)).accessibilityHidden(true)
                Text(name ?? "No project").font(Look.readingStrong).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                    .accessibilityAddTraits(.isHeader)
                if let branch { Text("on \(branch)").font(Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(.middle).help("The branch your changes are on") }
                Spacer(minLength: 0)
                buttons
            }
            .padding(.leading, 16).padding(.trailing, 8)
            .frame(height: 44)
            content
        }
    }
}

private struct ProjectFiles: View {
    let desk: ProjectDesk
    let name: String
    let windowID: UUID
    let model: AppModel
    let pane: UUID?
    let back: (() -> Void)?
    @State private var search = ""
    @State private var searching = false
    @State private var openFolders: Set<String> = []
    @State private var pointerHere = false

    /// The one you picked here; until then, the changes, or in a project that isn't on GitHub, its files.
    private var tab: ProjectDesk.List {
        desk.list ?? (desk.local.map { $0.slug == nil && $0.files.isEmpty } == true ? .files : .changes)
    }

    var body: some View {
        if let pr = desk.viewing {
            PanelShell(name: name, back: { withAnimation(.snappy(duration: 0.18)) { desk.viewing = nil } }, backName: "Back to your changes") {
                other(pr)
            }
        } else {
            PanelShell(name: name, branch: desk.local?.branch, back: back) {
                if desk.reading { VoiceRing(mode: .loading).frame(width: 14, height: 14).frame(width: Look.target, height: Look.target) }
                else { LookIcon("arrow.clockwise", "Look for changes again", size: 13) { desk.refresh() } }
            } content: {
                ScrollViewReader { list in
                    scroller.onChange(of: model.review(in: windowID)?.current) { _, now in
                        // Reading on in the page, its row comes along; picked here, the list stays as it is.
                        guard !pointerHere, tab == .changes, let file = desk.local?.files.first(where: { $0.path == now }) else { return }
                        list.scrollTo(file.uncommitted ? file.idToSend : file.idSent, anchor: UnitPoint(x: 0.5, y: 0.4))
                    }
                }
                .onHover { pointerHere = $0 }
                PanelFoot(desk: desk, chat: PanelChat(model: model, pane: pane))
            }
        }
    }

    private var scroller: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                if let pr = desk.mine {
                    PullCard(pr: pr, mine: true, desk: desk, windowID: windowID, model: model, pane: pane).padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
                }
                Section {
                    switch tab {
                    case .changes: ChangesList(desk: desk, name: name, windowID: windowID, model: model)
                    case .files: FilesList(desk: desk, windowID: windowID, model: model, search: search, open: $openFolders)
                    case .pulls: PullsList(desk: desk, windowID: windowID, model: model, chat: PanelChat(model: model, pane: pane))
                    }
                } header: { sections }
            }
            .padding(.bottom, 16)
        }
        .scrollIndicators(.automatic)
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                // Without the numbers where there's no room for them.
                ViewThatFits(in: .horizontal) {
                    titles(changed: desk.local?.files.count ?? 0, pulls: desk.open.count)
                    titles(changed: 0, pulls: 0)
                }
                Spacer(minLength: 0)
                if tab == .files {
                    LookIcon("magnifyingglass", searching ? "Close the search" : "Find a file", size: 13, lit: searching) {
                        searching.toggle()
                        if !searching { search = "" }
                    }
                    .padding(.trailing, -8)
                }
            }
            .frame(height: 32)
            if tab == .files, searching { LookField("Find a file", text: $search, symbol: "magnifyingglass").padding(.bottom, 6) }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.look(Look.card))
    }

    private func titles(changed: Int, pulls: Int) -> some View {
        HStack(spacing: 14) {
            section(.changes, count("Changed", changed), help: "What changed in this project")
            section(.files, "All files", help: "Everything in this project")
            section(.pulls, count("Pull requests", pulls), help: "What’s been sent to GitHub, yours and others’")
        }
    }

    private func count(_ name: String, _ n: Int) -> String { n == 0 ? name : "\(name) \(n)" }

    private func section(_ which: ProjectDesk.List, _ title: String, help: String) -> some View {
        Button { desk.list = which } label: {
            Text(title).font(tab == which ? Look.bodyStrong : Look.body).foregroundStyle(.look(tab == which ? Look.text : Look.muted)).monospacedDigit().lineLimit(1).fixedSize()
                .frame(height: 28).contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .help(help)
        .accessibilityAddTraits(tab == which ? .isSelected : [])
    }

    // MARK: Others'

    /// One from the list: what it says, what it changes.
    @ViewBuilder private func other(_ pr: PullRequest) -> some View {
        let source = Reviewing.Source.pull(pr)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PullCard(pr: pr, mine: false, desk: desk, windowID: windowID, model: model, pane: pane).padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
                switch desk.pulled[ProjectDesk.key(pr)] {
                case .files(let files):
                    Text("Changes \(files.count) file\(files.count == 1 ? "" : "s")").font(Look.bodyStrong).foregroundStyle(.look(Look.text)).padding(.horizontal, 16).frame(height: 32)
                    ForEach(files) { file in
                        let review = model.review(in: windowID)
                        ChangeRow(file: ChangedFile(path: file.path, oldPath: file.oldPath, kind: file.kind, added: file.added, removed: file.removed, binary: file.binary),
                                  selected: review?.source == source && review?.current == file.path) {
                            model.showReview(file.path, of: source, in: windowID, desk: desk)
                        }
                    }
                case .failed(let why): PanelNote(why)
                case .reading, nil: VoiceRing(mode: .loading).frame(width: 22, height: 22).frame(maxWidth: .infinity).padding(.top, 20)
                }
            }
            .padding(.bottom, 16)
        }
        .task(id: pr.number) { if let full = await desk.look(at: pr.number), desk.viewing?.number == pr.number { desk.viewing = full } }
        PanelFoot(desk: desk, chat: PanelChat(model: model, pane: pane), others: true)
    }
}

private struct PanelNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity).padding(.horizontal, 28).padding(.vertical, 60)
    }
}

// MARK: - Its pull requests

/// The project's other open pull requests, then the last ones that went in. This branch's own is above the lists.
private struct PullsList: View {
    let desk: ProjectDesk
    let windowID: UUID
    let model: AppModel
    let chat: PanelChat
    @State private var every = false

    var body: some View {
        if desk.local == nil || desk.github == .looking && desk.local?.slug != nil {
            VoiceRing(mode: .loading).frame(width: 22, height: 22).frame(maxWidth: .infinity).padding(.top, 60)
        } else if let slug = desk.local?.slug {
            switch desk.github {
            case .needsTool, .signedOut: PanelNote("Once that’s set up below, the project’s pull requests show up here.")
            case .failed where desk.open.isEmpty: PanelNote("GitHub didn’t answer. Shannon asks again in a minute.")
            default: lists(slug)
            }
        } else {
            LookEmpty("Not on GitHub", "Once this project is on GitHub, you send its changes from here, and see what others sent.", symbol: "arrow.triangle.pull") {
                if chat.canAsk { Button("Ask \(chat.name) to put it there") { chat.ask(Self.putItThere) }.buttonStyle(.look(.plain)) }
            }
            .frame(minHeight: 360)
        }
    }

    static let putItThere = "Put this project on GitHub. First tell me what you'd leave out (secrets, packages, builds), and ask me for its name and whether it should be private, and wait for my answer. "
        + "Then set up git here if it isn't yet, commit, make the repository with gh, push, and give me its link."

    @ViewBuilder private func lists(_ slug: String) -> some View {
        let others = desk.open.filter { $0.number != desk.mine?.number }
        let merged = (desk.merged ?? []).filter { $0.number != desk.mine?.number }.prefix(5)
        Group {
            if others.isEmpty {
                if merged.isEmpty, desk.mine == nil {
                    LookEmpty("No pull request yet", "Name your changes and send them: the pull request shows up here.", symbol: "arrow.triangle.pull").frame(minHeight: 300)
                } else {
                    Text(desk.mine.map { $0.state == .open || $0.state == .draft } == true ? "No other pull request is open." : "No pull request is open.")
                        .font(Look.body).foregroundStyle(.look(Look.muted)).padding(.horizontal, 16).frame(height: 32)
                }
            } else {
                heading("Waiting for a look")
                ForEach(every ? others : Array(others.prefix(6))) { pr in row(pr) }
                if others.count > 6, !every { LookLink("See all \(others.count)") { every = true }.padding(.horizontal, 16).padding(.top, 6) }
            }
            if !merged.isEmpty {
                heading("Merged lately").padding(.top, 14)
                ForEach(merged) { pr in row(pr) }
            }
            if let url = URL(string: "https://github.com/\(slug)/pulls?q=is%3Apr") {
                LookLink("See them all on GitHub") { model.panelGivesWay(in: windowID); model.showPage(in: windowID); model.atlast(windowID).open(url) }
                    .padding(.horizontal, 16).padding(.top, 12)
            }
        }
        // Again when one goes in or another comes up.
        .task(id: desk.open.map(\.number) + [desk.mine.map { $0.state == .merged ? -$0.number : $0.number } ?? 0]) { desk.readMerged() }
    }

    private func heading(_ words: String) -> some View {
        Text(words).font(Look.labelStrong).foregroundStyle(.look(Look.faint)).padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
    }

    private func row(_ pr: PullRequest) -> some View {
        PullRequestRow(pr: pr) { withAnimation(.snappy(duration: 0.18)) { desk.viewing = pr } }
    }
}

// MARK: - The project's files

/// The changed files: a box to tick for each one that isn't saved yet, then those that are, which go along.
private struct ChangesList: View {
    let desk: ProjectDesk
    let name: String
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let changes = desk.changes, review = model.review(in: windowID)
        let at = review?.source == .here ? review?.current : nil
        let sends = desk.local?.slug != nil
        if desk.local == nil {
            VoiceRing(mode: .loading).frame(width: 22, height: 22).frame(maxWidth: .infinity).padding(.top, 60)
        } else if changes.new.isEmpty, changes.committed.isEmpty {
            if desk.mine != nil { PanelNote("Nothing changed since. New changes show up here.") }
            else { NothingChanged(name: name).frame(minHeight: 360) }
        } else {
            ForEach(changes.new, id: \.idToSend) { file in
                ChangeRow(file: file, selected: at == file.path, tick: sends ? .init(on: desk.isTicked(file)) { desk.ticks[file.path] = !desk.isTicked(file) } : nil,
                          warning: warning(file)) { model.showReview(file.path, in: windowID, desk: desk) }
                    .contextMenu {
                        if sends {
                            Button("Send Every File") { for file in changes.new { desk.ticks[file.path] = true } }
                            Button("Leave Every File Out") { for file in changes.new { desk.ticks[file.path] = false } }
                            Divider()
                        }
                        FileActions(path: file.path, root: desk.root, windowID: windowID, model: model)
                    }
            }
            let keys = desk.local?.committedSecrets ?? []
            ForEach(changes.committed, id: \.idSent) { file in
                ChangeRow(file: file, selected: at == file.path, tick: sends ? .init(on: true, flip: nil) : nil,
                          warning: keys.contains(file) ? ("may hold a password", "It’s saved on this branch already, so it goes to GitHub with the rest") : nil) { model.showReview(file.path, in: windowID, desk: desk) }
                    .contextMenu { FileActions(path: file.path, root: desk.root, windowID: windowID, model: model) }
            }
        }
    }

    private func warning(_ file: ChangedFile) -> (word: String, help: String)? {
        guard file.isNew else { return nil }
        if file.mayHoldSecrets { return ("may hold a password", "Only sent if you tick it") }
        return ProjectDesk.size(file, in: desk.root) > ProjectDesk.biggest ? ("too big for GitHub", "GitHub takes files up to 100 MB") : nil
    }
}

/// A file that goes from one list to the other is another row there: the list would keep the first one's.
extension ChangedFile {
    fileprivate var idToSend: String { "to send " + path }
    fileprivate var idSent: String { "sent " + path }
    /// What happened to it, when it isn't just changed.
    fileprivate var word: String? { switch kind { case .added: "new"; case .renamed: "moved"; case .deleted: "deleted"; case .modified: nil } }
}

private struct ChangeRow: View {
    /// Whether it goes with what you send. Without `flip`, it's settled.
    struct Tick { let on: Bool; let flip: (() -> Void)? }

    let file: ChangedFile
    let selected: Bool
    var tick: Tick?
    /// In place of its folder, and why.
    var warning: (word: String, help: String)?
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            if let tick {
                Button { tick.flip?() } label: { LookCheck(on: tick.on).opacity(tick.flip == nil ? 0.45 : 1).frame(height: 32).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .disabled(tick.flip == nil)
                    .help(tick.flip == nil ? "Saved already: it goes along" : tick.on ? "Leave \(file.name) out" : "Send \(file.name)")
                    .accessibilityLabel("Send \(file.name)")
                    .accessibilityAddTraits(.isToggle)
                    .accessibilityValue(tick.on ? "on" : "off")
            }
            Button(action: open) {
                HStack(spacing: 8) {
                    Text(file.name).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                        .strikethrough(file.kind == .deleted, color: .look(Look.text)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                    let about = warning?.word ?? [file.folder, file.word ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
                    if !about.isEmpty { Text(about).font(Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(.head) }
                    Spacer(minLength: 4)
                    LineCounts(added: file.added, removed: file.removed)
                }
                .frame(height: 32)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
        }
        .padding(.horizontal, 16)
        .background(.look(selected ? Look.on : hovering ? Look.raised : Look.card))
        .onHover { hovering = $0 }
        .help([file.path + (file.oldPath.map { ", was \($0)" } ?? ""), warning?.help].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .contain)
    }
}

struct LineCounts: View {
    let added: Int
    let removed: Int
    var body: some View {
        Text([added > 0 ? "+\(added)" : nil, removed > 0 ? "−\(removed)" : nil].compactMap { $0 }.joined(separator: " "))
            .font(Look.body.monospacedDigit())
            .foregroundStyle(.look(Look.muted))
            .fixedSize()
            .accessibilityLabel("\(added) lines added, \(removed) removed")
    }
}

/// Every file of the project, in its folders; the changed ones say so.
private struct FilesList: View {
    let desk: ProjectDesk
    let windowID: UUID
    let model: AppModel
    let search: String
    @Binding var open: Set<String>

    var body: some View {
        let review = model.review(in: windowID)
        let at = review?.source == .here ? review?.current : nil
        let changed = Dictionary((desk.local?.files ?? []).map { ($0.path, $0.word ?? "changed") }, uniquingKeysWith: { a, _ in a })
        if let tree = desk.paths {
            let query = search.trimmingCharacters(in: .whitespaces)
            if query.isEmpty {
                ForEach(tree.rows(open: open)) { row in
                    FileRow(name: row.name, about: row.isFolder ? "" : changed[row.path] ?? "", depth: row.depth, folder: row.isFolder ? open.contains(row.path) : nil,
                            selected: !row.isFolder && at == row.path) {
                        if row.isFolder { if open.contains(row.path) { open.remove(row.path) } else { open.insert(row.path) } } else { show(row.path) }
                    }
                    .contextMenu { FileActions(path: row.path, root: desk.root, windowID: windowID, model: model) }
                }
                if tree.count == 0 { PanelNote("No files yet.") }
            } else {
                let found = FileIndex.matching(query, in: Array(desk.listed), limit: 60).map { String($0.insert.dropFirst()) }
                ForEach(found.map { Found(path: $0) }) { found in
                    let path = found.path
                    FileRow(name: (path as NSString).lastPathComponent, about: [(path as NSString).deletingLastPathComponent, changed[path] ?? ""].filter { !$0.isEmpty }.joined(separator: ", "),
                            depth: 0, folder: nil, selected: at == path) { show(path) }
                        .contextMenu { FileActions(path: path, root: desk.root, windowID: windowID, model: model) }
                }
                if found.isEmpty { PanelNote("No file by that name.") }
            }
        } else {
            VoiceRing(mode: .loading).frame(width: 22, height: 22).frame(maxWidth: .infinity).padding(.top, 60)
        }
    }

    private struct Found: Identifiable { let path: String; var id: String { "found " + path } }

    private func show(_ path: String) { model.showReview(path, whole: true, in: windowID, desk: desk) }
}

private struct FileRow: View {
    let name: String
    /// Its folder in a search, and what happened to it.
    let about: String
    let depth: Int
    /// Open or closed, for a folder; nil for a file.
    let folder: Bool?
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: folder == nil ? "doc" : "folder").font(.system(size: 13)).foregroundStyle(.look(Look.muted)).frame(width: 16)
                Text(name).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if !about.isEmpty { Text(about).font(Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(.head) }
                Spacer(minLength: 4)
                if let folder {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(.look(Look.faint))
                        .rotationEffect(.degrees(folder ? 90 : 0)).opacity(hovering || folder ? 1 : 0)
                }
            }
            .padding(.leading, 16 + CGFloat(depth) * 20)
            .padding(.trailing, 16)
            .frame(height: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .background(.look(selected ? Look.on : hovering ? Look.raised : Look.card))
        .onHover { hovering = $0 }
        .accessibilityLabel(name + (folder == nil ? "" : folder! ? ", folder, open" : ", folder"))
    }
}
