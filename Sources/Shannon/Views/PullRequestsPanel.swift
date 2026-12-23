import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// The right panel's project, the one the chat on screen works in: its changes and the pull request they go in
/// (named, sent and followed from here), its files, and the repository's other pull requests.
struct PullRequestsPanel: View {
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let tab = model.window(windowID)?.activeTab
        let folder = tab.flatMap(model.currentDirectory(of:))
        let pane = tab?.focusedPaneID
        Group {
            if let folder {
                Group {
                    switch PullRequestDesk.shared.place(of: folder) {
                    case .looking: ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .notGit:
                        PanelEmpty(symbol: "arrow.triangle.pull", title: "Not a git project",
                                   text: "This chat’s folder isn’t in a git repository, so there are no changes to show.")
                    case .project(let desk):
                        ProjectPanel(desk: desk, windowID: windowID, model: model, pane: pane).id(desk.root)
                    }
                }
                .task(id: folder) {
                    // What changed shows as it happens; GitHub is asked once a minute (PullRequestDesk).
                    while !Task.isCancelled {
                        PullRequestDesk.shared.refresh(folder)
                        try? await Task.sleep(for: .seconds(NSApp.isActive ? 5 : 30))
                    }
                }
                // A turn that ended may have changed files, pushed, or fixed a check.
                .onChange(of: pane.flatMap { model.agents[$0]?.status }) { _, now in
                    if now == .idle { PullRequestDesk.shared.refresh(folder, now: true) }
                }
            } else {
                PanelEmpty(symbol: "arrow.triangle.pull", title: "Changes and pull requests",
                           text: "Open a chat in a project to see what changed in it here.")
            }
        }
    }
}

private struct ProjectPanel: View {
    enum Tab: String { case changes, files, others }

    let desk: ProjectDesk
    let windowID: UUID
    let model: AppModel
    let pane: UUID?
    @AppStorage("projectPanelTab") private var tab: Tab = .changes
    @State private var search = ""
    @State private var openFolders: Set<String> = []
    @State private var pointerHere = false

    var body: some View {
        ScrollViewReader { list in
            scroller.onChange(of: model.review(in: windowID)?.current) { _, now in
                // Reading on in the page, its row comes along; picked here, the list stays as it is.
                guard !pointerHere, tab == .changes, desk.viewing == nil, let file = desk.local?.files.first(where: { $0.path == now }) else { return }
                list.scrollTo(file.uncommitted ? file.idToSend : file.idSent, anchor: UnitPoint(x: 0.5, y: 0.4))
            }
        }
        .onHover { pointerHere = $0 }
    }

