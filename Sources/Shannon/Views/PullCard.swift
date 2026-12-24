import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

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

// MARK: - The pull request

/// A pull request on GitHub: its name, what it waits for in one line, and the one next step. The rest (its page, its
/// link, its name and description) is behind the dots.
struct PullCard: View {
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
    @State private var reading = false

    private var chat: PanelChat { PanelChat(model: model, pane: pane) }
    private var canChange: Bool { desk.repository?.canPush != false }
    private var base: String { pr.base.isEmpty ? desk.repository?.defaultBranch ?? "main" : pr.base }
    private func show(_ url: URL) { model.panelGivesWay(in: windowID); model.showPage(in: windowID); model.atlast(windowID).open(url) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if title != nil || text != nil { editing } else { words }
            if pr.state != .closed || mine { now }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
        .onChange(of: pr.number) { title = nil; text = nil; reading = false }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pull request \(pr.number)")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 6) {
                Text(pr.title).font(Look.readingStrong).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                LookMenu("ellipsis", "More for this pull request") {
                    Button("Open on GitHub") { show(pr.url) }
                    Button("Copy Its Link") { copy(pr.url.absoluteString) }
                    if canChange { Divider(); Button("Change Its Name or Description…") { title = pr.title; text = pr.body } }
                    if canChange, pr.state == .open || pr.state == .draft, !pr.canMerge, pr.checks.failed == 0, mine { Divider(); Button("Look Again") { desk.refresh() } }
                }
                .padding(.vertical, -5).padding(.trailing, -6)
            }
            Text(verbatim: about).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(2)
            if !gist.isEmpty {
                Text(gist).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(reading ? nil : 3).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8).contentShape(.rect).onTapGesture { reading.toggle() }.help(reading ? "Show less" : "Show all of it")
            }
        }
    }

    /// "Pull request 4, into main".
    private var about: String {
        "Pull request \(pr.number), into \(base)" + (mine || pr.author.isEmpty ? "" : ", from \(pr.author)")
    }

    /// The description in a few lines: its lists with dots, no empty lines.
    private var gist: String {
        pr.body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("<!--") }
            .map { $0.hasPrefix("- ") || $0.hasPrefix("* ") ? "• " + $0.dropFirst(2) : String($0.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Changing its name

    @ViewBuilder private var editing: some View {
        WordsField(prompt: "Name", text: Binding { title ?? pr.title } set: { title = $0 }, takesKeyboard: true, submit: save)
        WordsField(prompt: "What changed and why", text: Binding { text ?? pr.body } set: { text = $0 }, lines: 3...14)
        HStack(spacing: 8) {
            Button("Save", action: save).buttonStyle(.look(.main)).disabled((title ?? pr.title).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel") { title = nil; text = nil }.buttonStyle(.look(.plain)).keyboardShortcut(.cancelAction)
        }
    }

    private func save() {
        desk.rename(pr, title: title ?? pr.title, body: text ?? pr.body)
        if desk.viewing?.number == pr.number, let title, !title.isEmpty { desk.viewing?.title = title; if let text { desk.viewing?.body = text } }
        title = nil
        text = nil
    }

    // MARK: Where it stands

    private enum Mark { case ring(VoiceRing.Mode), check, cross }

    /// What it waits for, in one line; then the button for it. One at a time: the first thing in the way.
    @ViewBuilder private var now: some View {
        if pr.state == .merged {
            line(.check, "It’s in \(base) now.")
            if mine, desk.working == nil, let local = desk.local, !local.onBase, !local.isCopy, !local.pastMerge {
                big("Go back to \(local.base)", help: "Its changes are in \(local.base) now: brings this project to it") { desk.backToBase() }
            }
        } else if pr.state == .closed {
            line(.cross, "It was closed without going into \(base).")
        } else if mine, let fix, desk.askedToFix == pr.number, chat.isWorking {
            line(.ring(.working), "\(chat.name) is \(fix.doing)")
        } else if let fix {
            line(.cross, fix.what, why: fix.why)
            if mine, chat.canAsk { big(fix.button) { desk.askedToFix = pr.number; chat.ask(fix.ask) } }
            else if canChange, pr.canMerge { merge(.plain) }
        } else if pr.checks.running > 0 {
            line(.ring(.background), "Tests are running")
            if canChange, pr.canMerge { merge(.plain) }
        } else if pr.state == .draft {
            line(pr.checks.passed > 0 ? .check : .ring(.quiet), pr.checks.passed > 0 ? "Tests pass. It’s still a draft." : "It’s still a draft.")
            if canChange { big("Say it’s ready") { desk.markReady(pr) } }
        } else if canChange, pr.canMerge {
            line(.check, [pr.checks.passed > 0 ? "Tests pass." : nil, pr.review == .approved ? "Someone said yes." : nil, "Nothing left to do."].compactMap { $0 }.joined(separator: " "))
            merge(.main)
        } else {
            line(.ring(.quiet), pr.review == .required ? "Waiting for someone to look at it" : pr.checks.passed > 0 ? "Tests pass." : "Waiting for GitHub")
            Button { show(pr.url) } label: { Text("Open on GitHub").frame(maxWidth: .infinity) }.buttonStyle(.look(.plain))
        }
    }

    private func line(_ mark: Mark, _ words: String, why: URL? = nil) -> some View {
        HStack(spacing: 10) {
            Group {
                switch mark {
                case .ring(let mode): VoiceRing(mode: mode)
                case .check: Image(systemName: "checkmark").font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.text))
                case .cross: Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.danger))
                }
            }
            .frame(width: 14, height: 14)
            Text(words).font(Look.body).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let why { LookLink("See why") { show(why) } }
        }
    }

    private func big(_ title: String, help: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).lineLimit(1).frame(maxWidth: .infinity) }.buttonStyle(.look(.main)).help(help).disabled(desk.working != nil)
    }

    private func merge(_ kind: LookButtonStyle.Kind) -> some View {
        Button(action: merge) { Text("Merge into \(base)").lineLimit(1).frame(maxWidth: .infinity) }.buttonStyle(.look(kind)).disabled(desk.working != nil)
            .help("Puts these changes in \(base), on GitHub")
    }

    private struct Fix { var what: String; var why: URL?; var button: String; var doing: String; var ask: String }

    /// What's in its way that the chat can take care of.
    private var fix: Fix? {
        let number = pr.number, url = pr.url.absoluteString
        if pr.checks.failed > 0 {
            return Fix(what: pr.checks.failed == 1 ? "Tests failed" : "\(pr.checks.failed) tests failed", why: pr.checks.firstFailure?.url ?? pr.url, button: "Ask \(chat.name) to fix it", doing: "fixing the tests",
                       ask: "The check “\(pr.checks.firstFailure?.name ?? "a check")” fails on pull request #\(number) (\(url)). Read its log with `gh pr checks \(number)` and `gh run view --log-failed`, fix the cause, and push.")
        }
        if pr.review == .changesRequested {
            return Fix(what: "Someone asked for changes", why: pr.url, button: "Ask \(chat.name) to make them", doing: "making the changes",
                       ask: "Pull request #\(number) (\(url)) has changes requested. Read the review comments with `gh pr view \(number) --comments`, make the changes, push, and tell me what you did.")
        }
        if pr.mergeState == "DIRTY" || pr.mergeState == "BEHIND" {
            let clash = pr.mergeState == "DIRTY"
            return Fix(what: clash ? "It clashes with what’s new in \(base)" : "\(base) has changed since", button: clash ? "Ask \(chat.name) to fix it" : "Ask \(chat.name) to catch up", doing: clash ? "fixing the clash" : "catching up with \(base)",
                       ask: "Pull request #\(number) is \(clash ? "in conflict with" : "behind") its base branch. Bring it up to date (merge or rebase as this repo does), resolve any conflicts, and push.")
        }
        return nil
    }

    private func merge() {
        let how = switch desk.repository?.method ?? .merge {
        case .squash: "Its changes go into \(base) as one."
        case .merge: "Its changes go into \(base) as they are."
        case .rebase: "Its changes go onto \(base) one by one."
        }
        let running = pr.checks.running + pr.checks.failed > 0 ? " Some of its tests haven’t passed." : ""
        Task {
            guard await Dialogs.shared.confirm("Merge “\(pr.title)”?", how + running + " This happens on GitHub, for everyone who works on it.", action: "Merge into \(base)", in: model.nsWindow(windowID)) else { return }
            desk.merge(pr)
        }
    }
}

