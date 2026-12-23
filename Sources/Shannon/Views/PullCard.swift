import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// The top of the project's panel: your changes on their way to a pull request, or the one they're in.
struct PullCard: View {
    let desk: ProjectDesk
    let windowID: UUID
    let model: AppModel
    let pane: UUID?

    var body: some View {
        if let local = desk.local {
            VStack(alignment: .leading, spacing: 10) {
                if local.slug == nil {
                    Text("This project isn’t on GitHub. Its changes stay on this Mac.").font(Look.body).foregroundStyle(.look(Look.muted))
                } else {
                    switch desk.github {
                    case .needsTool:
                        setup("Pull requests from here", "Shannon makes them with GitHub’s own tool, which isn’t on this Mac yet.",
                              chat.canAsk ? ("Ask \(chat.name) to Set It Up", { chat.ask("Install the GitHub CLI (gh), with Homebrew if it's here, then tell me how to sign in.") })
                                : ("Get It…", { open(URL(string: "https://cli.github.com")!) }))
                    case .signedOut:
                        setup("Sign in to GitHub", "GitHub’s tool is here but not signed in. Signing in happens on GitHub’s page.",
                              pane.map { pane in ("Sign In…", { model.runForClaude("gh auth login --web --git-protocol https", from: pane, takeKeyboard: true) }) })
                    case .notThere: EmptyView()
                    case .looking: Text("Asking GitHub…").font(Look.body).foregroundStyle(.look(Look.muted))
                    case .ready, .failed:
                        if desk.github == .failed { Text("GitHub didn’t answer. Shannon tries again in a minute.").font(Look.label).foregroundStyle(.look(Look.muted)) }
                        pull(local)
                    }
                }
            }
        }
    }

    private var chat: PanelChat { PanelChat(model: model, pane: pane) }

    @ViewBuilder private func pull(_ local: ProjectDesk.Local) -> some View {
        // After a merge, a file you leave out isn't a reason to start another one.
        let unsent = desk.mine?.state == .merged ? local.pastMerge || local.uncommitted.contains(where: desk.isTicked) : !local.uncommitted.isEmpty || local.ahead > 0
        if let pr = desk.mine, pr.state == .open || pr.state == .draft {
            OpenPullCard(pr: pr, mine: true, desk: desk, windowID: windowID, model: model, pane: pane)
        } else {
            if let pr = desk.mine {
                Card {
                    StateLine(pr: pr) { open(pr.url) }
                    Text(pr.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
                    if pr.state == .merged, desk.working == nil, !unsent {
                        Button { desk.backToBase() } label: { Text("Go Back to \(local.base)").frame(maxWidth: .infinity) }
                            .buttonStyle(.look(.main)).help("Its changes are in \(local.base) now: brings this project to it")
                    }
                    if !unsent { Progress(desk: desk, chat: chat) {} }
                }
            }
            if unsent { NewPullCard(desk: desk, local: local, chat: chat) }
            else if desk.mine == nil, let problem = desk.problem { Card { ProblemNote(problem: problem, desk: desk, chat: chat, again: {}) } }
        }
    }

    private func open(_ url: URL) { model.showPage(in: windowID); model.atlast(windowID).open(url) }

    private func setup(_ title: String, _ text: String, _ action: (String, () -> Void)?) -> some View {
        Card {
            Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
            Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            if let action { Button(action.0, action: action.1).buttonStyle(.look(.main)) }
        }
    }
}

/// The chat on screen, for what the panel asks of it.
@MainActor
struct PanelChat {
    let model: AppModel
    let pane: UUID?

    var agent: AgentSnapshot? { pane.flatMap { model.agents[$0] } }
    var canAsk: Bool { agent != nil }
    var name: String { agent?.ai?.name ?? "Claude" }
    var isWorking: Bool { agent?.status == .busy }
    var title: String? {
        guard let title = agent?.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
              !["claude", "claude code", "new session", "codex", "gemini", "grok"].contains(title.lowercased()) else { return nil }
        return title
    }
    func ask(_ text: String) {
        guard let pane else { return }
        model.send(text, toPane: pane, pressReturn: true)
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
    }
}

// MARK: - A new one

private struct NewPullCard: View {
    let desk: ProjectDesk
    let local: ProjectDesk.Local
    let chat: PanelChat
    @AppStorage("pullRequestsAsDraft") private var draft = false