    private var scroller: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                if let pr = desk.viewing {
                    other(pr)
                } else {
                    header.padding(.bottom, 10)
                    PullCard(desk: desk, windowID: windowID, model: model, pane: pane).padding(.bottom, 14)
                    Section {
                        switch tab {
                        case .changes: ChangesList(desk: desk, windowID: windowID, model: model)
                        case .files: FilesList(desk: desk, windowID: windowID, model: model, search: search, open: $openFolders)
                        case .others: others
                        }
                    } header: { sections }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.automatic)
    }

    private var header: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(desk.local?.slug ?? (desk.root as NSString).lastPathComponent).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                    .lineLimit(1).truncationMode(.middle)
                Label(desk.local.map { $0.branch ?? "no branch" } ?? " ", systemImage: "arrow.triangle.branch").font(Look.label).foregroundStyle(.look(Look.muted))
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if desk.reading { ProgressView().controlSize(.mini).frame(width: Look.target, height: Look.target) }
            else { LookIcon("arrow.clockwise", "Look again", size: 12) { desk.refresh() } }
        }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 8) {
            LookSwitch([.init(Tab.changes, count("Changes", desk.local?.files.count ?? 0), help: "What changed in this project"),
                        .init(.files, "Files", help: "All of the project’s files"),
                        .init(.others, count("Open PRs", desk.open.count { $0.number != desk.mine?.number }), help: "The repository’s open pull requests")],
                       on: tab, height: 32) { tab = $0 }
            if tab == .files { LookField("Find a file", text: $search, symbol: "magnifyingglass") }
        }
        .padding(.top, 2).padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.look(Look.card))
    }

    private func count(_ name: String, _ n: Int) -> String { n == 0 ? name : "\(name) \(n)" }

    // MARK: Others

    @ViewBuilder private var others: some View {
        let others = desk.open.filter { $0.number != desk.mine?.number }
        if others.isEmpty {
            note(desk.github == .ready ? "No other open pull requests." : desk.github == .looking ? "Asking GitHub…" : "GitHub’s pull requests show here once it’s set up above.")
        } else {
            ForEach(others) { pr in
                PullRequestRow(pr: pr) { withAnimation(.snappy(duration: 0.18)) { desk.viewing = pr } }
            }
            if desk.open.count == 30 { note("The 30 newest.") }
        }
    }

    private func note(_ text: String) -> some View { Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 6) }

    /// One from the list: what it says, what it changes.
    @ViewBuilder private func other(_ pr: PullRequest) -> some View {
        let source = Reviewing.Source.pull(pr)
        Button { withAnimation(.snappy(duration: 0.18)) { desk.viewing = nil } } label: {
            Label("Back", systemImage: "chevron.left").font(Look.bodyOn).foregroundStyle(.look(Look.muted)).frame(height: Look.target).contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .padding(.bottom, 6)
        .task(id: pr.number) { if let full = await desk.look(at: pr.number), desk.viewing?.number == pr.number { desk.viewing = full } }
        OpenPullCard(pr: pr, mine: false, desk: desk, windowID: windowID, model: model, pane: pane).padding(.bottom, 14)
        switch desk.pulled[ProjectDesk.key(pr)] {
        case .files(let files):
            Text("Changes · \(files.count)").font(Look.labelStrong).foregroundStyle(.look(Look.muted)).padding(.leading, 6).padding(.bottom, 4)
            ForEach(files) { file in
                let review = model.review(in: windowID)
                ChangeRow(file: ChangedFile(path: file.path, oldPath: file.oldPath, kind: file.kind, added: file.added, removed: file.removed, binary: file.binary),
                          selected: review?.source == source && review?.current == file.path, ticked: nil) {
                    model.showReview(file.path, of: source, in: windowID, desk: desk)
                }
            }
        case .failed(let why): note(why)
        case .reading, nil: ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 20)
        }
    }
}

// MARK: - The project's files