// MARK: - Sending your changes

/// The panel's foot: your changes on their way to GitHub. Naming them, each step while they go, and why it stopped.
struct PanelFoot: View {
    let desk: ProjectDesk
    let chat: PanelChat
    /// Someone else's pull request is open above: only what's being done to it shows.
    var others = false

    var body: some View {
        if let content { sheet { content } }
    }

    private func sheet<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
    }

    private var content: AnyView? {
        if desk.working != nil { return AnyView(Steps(desk: desk)) }
        if others { return desk.problem.map { AnyView(ProblemNote(problem: $0, desk: desk, chat: chat, again: {})) } }
        guard let local = desk.local else { return nil }
        if local.slug == nil {
            return local.files.isEmpty ? nil : AnyView(Text("This project isn’t on GitHub. Its changes stay on this Mac.").font(Look.label).foregroundStyle(.look(Look.faint)).fixedSize(horizontal: false, vertical: true))
        }
        switch desk.github {
        case .looking, .notThere: return nil
        case .needsTool:
            return AnyView(setup("Send changes from here", "Shannon sends them with GitHub’s own tool, which isn’t on this Mac yet.",
                                 chat.canAsk ? ("Ask \(chat.name) to set it up", { chat.ask("Install the GitHub CLI (gh), with Homebrew if it's here, then tell me how to sign in.") })
                                     : ("Get it", { NSWorkspace.shared.open(URL(string: "https://cli.github.com")!) })))
        case .signedOut:
            return AnyView(setup("Sign in to GitHub", "To send your changes from here, and see what others sent.",
                                 chat.pane.map { pane in ("Sign in", { chat.model.layout.location(ofPane: pane).map { chat.model.panelGivesWay(in: $0.windowID) }; chat.model.runForClaude("gh auth login --web --git-protocol https", from: pane, takeKeyboard: true) }) }))
        case .ready, .failed:
            if let pr = desk.mine, pr.state == .open || pr.state == .draft {
                let more = local.unpushed > 0 || local.uncommitted.contains(where: desk.isTicked)
                if more { return AnyView(MoreForm(pr: pr, desk: desk, local: local, chat: chat)) }
            } else {
                // After a merge, a file you leave out isn't a reason to start another one.
                let unsent = desk.mine?.state == .merged ? local.pastMerge || local.uncommitted.contains(where: desk.isTicked) : !local.uncommitted.isEmpty || local.ahead > 0
                if unsent { return AnyView(NewForm(desk: desk, local: local, chat: chat)) }
            }
            return desk.problem.map { AnyView(ProblemNote(problem: $0, desk: desk, chat: chat, again: {})) }
        }
    }

    @ViewBuilder private func setup(_ title: String, _ text: String, _ action: (String, () -> Void)?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
            Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
        }
        if let action { Button(action: action.1) { Text(action.0).frame(maxWidth: .infinity) }.buttonStyle(.look(.main, height: 36)) }
    }
}

