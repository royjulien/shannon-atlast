import Foundation

/// A GitHub pull request, as `gh pr list` / `gh pr view --json` give it.
public struct PullRequest: Equatable, Sendable, Identifiable {
    public enum State: String, Sendable { case open, draft, merged, closed }
    public enum Review: Sendable, Equatable { case approved, changesRequested, required, none }

    public var id: Int { number }
    public let number: Int
    public var title: String
    public let url: URL
    public let state: State
    public let author: String
    public let branch: String
    public let review: Review
    public let checks: Checks
    public let updatedAt: Date?
    /// When it went in.
    public var mergedAt: Date?
    /// GitHub's merge state (CLEAN, BLOCKED, BEHIND, DIRTY, UNSTABLE…), when asked for.
    public let mergeState: String?
    /// Its description, the branch it goes into and its last commit, when asked for.
    public var body = ""
    public var base = ""
    public var head = ""

    /// What the checks on its last commit came to.
    public struct Checks: Equatable, Sendable {
        public var passed = 0
        public var failed = 0
        public var running = 0
        /// The first failing one, by name, and where its log is.
        public var firstFailure: (name: String, url: URL?)?

        public var total: Int { passed + failed + running }

        public static func == (a: Checks, b: Checks) -> Bool {
            a.passed == b.passed && a.failed == b.failed && a.running == b.running && a.firstFailure?.name == b.firstFailure?.name
        }
    }

    /// The fields asked of `gh`, for these to be filled.
    public static let listFields = "number,title,url,state,isDraft,author,headRefName,reviewDecision,statusCheckRollup,updatedAt"
    public static let viewFields = listFields + ",mergeStateStatus,body,baseRefName,headRefOid"
    /// For those that went in: nothing about tests, which takes GitHub longer.
    public static let mergedFields = "number,title,url,state,author,headRefName,updatedAt,mergedAt"

