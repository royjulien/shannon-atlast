import Foundation
import ShannonCore

/// The GitHub pull requests of the project a chat works in, for the right panel: the one for the branch the
/// chat is on, and the repository's open ones. Read with GitHub's own command-line tool (`gh`), signed in as
/// you, in the project's folder; nothing is changed on GitHub from here.
@MainActor @Observable
final class PullRequestDesk {
    static let shared = PullRequestDesk()

    enum Phase: Equatable {
        /// Not looked at yet, or being read for the first time.
        case looking
        case notGit
        case notGitHub
        /// GitHub's tool isn't on this Mac.
        case needsTool
        case signedOut
        case ready
        /// It answered with nothing usable (offline, GitHub down).
        case failed
    }

    struct Repo: Equatable {
        var phase: Phase = .looking
        /// The repository's top folder.
        var root: String?
        /// "owner/repo".
        var slug: String?
        var branch: String?
        var defaultBranch: String?
        /// The branch is on GitHub (pushed), so a pull request can be opened for it.
        var pushed = false
        /// The pull request for this branch, if there is one.
        var mine: PullRequest?
        var open: [PullRequest] = []
        var readAt: Date?
        var reading = false
    }

    /// By the folder the chat is in.
    private(set) var byFolder: [String: Repo] = [:]

    func repo(for folder: String) -> Repo { byFolder[folder] ?? Repo() }

    /// Reads it again unless it was read in the last `fresh` seconds (0: now).
    func refresh(_ folder: String, fresh: TimeInterval = 20) {
        var repo = byFolder[folder] ?? Repo()
        guard !repo.reading else { return }
        if let at = repo.readAt, Date.now.timeIntervalSince(at) < fresh { return }
        repo.reading = true
        byFolder[folder] = repo
        Task.detached(priority: .utility) {
            let read = Self.read(folder)
            await MainActor.run {
                var done = read
                done.readAt = .now
                done.reading = false
                // A blip (offline for a moment) keeps what was shown.
                if done.phase == .failed, let before = self.byFolder[folder], before.phase == .ready {
                    done = before
                    done.reading = false
                    done.readAt = .now
                }
                self.byFolder[folder] = done
            }
        }
    }

    // MARK: - Reading (off the main thread)

    nonisolated private static let environment: [String: String] = {
        let env = ProcessInfo.processInfo.environment
        var out: [String: String] = ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                                     "GH_PROMPT_DISABLED": "1", "NO_COLOR": "1", "GH_NO_UPDATE_NOTIFIER": "1"]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "GH_CONFIG_DIR", "GH_HOST", "XDG_CONFIG_HOME", "SSH_AUTH_SOCK"] { out[key] = env[key] }
        return out
    }()

    nonisolated private static func git(_ args: [String], in folder: String) -> String? {
        guard let git = Shell.which("git") else { return nil }
        return Shell.run(git, ["-C", folder] + args, timeout: 5, environment: environment)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func read(_ folder: String) -> Repo {
        var repo = Repo()
        guard let root = git(["rev-parse", "--show-toplevel"], in: folder), !root.isEmpty else { repo.phase = .notGit; return repo }
        repo.root = root
        let remote = git(["remote", "get-url", "origin"], in: root)
            ?? git(["remote"], in: root)?.split(separator: "\n").first.flatMap { git(["remote", "get-url", String($0)], in: root) }
        guard let slug = remote.flatMap(PullRequest.repo(fromRemote:)) else { repo.phase = .notGitHub; return repo }
        repo.slug = slug
        repo.branch = git(["rev-parse", "--abbrev-ref", "HEAD"], in: root).flatMap { $0 == "HEAD" ? nil : $0 }
        repo.defaultBranch = git(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"], in: root)
            .map { $0.hasPrefix("origin/") ? String($0.dropFirst(7)) : $0 }
        repo.pushed = git(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"], in: root) != nil
        guard let gh = Shell.which("gh") else { repo.phase = .needsTool; return repo }
        guard Shell.run(gh, ["auth", "status", "--hostname", "github.com"], timeout: 8, environment: environment) != nil else {
            repo.phase = .signedOut
            return repo
        }
        guard let list = Shell.run(gh, ["pr", "list", "--repo", slug, "--state", "open", "--limit", "30",
                                        "--json", PullRequest.listFields], timeout: 20, in: root, environment: environment) else {
            repo.phase = .failed
            return repo
        }
        repo.open = PullRequest.parse(list: Data(list.utf8))
        if let branch = repo.branch, branch != repo.defaultBranch {
            // Its own, open or not (merged, closed): `gh pr view` finds it by the branch.
            if let one = Shell.run(gh, ["pr", "view", branch, "--repo", slug, "--json", PullRequest.viewFields],
                                   timeout: 15, in: root, environment: environment) {
                repo.mine = PullRequest.parse(one: Data(one.utf8))
            }
            // From a fork, GitHub knows it by "owner:branch": the open list has it by its branch.
            if repo.mine == nil { repo.mine = repo.open.first { $0.branch == branch } }
        }
        repo.phase = .ready
        return repo
    }
}