/// Each step on the way to GitHub: done, going, or still to come.
private struct Steps: View {
    let desk: ProjectDesk

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if desk.steps.isEmpty { row(desk.working ?? "", now: true, did: false) }
            ForEach(Array(desk.steps.enumerated()), id: \.offset) { index, step in
                row(step, now: index == desk.stepAt, did: index < desk.stepAt)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(desk.working ?? "")
    }

    private func row(_ words: String, now: Bool, did: Bool) -> some View {
        HStack(spacing: 10) {
            Group {
                if did { Image(systemName: "checkmark").font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.text)) }
                else { VoiceRing(mode: now ? .background : .quiet) }
            }
            .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(words).font(Look.body).foregroundStyle(.look(now || did ? Look.text : Look.faint))
                if now, let more = desk.stepSays { Text(more).font(Look.label).foregroundStyle(.look(Look.muted)) }
            }
        }
        .frame(minHeight: 24)
    }
}

/// The changes' name, and the button that makes them a pull request.
private struct NewForm: View {
    let desk: ProjectDesk
    let local: ProjectDesk.Local
    let chat: PanelChat
    @AppStorage("pullRequestsAsDraft") private var draft = false
    @State private var describing = false

    private var described: Bool { describing || desk.body != nil || local.template != nil }

    var body: some View {
        let title = desk.title ?? suggestion, going = going
        VStack(alignment: .leading, spacing: 10) {
            if let problem = desk.problem { ProblemNote(problem: problem, desk: desk, chat: chat) { send(title) } }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Name these changes").font(Look.label).foregroundStyle(.look(Look.faint))
                    Spacer(minLength: 0)
                    if desk.writing { VoiceRing(mode: .working).frame(width: 14, height: 14) }
                    else if described, desk.canWrite {
                        LookLink("Write it for me", font: Look.label) { desk.write(hint: title) }.help("Claude reads the changes and writes the name and the description. You can change both")
                    }
                }
                .frame(height: 16)
                WordsField(prompt: "Name", text: Binding { title } set: { desk.title = $0 })
            }
            if described {
                WordsField(prompt: "What changed and why", text: Binding { desk.body ?? local.template ?? "" } set: { desk.body = $0 }, lines: 3...10)
                Button { draft.toggle() } label: {
                    HStack(spacing: 8) { LookCheck(on: draft); Text("Send it as a draft").font(Look.body).foregroundStyle(.look(Look.muted)) }.frame(height: 24).contentShape(.rect)
                }
                .buttonStyle(.plain).help("Not ready for a look yet").accessibilityAddTraits(.isToggle).accessibilityValue(draft ? "on" : "off")
            }
            Button { send(title) } label: { Text("Create pull request").frame(maxWidth: .infinity) }
                .buttonStyle(.look(.main, height: 36))
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || going == 0)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(going == 0 ? "Tick a file to send it" : "\(going) file\(going == 1 ? "" : "s")" + (local.onBase || desk.mine?.state == .merged ? ", new branch" : ", from \(local.branch ?? "here")"))
                    .font(Look.label).foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if local.template == nil {
                    LookLink(described ? "Without a description" : "Add a description", font: Look.label) { describing = !described; if !describing { desk.body = nil } }.fixedSize()
                }
            }
            Cautions(local: local, chat: chat)
        }
        .disabled(desk.writing)
    }

    private func send(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        desk.ship(title: title, body: desk.body ?? local.template ?? "", draft: described && draft, message: title)
    }

    /// The files that go: those ticked, and those saved on this branch. A merged pull request's are there already.
    private var going: Int {
        let saved = desk.mine?.state == .merged && !local.pastMerge ? 0 : local.ahead > 0 ? max(1, local.files.count { !$0.uncommitted }) : 0
        return local.uncommitted.count(where: desk.isTicked) + saved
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

/// New changes, for a pull request that's there.
private struct MoreForm: View {
    let pr: PullRequest
    let desk: ProjectDesk
    let local: ProjectDesk.Local
    let chat: PanelChat

    var body: some View {
        let sending = local.uncommitted.filter(desk.isTicked), words = Shipping.message(for: sending)
        let go: @MainActor @Sendable () -> Void = {
            let said = desk.message.trimmingCharacters(in: .whitespacesAndNewlines)
            desk.ship(title: pr.title, body: pr.body, draft: false, message: said.isEmpty ? words : said)
        }
        if let problem = desk.problem { ProblemNote(problem: problem, desk: desk, chat: chat, again: go) }
        if !sending.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Name these changes").font(Look.label).foregroundStyle(.look(Look.faint))
                WordsField(prompt: words, text: Binding { desk.message } set: { desk.message = $0 }, submit: go)
            }
        }
        Button(action: go) { Text("Add to pull request \(pr.number)").frame(maxWidth: .infinity) }.buttonStyle(.look(.main, height: 36))
        Text(sending.isEmpty ? "GitHub doesn’t have your last \(local.unpushed == 1 ? "change" : "\(local.unpushed) changes") yet" : "\(sending.count) file\(sending.count == 1 ? "" : "s")").font(Look.label).foregroundStyle(.look(Look.faint))
        Cautions(local: local, chat: chat)
    }
}