/// The changed files: new ones to tick for the next push, then what's committed.
private struct ChangesList: View {
    let desk: ProjectDesk
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let changes = desk.changes, review = model.review(in: windowID)
        let at = review?.source == .here ? review?.current : nil
        if desk.local == nil {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 20)
        } else if changes.new.isEmpty, changes.committed.isEmpty {
            Text("Nothing changed. What you or Claude change in this project shows here.").font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 6)
        } else {
            if !changes.new.isEmpty {
                let ticked = changes.new.count { desk.isTicked($0) }
                HStack(spacing: 8) {
                    if desk.local?.slug != nil {
                        TickBox(on: ticked == changes.new.count, some: ticked > 0, label: ticked == changes.new.count ? "Leave all out" : "Send all") {
                            let all = ticked < changes.new.count
                            for file in changes.new { desk.ticks[file.path] = all }
                        }
                    }
                    Text("\(desk.local?.slug == nil ? "Not committed yet" : "Not pushed yet") · \(ticked == changes.new.count || desk.local?.slug == nil ? "" : "\(ticked) of ")\(changes.new.count)").font(Look.labelStrong).foregroundStyle(.look(Look.muted))
                }
                .padding(.leading, 6).padding(.vertical, 4)
                ForEach(changes.new, id: \.idToSend) { file in
                    ChangeRow(file: file, selected: at == file.path, ticked: desk.local?.slug == nil ? nil : desk.isTicked(file), tick: { desk.ticks[file.path] = !desk.isTicked(file) },
                              warning: warning(file)) { model.showReview(file.path, in: windowID, desk: desk) }
                        .contextMenu { FileActions(path: file.path, root: desk.root, windowID: windowID, model: model) }
                }
            }
            if !changes.committed.isEmpty {
                Text("\(committed) · \(changes.committed.count)").font(Look.labelStrong).foregroundStyle(.look(Look.muted))
                    .padding(.leading, 6).padding(.top, changes.new.isEmpty ? 4 : 14).padding(.bottom, 4)
                let keys = desk.local?.committedSecrets ?? []
                ForEach(changes.committed, id: \.idSent) { file in
                    ChangeRow(file: file, selected: at == file.path, ticked: nil, warning: keys.contains(file) ? "May hold passwords or keys, and is in a commit GitHub doesn’t have yet" : nil) { model.showReview(file.path, in: windowID, desk: desk) }
                        .contextMenu { FileActions(path: file.path, root: desk.root, windowID: windowID, model: model) }
                }
            }
        }
    }

    private var committed: String {
        guard let local = desk.local else { return "Committed" }
        return local.unpushed == 0 && !local.onBase ? "On GitHub" : "Committed"
    }

    private func warning(_ file: ChangedFile) -> String? {
        guard file.isNew else { return nil }
        if file.mayHoldSecrets { return "May hold passwords or keys: only sent if you tick it" }
        return ProjectDesk.size(file, in: desk.root) > ProjectDesk.biggest ? "Too big for GitHub (over 100 MB)" : nil
    }
}

/// A file that goes from one list to the other is another row there: the list would keep the first one's.
extension ChangedFile {
    fileprivate var idToSend: String { "to send " + path }
    fileprivate var idSent: String { "sent " + path }
}

private struct TickBox: View {
    let on: Bool
    var some = false
    let label: String
    let tick: () -> Void

    var body: some View {
        Button(action: tick) {
            Image(systemName: on ? "checkmark.square.fill" : some ? "minus.square.fill" : "square")
                .font(.system(size: 14))
                .foregroundStyle(.look(on || some ? Look.done : Look.faint))
                .frame(width: 20, height: Look.target)
                .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(on ? "on" : "off")
    }
}

private struct ChangeRow: View {
    let file: ChangedFile
    let selected: Bool
    /// Goes with the next push; nil: nothing to tick.
    let ticked: Bool?
    var tick: () -> Void = {}
    var warning: String?
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            if let ticked { TickBox(on: ticked, label: ticked ? "Leave \(file.name) out" : "Send \(file.name)", tick: tick) }
            Button(action: open) {
                HStack(spacing: 7) {
                    KindMark(kind: file.kind)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(file.name).font(Look.body).foregroundStyle(.look(ticked == false ? Look.muted : Look.text))
                            .strikethrough(file.kind == .deleted, color: .look(Look.muted)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                        if !file.folder.isEmpty { Text(file.folder).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.head) }
                    }
                    Spacer(minLength: 4)
                    if warning != nil { Image(systemName: "key.fill").font(.system(size: 10)).foregroundStyle(.look(Look.needsYou)) }
                    LineCounts(added: file.added, removed: file.removed)
                }
                .frame(height: Look.target)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
        }
        .padding(.horizontal, 6)
        .lookRow(selected: selected, hovering: hovering)
        .onHover { hovering = $0 }
        .help(warning ?? file.path + (file.oldPath.map { "\nwas \($0)" } ?? ""))
        .accessibilityElement(children: .contain)
    }
}

/// New, changed, moved or deleted.
private struct KindMark: View {
    let kind: ChangedFile.Kind
    var body: some View {
        let (letter, color, name): (String, NSColor, String) = switch kind {
        case .added: ("plus", DiffColors.added, "New")
        case .modified: ("circle.fill", Look.needsYou, "Changed")
        case .renamed: ("arrow.right", Look.done, "Moved")
        case .deleted: ("minus", Look.danger, "Deleted")
        }
        Image(systemName: letter).font(.system(size: kind == .modified ? 6 : 10, weight: .bold)).foregroundStyle(.look(color)).frame(width: 12)
            .accessibilityLabel(name)
    }
}