    var body: some View {
        let title = desk.title ?? suggestion, sending = local.uncommitted.filter(desk.isTicked)
        Card {
            HStack(spacing: 6) {
                Text("New pull request").font(Look.labelStrong).foregroundStyle(.look(Look.muted))
                Spacer(minLength: 4)
                if desk.writing { ProgressView().controlSize(.mini).frame(height: Look.target) }
                else if desk.canWrite {
                    Button { desk.write(hint: title) } label: {
                        Label("Write It for Me", systemImage: "sparkles").font(Look.label).foregroundStyle(.look(Look.muted)).frame(height: Look.target).contentShape(.rect)
                    }
                    .buttonStyle(.pointer).help("Claude reads the changes and writes the name and description. You can change both")
                }
            }
            .frame(height: 18)
            WordsField(prompt: "Name", text: Binding { title } set: { desk.title = $0 }, strong: true)
            WordsField(prompt: "Description (optional)", text: Binding { desk.body ?? local.template ?? "" } set: { desk.body = $0 }, lines: 2...10)
            Progress(desk: desk, chat: chat) { send(title) } button: {
                Button { send(title) } label: { Text("Create Pull Request").frame(maxWidth: .infinity) }
                    .buttonStyle(.look(.main, height: 32))
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (sending.isEmpty && commits == 0))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(what(sending)).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Toggle("Draft", isOn: $draft).toggleStyle(.checkbox).font(Look.label).foregroundStyle(.look(Look.muted)).help("Not ready to be reviewed yet")
                }
                Cautions(local: local, chat: chat)
            }
        }
        .disabled(desk.writing)
    }

    private func send(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        desk.ship(title: title, body: desk.body ?? local.template ?? "", draft: draft, message: title)
    }

    /// Those of a merged pull request are in the base branch already.
    private var commits: Int { desk.mine?.state == .merged && !local.pastMerge ? 0 : local.ahead }

    /// "3 files on a new branch, into main".
    private func what(_ sending: [ChangedFile]) -> String {
        var parts: [String] = []
        if !sending.isEmpty { parts.append("\(sending.count) file\(sending.count == 1 ? "" : "s")") }
        if commits > 0 { parts.append("\(commits) commit\(commits == 1 ? "" : "s")") }
        if parts.isEmpty { return "Tick a file below to send it" }
        return parts.joined(separator: " and ") + (local.onBase || desk.mine?.state == .merged ? " on a new branch" : "") + ", into \(desk.repository?.defaultBranch ?? local.base)"
    }

    /// What the work is called already: its only commit, the chat, or the branch.
    private var suggestion: String {
        if local.commits.count == 1, desk.mine?.state != .merged { return local.commits[0] }
        if let title = chat.title { return title }
        if desk.mine?.state != .merged {
            if let last = local.commits.first { return last }
            if !local.onBase, let branch = local.branch { return Shipping.title(fromBranch: branch) }
        }
        return Shipping.message(for: local.uncommitted.filter(desk.isTicked))
    }
}

/// What to know before pressing it.
private struct Cautions: View {
    let local: ProjectDesk.Local
    let chat: PanelChat
    var body: some View {
        if let file = local.committedSecrets.first {
            line("\(file.name) may hold passwords or keys, and is in a commit: it would go to GitHub with it.")
        }
        if chat.isWorking { line("\(chat.name) is still working here: what’s there so far is sent.") }
    }
    private func line(_ text: String) -> some View {
        Text(text).font(Look.label).foregroundStyle(.look(Look.needsYou)).fixedSize(horizontal: false, vertical: true)
    }
}

/// The button, or what it's doing, or why it stopped.
private struct Progress<Buttons: View>: View {
    let desk: ProjectDesk
    let chat: PanelChat
    let again: @MainActor @Sendable () -> Void
    @ViewBuilder var button: Buttons

    init(desk: ProjectDesk, chat: PanelChat, again: @escaping @MainActor @Sendable () -> Void, @ViewBuilder button: () -> Buttons = { EmptyView() }) {
        self.desk = desk; self.chat = chat; self.again = again; self.button = button()
    }