/// What to know before pressing it.
private struct Cautions: View {
    let local: ProjectDesk.Local
    let chat: PanelChat
    var body: some View {
        if let file = local.committedSecrets.first {
            line("\(file.name) may hold a password, and is saved on this branch: it would go to GitHub too.", Look.needsYou)
        }
        if chat.isWorking { line("\(chat.name) is still working here. What’s there so far is sent.", Look.muted) }
    }
    private func line(_ text: String, _ color: NSColor) -> some View {
        Text(text).font(Look.label).foregroundStyle(.look(color)).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ProblemNote: View {
    let problem: ProjectDesk.Problem
    let desk: ProjectDesk
    let chat: PanelChat
    let again: @MainActor @Sendable () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.danger)).frame(width: 14)
                Text(problem.title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                LookLink("Hide", font: Look.label) { desk.problem = nil }
            }
            if !problem.text.isEmpty {
                Text(problem.text).font(Look.label).foregroundStyle(.look(Look.muted)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 24)
            }
            if problem.getsNewer {
                Button { desk.getNewer(then: again) } label: { Text("Get them and send mine").frame(maxWidth: .infinity) }.buttonStyle(.look(.main))
            } else if let ask = problem.ask, chat.canAsk {
                Button { chat.ask(ask); desk.problem = nil } label: { Text("Ask \(chat.name) to fix it").frame(maxWidth: .infinity) }.buttonStyle(.look(.main))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A name or a description: grows with what's in it.
private struct WordsField: View {
    let prompt: String
    @Binding var text: String
    var lines: ClosedRange<Int> = 1...4
    /// Asked for by a click: the keyboard goes in it.
    var takesKeyboard = false
    var submit: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        LookWords(prompt, text: $text, lines: lines)
            .font(Look.body)
            .focused($focused)
            .onAppear { if takesKeyboard { DispatchQueue.main.async { focused = true } } }
            .onSubmit(submit)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(minHeight: 36)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.field)))
            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(focused ? Look.text : Look.fieldEdge), lineWidth: focused ? 1.5 : 1))
            .contentShape(.rect)
            .onTapGesture { focused = true }
            .accessibilityLabel(prompt)
    }
}