    /// One pull request from `gh pr view --json`; nil if it isn't one.
    public static func parse(one data: Data) -> PullRequest? {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any]).flatMap(make)
    }

    /// The list from `gh pr list --json`.
    public static func parse(list data: Data) -> [PullRequest] {
        ((try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []).compactMap(make)
    }

    static func make(_ o: [String: Any]) -> PullRequest? {
        guard let number = o["number"] as? Int, let title = o["title"] as? String,
              let url = (o["url"] as? String).flatMap(URL.init(string:)) else { return nil }
        let raw = (o["state"] as? String ?? "OPEN").uppercased()
        let state: State = raw == "MERGED" ? .merged : raw == "CLOSED" ? .closed : (o["isDraft"] as? Bool == true ? .draft : .open)
        let review: Review = switch o["reviewDecision"] as? String ?? "" {
        case "APPROVED": .approved
        case "CHANGES_REQUESTED": .changesRequested
        case "REVIEW_REQUIRED": .required
        default: .none
        }
        let author = (o["author"] as? [String: Any])?["login"] as? String ?? ""
        let updated = (o["updatedAt"] as? String).flatMap { try? Date.ISO8601FormatStyle().parse($0) }
        let merge = (o["mergeStateStatus"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        var pull = PullRequest(number: number, title: title, url: url, state: state, author: author,
                           branch: o["headRefName"] as? String ?? "", review: review,
                           checks: checks(o["statusCheckRollup"] as? [[String: Any]] ?? []), updatedAt: updated, mergeState: merge,
                           body: (o["body"] as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n"),
                           base: o["baseRefName"] as? String ?? "", head: o["headRefOid"] as? String ?? "")
        pull.mergedAt = (o["mergedAt"] as? String).flatMap { try? Date.ISO8601FormatStyle().parse($0) }
        return pull
    }

    /// Whether GitHub would merge it now: nothing required is missing, and it doesn't conflict.
    public var canMerge: Bool { state == .open && ["CLEAN", "UNSTABLE", "HAS_HOOKS"].contains(mergeState ?? "") }

    /// Check runs (Actions and apps) and commit statuses, counted the way GitHub's own dot does: skipped and
    /// neutral ones pass, cancelled and timed out ones fail.
    static func checks(_ rollup: [[String: Any]]) -> Checks {
        var checks = Checks()
        for item in rollup {
            let name = item["name"] as? String ?? item["context"] as? String ?? "A check"
            let link = (item["detailsUrl"] as? String ?? item["targetUrl"] as? String).flatMap(URL.init(string:))
            let outcome: String
            if item["__typename"] as? String == "StatusContext" || item["state"] != nil && item["status"] == nil {
                outcome = switch (item["state"] as? String ?? "").uppercased() {
                case "SUCCESS": "pass"
                case "FAILURE", "ERROR": "fail"
                default: "run"
                }
            } else if (item["status"] as? String ?? "").uppercased() != "COMPLETED" {
                outcome = "run"
            } else {
                outcome = switch (item["conclusion"] as? String ?? "").uppercased() {
                case "SUCCESS", "NEUTRAL", "SKIPPED": "pass"
                case "FAILURE", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE", "STALE": "fail"
                default: "run"
                }
            }
            switch outcome {
            case "pass": checks.passed += 1
            case "fail":
                checks.failed += 1
                if checks.firstFailure == nil { checks.firstFailure = (name, link) }
            default: checks.running += 1
            }
        }
        return checks
    }

    /// How a repository takes pull requests in, from `gh repo view --json`.
    public struct Repository: Equatable, Sendable {
        public enum Method: String, Sendable { case squash, merge, rebase }
        public var defaultBranch: String?
        /// The way its button on GitHub merges.
        public var method: Method
        /// You may push to it.
        public var canPush: Bool

        public static let fields = "defaultBranchRef,mergeCommitAllowed,squashMergeAllowed,rebaseMergeAllowed,viewerDefaultMergeMethod,viewerPermission"

        public static func parse(_ data: Data) -> Repository? {
            guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let allowed: [Method] = [("squashMergeAllowed", Method.squash), ("mergeCommitAllowed", .merge), ("rebaseMergeAllowed", .rebase)]
                .filter { o[$0.0] as? Bool == true }.map(\.1)
            let usual = (o["viewerDefaultMergeMethod"] as? String).flatMap { Method(rawValue: $0.lowercased()) }
            let branch = (o["defaultBranchRef"] as? [String: Any])?["name"] as? String
            return Repository(defaultBranch: branch?.isEmpty == false ? branch : nil,
                              method: usual.flatMap { allowed.isEmpty || allowed.contains($0) ? $0 : nil } ?? allowed.first ?? .merge,
                              canPush: ["ADMIN", "MAINTAIN", "WRITE"].contains(o["viewerPermission"] as? String ?? "WRITE"))
        }
    }

    /// "owner/repo" from a remote's URL: https://github.com/o/r(.git), git@github.com:o/r(.git), ssh://git@github.com/o/r,
    /// and a second account's name for the same place in ~/.ssh/config, git@github.com-work:o/r. Nil for a remote
    /// that isn't on github.com.
    public static func repo(fromRemote remote: String) -> String? {
        var s = Substring(remote.trimmingCharacters(in: .whitespacesAndNewlines))
        let web = s.range(of: "://")
        if let web { s = s[web.upperBound...] }
        guard let end = s.firstIndex(where: { $0 == "/" || (web == nil && $0 == ":") }) else { return nil }
        var host = s[..<end].split(separator: "@").last ?? ""
        if web != nil, let port = host.firstIndex(of: ":") { host = host[..<port] }
        host = Substring(host.lowercased())
        guard ["github.com", "www.github.com", "ssh.github.com"].contains(host) || (web == nil && host.hasPrefix("github.com-")) else { return nil }
        var path = s[s.index(after: end)...]
        if path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix(".git") { path.removeLast(4) }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty } ? parts.joined(separator: "/") : nil
    }
}