    var body: some View {
        if let working = desk.working {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(working).font(Look.bodyOn).foregroundStyle(.look(Look.text))
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        } else {
            if let problem = desk.problem { ProblemNote(problem: problem, desk: desk, chat: chat, again: again) }
            button
        }
    }
}

private struct ProblemNote: View {
    let problem: ProjectDesk.Problem
    let desk: ProjectDesk
    let chat: PanelChat
    let again: @MainActor @Sendable () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.look(Look.needsYou))
                Text(problem.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { desk.problem = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .medium)).foregroundStyle(.look(Look.muted)).frame(width: 20, height: 20).contentShape(.rect) }
                    .buttonStyle(.pointer).accessibilityLabel("Hide this")
            }
            if !problem.text.isEmpty {
                Text(problem.text).font(Look.label).foregroundStyle(.look(Look.muted)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if problem.getsNewer {
                Button("Get Them and Push") { desk.getNewer(then: again) }.buttonStyle(.look(.main))
            } else if let ask = problem.ask, chat.canAsk {
                Button("Ask \(chat.name) to Fix It") { chat.ask(ask); desk.problem = nil }.buttonStyle(.look(.main))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.needsYou).opacity(0.10)))
    }
}

/// A name or a description: grows with what's in it.
private struct WordsField: View {
    let prompt: String
    @Binding var text: String
    var strong = false
    var lines: ClosedRange<Int> = 1...4
    /// Asked for by a click: the keyboard goes in it.
    var takesKeyboard = false
    var submit: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(strong ? Look.bodyStrong : Look.body)
            .foregroundStyle(.look(Look.text))
            .lineLimit(lines)
            .focused($focused)
            .onAppear { if takesKeyboard { DispatchQueue.main.async { focused = true } } }
            .onSubmit(submit)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.field)))
            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(focused ? Look.done : Look.fieldEdge)))
            .accessibilityLabel(prompt)
    }
}

// MARK: - One that's there

/// A pull request on GitHub: its name and description to change, its checks, and what it needs next.
struct OpenPullCard: View {
    let pr: PullRequest
    /// The one of the branch you're on.
    let mine: Bool
    let desk: ProjectDesk
    let windowID: UUID
    let model: AppModel
    let pane: UUID?
    /// What you're changing them to; nil when you're not.
    @State private var title: String?
    @State private var text: String?

    var body: some View {
        Card {
            StateLine(pr: pr, author: mine ? nil : pr.author, open: openIt)
            words
            if pr.state == .open || pr.state == .draft { ChecksLine(checks: pr.checks, open: show) }
            if mine, let local = desk.local, local.unpushed > 0 || local.uncommitted.contains(where: desk.isTicked) { send(local) } else {
                Progress(desk: desk, chat: chat, again: {}) { actions }
            }
        }
        .onChange(of: pr.number) { title = nil; text = nil }
    }

    private var chat: PanelChat { PanelChat(model: model, pane: pane) }
    private var canChange: Bool { desk.repository?.canPush != false }
    private func show(_ url: URL) { model.showPage(in: windowID); model.atlast(windowID).open(url) }
    private func openIt() { show(pr.url) }

    // MARK: Its name

