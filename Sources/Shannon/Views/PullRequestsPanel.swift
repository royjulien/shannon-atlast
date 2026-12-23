import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// The right panel's pull requests, for the project the chat on screen works in: the one for its branch at
/// the top (its checks, its review, and Claude to fix what fails), then the repository's open ones. Each
/// opens in the browser beside the chat.
struct PullRequestsPanel: View {
    let windowID: UUID
    let model: AppModel
    private var desk: PullRequestDesk { .shared }

    var body: some View {
        let tab = model.window(windowID)?.activeTab
        let folder = tab.flatMap(model.currentDirectory(of:))
        let pane = tab?.focusedPaneID
        Group {
            if let folder {
                let repo = desk.repo(for: folder)
                content(repo, folder: folder, pane: pane)
                    .task(id: folder) {
                        // Read now, then every minute while the panel shows it.
                        while !Task.isCancelled {
                            desk.refresh(folder)
                            try? await Task.sleep(for: .seconds(60))
                        }
                    }
                    // A turn that ended may have pushed, opened a pull request or fixed a check.
                    .onChange(of: pane.flatMap { model.agents[$0]?.status }) { _, now in
                        if now == .idle { desk.refresh(folder, fresh: 0) }
                    }
            } else {
                PanelEmpty(symbol: "arrow.triangle.pull", title: "Pull requests",
                           text: "Open a chat in a project on GitHub to see its pull requests here.")
            }
        }
    }

    @ViewBuilder
    private func content(_ repo: PullRequestDesk.Repo, folder: String, pane: UUID?) -> some View {
        switch repo.phase {
        case .looking:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .notGit:
            PanelEmpty(symbol: "arrow.triangle.pull", title: "Not a git project",
                       text: "This chat’s folder isn’t in a git repository, so it has no pull requests.")
        case .notGitHub:
            PanelEmpty(symbol: "arrow.triangle.pull", title: "Not on GitHub",
                       text: "This project’s repository isn’t on GitHub.")
        case .needsTool:
            setup(title: "See pull requests here",
                  text: "Shannon reads them with GitHub’s own app, which isn’t on this Mac yet.",
                  action: claudeCanDo(pane) ? ("Ask Claude to set it up", { ask(pane, "Install the GitHub CLI (gh), with Homebrew if it's here, then tell me how to sign in.") }) : nil)
        case .signedOut:
            setup(title: "Sign in to GitHub",
                  text: "GitHub’s app is here but not signed in. Signing in happens on GitHub’s page, in your browser.",
                  action: pane.map { pane in ("Sign In…", { model.runForClaude("gh auth login --web --git-protocol https", from: pane, takeKeyboard: true) }) })
        case .ready, .failed:
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(repo, folder: folder)
                    if repo.phase == .failed {
                        Text("GitHub didn’t answer. Shannon tries again in a minute.")
                            .font(Look.label).foregroundStyle(.look(Look.muted))
                    }
                    branchCard(repo, pane: pane)
                    openList(repo)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
        }
    }