// MARK: - Waiting for a look

/// Someone else's, in the list: its name, who sent it, and how its tests went.
struct PullRequestRow: View {
    let pr: PullRequest
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(pr.title).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Text(detail).font(Look.label).foregroundStyle(.look(Look.faint)).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(.look(Look.muted))
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .background(.look(hovering ? Look.raised : Look.card))
        .onHover { hovering = $0 }
        .help("See what pull request \(pr.number) changes")
        .contextMenu {
            Button("Copy Its Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
            }
        }
    }

    /// "Bo, tests pass".
    private var detail: String {
        if pr.state == .merged {
            return [pr.author.isEmpty ? "Pull request \(pr.number)" : pr.author, pr.mergedAt.map { "merged " + $0.formatted(.relative(presentation: .named)) } ?? "merged"].joined(separator: ", ")
        }
        let tests = pr.checks.failed > 0 ? "tests failed" : pr.checks.running > 0 ? "tests are running" : pr.checks.passed > 0 ? "tests pass" : nil
        let review = pr.review == .approved ? "someone said yes" : pr.review == .changesRequested ? "changes asked for" : pr.state == .draft ? "a draft" : nil
        return [pr.author.isEmpty ? "Pull request \(pr.number)" : pr.author, tests, review].compactMap { $0 }.joined(separator: ", ")
    }
}