    @ViewBuilder private var words: some View {
        if title != nil || text != nil {
            WordsField(prompt: "Name", text: Binding { title ?? pr.title } set: { title = $0 }, strong: true, takesKeyboard: true, submit: save)
            WordsField(prompt: "Description", text: Binding { text ?? pr.body } set: { text = $0 }, lines: 3...14)
            HStack(spacing: 8) {
                Button("Save", action: save).buttonStyle(.look(.main)).disabled((title ?? pr.title).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel") { title = nil; text = nil }.buttonStyle(.look(.plain)).keyboardShortcut(.cancelAction)
            }
        } else {
            Button { if canChange { title = pr.title } } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(pr.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).multilineTextAlignment(.leading)
                    if !pr.body.isEmpty { Text(gist).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(4).multilineTextAlignment(.leading) }
                    if canChange { Label(pr.body.isEmpty ? "Rename or describe it" : "Edit", systemImage: "pencil").font(Look.label).foregroundStyle(.look(Look.muted)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .disabled(!canChange)
            .help(canChange ? "Change its name or description" : pr.title)
        }
    }

    /// The description in a few lines: its lists with dots, no empty lines.
    private var gist: String {
        pr.body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("<!--") }
            .map { $0.hasPrefix("- ") || $0.hasPrefix("* ") ? "• " + $0.dropFirst(2) : String($0.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
    }

    private func save() {
        desk.rename(pr, title: title ?? pr.title, body: text ?? pr.body)
        if desk.viewing?.number == pr.number, let title, !title.isEmpty { desk.viewing?.title = title; if let text { desk.viewing?.body = text } }
        title = nil
        text = nil
    }

    // MARK: What's new here

    @ViewBuilder private func send(_ local: ProjectDesk.Local) -> some View {
        let sending = local.uncommitted.filter(desk.isTicked)
        let words = Shipping.message(for: sending)
        let go: @MainActor @Sendable () -> Void = {
            let said = desk.message.trimmingCharacters(in: .whitespacesAndNewlines)
            desk.ship(title: pr.title, body: pr.body, draft: false, message: said.isEmpty ? words : said)
        }
        if !sending.isEmpty, desk.working == nil {
            WordsField(prompt: words, text: Binding { desk.message } set: { desk.message = $0 }, submit: go)
        }
        Progress(desk: desk, chat: chat, again: go) {
            Button(action: go) {
                Text(sending.isEmpty ? "Push \(local.unpushed) Commit\(local.unpushed == 1 ? "" : "s")" : "Push \(sending.count) Change\(sending.count == 1 ? "" : "s")")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.look(.main, height: 32))
            .help("Adds them to this pull request")
            Cautions(local: local, chat: chat)
        }
    }

    // MARK: What it needs

    @ViewBuilder private var actions: some View {
        let fix = fix, other = (mine && fix != nil && chat.canAsk) || (canChange && (pr.canMerge && pr.checks.failed == 0 || pr.state == .draft))
        HStack(spacing: 8) {
            if mine, let fix, chat.canAsk {
                Button(fix.0) { chat.ask(fix.1) }.buttonStyle(.look(.main))
            } else if canChange, pr.canMerge {
                // A check that fails is a reason to look first.
                Button("Merge…", action: merge).buttonStyle(.look(pr.checks.failed > 0 ? .plain : .main)).help("Takes it into \(pr.base.isEmpty ? "its base branch" : pr.base) on GitHub")
            } else if canChange, pr.state == .draft {
                Button("Ready for Review") { desk.markReady(pr) }.buttonStyle(.look(.main))
            }
            // The next step when there's none here: a review happens on its page.
            Button("Open on GitHub", action: openIt).buttonStyle(.look(other ? .plain : .main))
        }
    }

    private var fix: (String, String)? {
        if pr.checks.failed > 0 {
            ("Ask \(chat.name) to Fix", "The check “\(pr.checks.firstFailure?.name ?? "a check")” fails on pull request #\(pr.number) (\(pr.url.absoluteString)). Read its log with `gh pr checks \(pr.number)` and `gh run view --log-failed`, fix the cause, and push.")
        } else if pr.review == .changesRequested {
            ("Ask \(chat.name) to Address", "Pull request #\(pr.number) (\(pr.url.absoluteString)) has changes requested. Read the review comments with `gh pr view \(pr.number) --comments`, make the changes, push, and tell me what you did.")
        } else if pr.mergeState == "BEHIND" || pr.mergeState == "DIRTY" {
            ("Ask \(chat.name) to Update", "Pull request #\(pr.number) is \(pr.mergeState == "DIRTY" ? "in conflict with" : "behind") its base branch. Bring it up to date (merge or rebase as this repo does), resolve any conflicts, and push.")
        } else { nil }
    }

    private func merge() {
        let base = pr.base.isEmpty ? "its base branch" : pr.base
        let how = switch desk.repository?.method ?? .merge {
        case .squash: "Its commits become one on \(base)."
        case .merge: "Its commits go into \(base) as they are."
        case .rebase: "Its commits go onto \(base) one by one."
        }
        let running = pr.checks.running + pr.checks.failed > 0 ? " Some of its checks haven’t passed." : ""
        Task {
            guard await Dialogs.shared.confirm("Merge “\(pr.title)”?", how + running + " This happens on GitHub, for everyone who uses the repository.", action: "Merge", in: model.nsWindow(windowID)) else { return }
            desk.merge(pr)
        }
    }
}

/// "#12 · Open · Approved", and its page.
private struct StateLine: View {
    let pr: PullRequest
    var author: String?
    let open: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            StateDot(state: pr.state)
            Text(verbatim: "#\(pr.number) · " + (author.map { $0.isEmpty ? "" : $0 + " · " } ?? "") + Self.summary(pr)).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            LookIcon("arrow.up.right", "Open on GitHub, beside the chat", size: 11, box: 22, action: open)
            LookIcon("link", "Copy its link", size: 11, box: 22) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
            }
        }
    }

    static func summary(_ pr: PullRequest) -> String {
        let state = switch pr.state { case .open: "Open"; case .draft: "Draft"; case .merged: "Merged"; case .closed: "Closed" }
        var parts = [state]
        if pr.state == .open || pr.state == .draft {
            switch pr.review {
            case .approved: parts.append("Approved")
            case .changesRequested: parts.append("Changes requested")
            case .required: parts.append("Review required")
            case .none: break
            }
            if pr.mergeState == "DIRTY" { parts.append("Conflicts") } else if pr.mergeState == "BEHIND" { parts.append("Behind its base") }
        }
        return parts.joined(separator: " · ")
    }
}

/// Open, draft, merged or closed, as GitHub colours them.
private struct StateDot: View {
    let state: PullRequest.State
    var body: some View {
        Image(systemName: state == .merged ? "arrow.triangle.merge" : state == .closed ? "xmark.circle" : "arrow.triangle.pull")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .accessibilityLabel(String(describing: state))
    }
    private var color: Color {
        switch state {
        case .open: Color(nsColor: .systemGreen)
        case .draft: .look(Look.muted)
        case .merged: Color(nsColor: .systemPurple)
        case .closed: .look(Look.danger)
        }
    }
}

/// The checks on its last commit: how many failed (the first one opens its log), are running, passed.
private struct ChecksLine: View {
    let checks: PullRequest.Checks
    let open: (URL) -> Void