    private func header(_ repo: PullRequestDesk.Repo, folder: String) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(repo.slug ?? "").font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle)
                if let branch = repo.branch {
                    Label(branch, systemImage: "arrow.triangle.branch").font(Look.label).foregroundStyle(.look(Look.muted))
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            if repo.reading { ProgressView().controlSize(.mini) }
            else { LookIcon("arrow.clockwise", "Check GitHub again", size: 12) { desk.refresh(folder, fresh: 0) } }
        }
    }

    // MARK: This branch

    @ViewBuilder
    private func branchCard(_ repo: PullRequestDesk.Repo, pane: UUID?) -> some View {
        if let pr = repo.mine {
            VStack(alignment: .leading, spacing: 8) {
                Button { open(pr.url) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        StateDot(state: pr.state)
                        Text("\(pr.title) ").font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                            + Text(verbatim: "#\(pr.number)").font(Look.body).foregroundStyle(.look(Look.muted))
                    }
                    .multilineTextAlignment(.leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .help("Open #" + String(pr.number) + " beside the chat")
                Text(Self.summary(pr)).font(Look.label).foregroundStyle(.look(Look.muted))
                if pr.state == .open || pr.state == .draft {
                    ChecksLine(checks: pr.checks) { url in open(url) }
                    actions(for: pr, pane: pane)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.look(Look.raised)))
        } else if let branch = repo.branch, branch != repo.defaultBranch, let slug = repo.slug {
            VStack(alignment: .leading, spacing: 8) {
                Text("No pull request for \(branch) yet").font(Look.bodyOn).foregroundStyle(.look(Look.text))
                HStack(spacing: 8) {
                    if repo.pushed, let url = URL(string: "https://github.com/\(slug)/compare/\(branch.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? branch)?expand=1") {
                        Button("Create on GitHub") { open(url) }.buttonStyle(.look(.plain))
                    }
                    if claudeCanDo(pane) {
                        Button(repo.pushed ? "Ask Claude" : "Ask Claude to open one") {
                            ask(pane, "Open a pull request for this branch (\(branch)) on GitHub: push it if it isn't, write a clear title and description from the changes, and give me its link.")
                        }
                        .buttonStyle(.look(repo.pushed ? .plain : .main))
                    }
                }
                if !repo.pushed { Text("This branch isn’t on GitHub yet.").font(Look.label).foregroundStyle(.look(Look.muted)) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.look(Look.raised)))
        }
    }

    @ViewBuilder
    private func actions(for pr: PullRequest, pane: UUID?) -> some View {
        let fix: (String, String)? = if pr.checks.failed > 0 {
            ("Ask Claude to Fix", "The check “\(pr.checks.firstFailure?.name ?? "a check")” fails on pull request #\(pr.number) (\(pr.url.absoluteString)). Read its log with `gh pr checks \(pr.number)` and `gh run view --log-failed`, fix the cause, and push.")
        } else if pr.review == .changesRequested {
            ("Ask Claude to Address", "Pull request #\(pr.number) (\(pr.url.absoluteString)) has changes requested. Read the review comments with `gh pr view \(pr.number) --comments`, make the changes, push, and tell me what you did.")
        } else if pr.mergeState == "BEHIND" || pr.mergeState == "DIRTY" {
            ("Ask Claude to Update", "Pull request #\(pr.number) is \(pr.mergeState == "DIRTY" ? "in conflict with" : "behind") its base branch. Bring it up to date (merge or rebase as this repo does), resolve any conflicts, and push.")
        } else { nil }
        HStack(spacing: 8) {
            if let fix, claudeCanDo(pane) {
                Button(fix.0) { ask(pane, fix.1) }.buttonStyle(.look(.main))
            }
            Button("Open") { open(pr.url) }.buttonStyle(.look(.plain))
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
            }
            .buttonStyle(.look(.plain))
        }
    }

    // MARK: Open pull requests

    @ViewBuilder
    private func openList(_ repo: PullRequestDesk.Repo) -> some View {
        let others = repo.open.filter { $0.number != repo.mine?.number }
        VStack(alignment: .leading, spacing: 2) {
            Text(others.isEmpty ? "No other open pull requests" : "Open pull requests · \(others.count)\(others.count == 30 ? "+" : "")")
                .font(Look.labelStrong).foregroundStyle(.look(Look.muted))
                .padding(.bottom, 4)
            ForEach(others) { pr in
                PullRequestRow(pr: pr) { open(pr.url) }
            }
        }
    }

    // MARK: Doing

    private func setup(title: String, text: String, action: (String, () -> Void)?) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.triangle.pull").font(.system(size: 20)).foregroundStyle(.look(Look.muted))
            Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
            Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.center)
            if let action { Button(action.0, action: action.1).buttonStyle(.look(.main)).padding(.top, 2) }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// An AI runs in the chat on screen, so it can be asked.
    private func claudeCanDo(_ pane: UUID?) -> Bool { pane.map { model.agents[$0] != nil } ?? false }

    private func ask(_ pane: UUID?, _ text: String) {
        guard let pane else { return }
        model.send(text, toPane: pane, pressReturn: true)
    }

    private func open(_ url: URL) {
        model.showPage(in: windowID)
        model.atlast(windowID).open(url)
    }

    /// "Open · Approved · 3 checks passed", "Merged", "Draft · Review required".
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
        if checks.total == 0 {
            Text("No checks").font(Look.label).foregroundStyle(.look(Look.muted))
        } else {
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
                    Label("\(checks.running) running", systemImage: "clock.fill").foregroundStyle(.look(Look.needsYou))
                }
                if checks.passed > 0 {
                    Label("\(checks.passed) passed", systemImage: "checkmark.circle.fill").foregroundStyle(Color(nsColor: .systemGreen))
                }
            }
            .font(Look.label)
        }
    }
}

private struct PullRequestRow: View {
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
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.look(Look.hover)).opacity(hovering ? 1 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help("Open #" + String(pr.number) + " beside the chat")
        .contextMenu {
            Button("Open") { open() }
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