private struct LineCounts: View {
    let added: Int
    let removed: Int
    var body: some View {
        HStack(spacing: 5) {
            if added > 0 { Text("+\(added)").foregroundStyle(.look(DiffColors.added)) }
            if removed > 0 { Text("−\(removed)").foregroundStyle(.look(DiffColors.removed)) }
        }
        .font(Look.label.monospacedDigit())
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(added) lines added, \(removed) removed")
    }
}

/// Every file git knows or would take, in its folders; the changed ones marked.
private struct FilesList: View {
    let desk: ProjectDesk
    let windowID: UUID
    let model: AppModel
    let search: String
    @Binding var open: Set<String>

    var body: some View {
        let review = model.review(in: windowID)
        let at = review?.source == .here ? review?.current : nil
        let changed = Dictionary((desk.local?.files ?? []).map { ($0.path, $0.kind) }, uniquingKeysWith: { a, _ in a })
        if let tree = desk.paths {
            let query = search.trimmingCharacters(in: .whitespaces)
            if query.isEmpty {
                ForEach(tree.rows(open: open)) { row in
                    FileRow(name: row.name, depth: row.depth, folder: row.isFolder ? open.contains(row.path) : nil,
                            kind: row.isFolder ? nil : changed[row.path], holdsChanges: row.isFolder && changed.keys.contains { $0.hasPrefix(row.path + "/") },
                            selected: !row.isFolder && at == row.path) {
                        if row.isFolder { if open.contains(row.path) { open.remove(row.path) } else { open.insert(row.path) } } else { show(row.path) }
                    }
                    .contextMenu { FileActions(path: row.path, root: desk.root, windowID: windowID, model: model) }
                }
                if tree.count == 0 { note("No files yet.") }
            } else {
                let found = FileIndex.matching(query, in: Array(desk.listed), limit: 60).map { String($0.insert.dropFirst()) }
                ForEach(found.map { Found(path: $0) }) { found in
                    let path = found.path
                    FileRow(name: (path as NSString).lastPathComponent, detail: (path as NSString).deletingLastPathComponent, depth: 0, folder: nil,
                            kind: changed[path], holdsChanges: false, selected: at == path) { show(path) }
                        .contextMenu { FileActions(path: path, root: desk.root, windowID: windowID, model: model) }
                }
                if found.isEmpty { note("No file by that name.") }
            }
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 20)
        }
    }

    private struct Found: Identifiable { let path: String; var id: String { "found " + path } }

    private func show(_ path: String) { model.showReview(path, whole: true, in: windowID, desk: desk) }
    private func note(_ text: String) -> some View { Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).padding(.vertical, 6) }
}

private struct FileRow: View {
    let name: String
    var detail = ""
    let depth: Int
    /// Open or closed, for a folder; nil for a file.
    let folder: Bool?
    let kind: ChangedFile.Kind?
    let holdsChanges: Bool
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.look(Look.faint))
                    .rotationEffect(.degrees(folder == true ? 90 : 0)).opacity(folder == nil ? 0 : 1).frame(width: 10)
                Image(systemName: folder == nil ? "doc" : "folder").font(.system(size: 11)).foregroundStyle(.look(Look.muted)).frame(width: 15)
                Text(name).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if !detail.isEmpty { Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.head) }
                Spacer(minLength: 4)
                if let kind { KindMark(kind: kind) } else if holdsChanges { KindMark(kind: .modified).opacity(0.6) }
            }
            .padding(.leading, CGFloat(depth) * 14)
            .padding(.horizontal, 6)
            .frame(height: Look.target)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .lookRow(selected: selected, hovering: hovering)
        .onHover { hovering = $0 }
        .accessibilityLabel(name + (folder == nil ? "" : folder! ? ", folder, open" : ", folder"))
    }
}