    var body: some View {
        if checks.total > 0 {
            VStack(alignment: .leading, spacing: 4) {
                if checks.failed > 0 {
                    Button {
                        if let url = checks.firstFailure?.url { open(url) }
                    } label: {
                        Label(checks.failed == 1 ? "\(checks.firstFailure?.name ?? "A check") failed" : "\(checks.failed) checks failed, \(checks.firstFailure?.name ?? "") first",
                              systemImage: "xmark.circle.fill")
                            .foregroundStyle(.look(Look.danger))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pointer)
                    .disabled(checks.firstFailure?.url == nil)
                    .help("Open its log")
                }
                if checks.running > 0 {
                    Label("\(checks.running) check\(checks.running == 1 ? "" : "s") running", systemImage: "clock.fill").foregroundStyle(.look(Look.needsYou))
                }
                if checks.passed > 0 {
                    Label("\(checks.passed) check\(checks.passed == 1 ? "" : "s") passed", systemImage: "checkmark.circle.fill").foregroundStyle(Color(nsColor: .systemGreen))
                }
            }
            .font(Look.label)
        }
    }
}

struct PullRequestRow: View {
    let pr: PullRequest
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 8) {
                StateDot(state: pr.state).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pr.title).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
                }
                Spacer(minLength: 4)
                checkMark.padding(.top, 2)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .lookRow(selected: false, hovering: hovering)
        .onHover { hovering = $0 }
        .help("See what #\(String(pr.number)) changes")
        .contextMenu {
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
            }
        }
    }

    private var detail: String {
        var parts = ["#\(pr.number)", pr.author]
        if let at = pr.updatedAt { parts.append(at.formatted(.relative(presentation: .named, unitsStyle: .narrow))) }
        if pr.review == .approved { parts.append("Approved") } else if pr.review == .changesRequested { parts.append("Changes requested") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private var checkMark: some View {
        let c = pr.checks
        if c.failed > 0 { Image(systemName: "xmark.circle.fill").foregroundStyle(.look(Look.danger)).help("\(c.failed) checks failed") }
        else if c.running > 0 { Image(systemName: "clock.fill").foregroundStyle(.look(Look.needsYou)).help("\(c.running) checks running") }
        else if c.passed > 0 { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(nsColor: .systemGreen)).help("Checks passed") }
    }
}
