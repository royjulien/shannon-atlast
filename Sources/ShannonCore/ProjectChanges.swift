import Foundation

/// A file that differs from what the project's main branch has: committed on this branch, or not yet.
public struct ChangedFile: Equatable, Hashable, Sendable, Identifiable {
    public enum Kind: Sendable, Hashable { case added, modified, deleted, renamed }

    /// From the project's top folder.
    public var path: String
    /// Where it was, for one that moved.
    public var oldPath: String?
    public var kind: Kind
    public var added: Int
    public var removed: Int
    /// Not text (an image, a program): no lines to count or show.
    public var binary: Bool
    /// Has changes no commit holds yet.
    public var uncommitted: Bool
    /// Git doesn't follow it yet: a new file.
    public var untracked: Bool
    /// No commit has it yet, whether git was told of it (`git add`) or not.
    public var isNew: Bool
    /// Moved since the last commit: its old place goes in the same commit. (`oldPath` is where the base has it, which
    /// may have been committed long ago.)
    public var movedFrom: String?

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }
    public var folder: String { (path as NSString).deletingLastPathComponent }

    public init(path: String, oldPath: String? = nil, kind: Kind, added: Int = 0, removed: Int = 0, binary: Bool = false,
                uncommitted: Bool = false, untracked: Bool = false, isNew: Bool = false, movedFrom: String? = nil) {
        self.path = path; self.oldPath = oldPath; self.kind = kind; self.added = added; self.removed = removed
        self.binary = binary; self.uncommitted = uncommitted; self.untracked = untracked; self.isNew = isNew || untracked; self.movedFrom = movedFrom
    }

    /// What git has to be told to take the file whole: a moved one is its new place and its old one.
    public var gitPaths: [String] { [path] + (movedFrom.map { [$0] } ?? []) }

    // MARK: Reading git

    /// The changed files from `git diff --raw --numstat -z -M <base>` (the working folder against the base) and
    /// `git status --porcelain=v1 -z --untracked-files=all`, by path. A new file's lines aren't in either: `added` is 0.
    public static func read(diff: String, status: String) -> [ChangedFile] {
        var files: [String: ChangedFile] = [:]
        var parts = diff.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)[...]
        while let head = parts.popFirst() {
            if head.hasPrefix(":") {
                // ":100644 100644 bdc955b 0000000 M", then its path (for a moved one, the old and the new).
                guard let letter = head.split(separator: " ").last?.first, let first = parts.popFirst() else { break }
                switch letter {
                case "R", "C":
                    guard let new = parts.popFirst() else { break }
                    files[new] = ChangedFile(path: new, oldPath: letter == "R" ? first : nil, kind: letter == "R" ? .renamed : .added)
                case "A": files[first] = ChangedFile(path: first, kind: .added)
                case "D": files[first] = ChangedFile(path: first, kind: .deleted)
                default: files[first] = ChangedFile(path: first, kind: .modified)
                }
            } else {
                // "1\t2\tpath"; moved: "1\t2\t", the old path, the new one. "-" for what isn't text.
                let columns = head.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                guard columns.count == 3 else { continue }
                var path = String(columns[2])
                if path.isEmpty {
                    guard parts.popFirst() != nil, let new = parts.popFirst() else { break }
                    path = new
                }
                files[path]?.added = Int(columns[0]) ?? 0
                files[path]?.removed = Int(columns[1]) ?? 0
                files[path]?.binary = columns[0] == "-"
            }
        }

        var takenOut: Set<String> = []
        var entries = status.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)[...]
        while let entry = entries.popFirst() {
            guard entry.count > 3 else { continue }
            let code = entry.prefix(2), path = String(entry.dropFirst(3))
            let old = code.contains("R") || code.contains("C") ? entries.popFirst() : nil
            // A repository inside this one ("sub/") isn't this one's to send.
            if code == "!!" || path.hasSuffix("/") { continue }
            let from = code.contains("R") ? old : nil
            if code == "D " { takenOut.insert(path) }
            if code == "??" {
                // Git was told to let go of it (`git rm --cached`) and it's still here: what goes is that it's gone.
                // Any other is a new file, also where one that moved or was deleted used to be: it's never sent as part of that one.
                if !takenOut.contains(path) { files[path] = ChangedFile(path: path, kind: .added, uncommitted: true, untracked: true) }
            } else if files[path] != nil {
                files[path]?.uncommitted = true
                files[path]?.isNew = code.hasPrefix("A")
                if let from { files[path]?.movedFrom = from }
            } else if code.contains("D"), let moved = files.first(where: { $0.value.oldPath == path })?.key {
                files[moved]?.uncommitted = true
                files[moved]?.movedFrom = path
            } else {
                // Changed back to what the base has, which is still a change to send.
                files[path] = ChangedFile(path: path, oldPath: from, kind: code.contains("D") ? .deleted : .modified, uncommitted: true, movedFrom: from)
            }
        }
        return sorted(Array(files.values))
    }

    /// Those that may hold a password come last: they're the ones that stay here.
    private static func sorted(_ files: [ChangedFile]) -> [ChangedFile] {
        files.sorted { $0.mayHoldSecrets != $1.mayHoldSecrets ? $1.mayHoldSecrets : $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// What each deleted file held, as git names it, from a `git diff --raw --no-abbrev -z`.
    public static func heldBefore(diff: String) -> [String: String] {
        var held: [String: String] = [:]
        var parts = diff.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)[...]
        while let head = parts.popFirst() {
            guard head.hasPrefix(":") else { continue }
            let columns = head.split(separator: " ")
            guard columns.count == 5, let path = parts.popFirst() else { break }
            if columns[4].first == "D" { held[path] = String(columns[2]) }
        }
        return held
    }

    /// Git only knows a move it's told of (`git mv`, or once both places are added). One a chat or the Finder made is a
    /// file that's gone and a new one that holds the same: they're one line here too, sent or left out together.
    public static func joiningMoves(_ files: [ChangedFile], before: [String: String], now: [String: String]) -> [ChangedFile] {
        var gone: [String: [ChangedFile]] = [:]
        for file in files where file.kind == .deleted && file.uncommitted {
            if let held = before[file.path] { gone[held, default: []].append(file) }
        }
        guard !gone.isEmpty else { return files }
        var joined: [String: ChangedFile] = [:], left: Set<String> = []
        for file in files where file.untracked {
            guard let holds = now[file.path], var candidates = gone[holds], !candidates.isEmpty else { continue }
            // Of several that held the same, the one with the same name.
            let old = candidates.remove(at: candidates.firstIndex { $0.name == file.name } ?? 0)
            gone[holds] = candidates
            left.insert(old.path)
            joined[file.path] = ChangedFile(path: file.path, oldPath: old.path, kind: .renamed, binary: old.binary, uncommitted: true, isNew: true, movedFrom: old.path)
        }
        return sorted(files.filter { !left.contains($0.path) }.map { joined[$0.path] ?? $0 })
    }

    // MARK: What not to send without asking

    /// By its name, a file that usually holds keys or passwords: left out until you tick it.
    public var mayHoldSecrets: Bool { Self.mayHoldSecrets(path) }

    public static func mayHoldSecrets(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased(), ext = (name as NSString).pathExtension
        if name == ".env" || name.hasPrefix(".env.") || name == ".envrc" {
            return !["example", "sample", "template", "dist", "defaults"].contains(ext)
        }
        if ["pem", "p12", "pfx", "key", "p8", "jks", "keystore", "ppk", "kdbx"].contains(ext) { return true }
        if ["id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", ".netrc", ".pypirc", ".pgpass", ".htpasswd", "credentials", "credentials.json",
            "client_secret.json", "token.json"].contains(name) { return true }
        let stem = (name as NSString).deletingPathExtension
        let settings = ["json", "yml", "yaml", "toml", "txt", "ini"].contains(ext)
        return settings && (stem == "secrets" || stem == "secret" || stem.hasPrefix("service-account") || stem.hasPrefix("service_account"))
    }

    /// Written by a program (a lock file, a bundle): long, and nothing to read.
    public static func isGenerated(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        if ["package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb", "cargo.lock", "gemfile.lock", "poetry.lock",
            "uv.lock", "composer.lock", "podfile.lock", "package.resolved", "go.sum", "flake.lock"].contains(name) { return true }
        return name.hasSuffix(".min.js") || name.hasSuffix(".min.css") || name.hasSuffix(".map") || name.hasSuffix(".pbxproj")
            || path.split(separator: "/").dropLast().contains { ["dist", "node_modules", "vendor"].contains($0) }
    }
}

// MARK: - From your changes to a pull request

/// Where a project's branch stands, read from git at the moment you press the button.
public struct ShipState: Equatable, Sendable {
    /// Nil when no branch is checked out.
    public var branch: String?
    /// The branch pull requests go into: "main".
    public var base: String
    /// A merge, a rebase… that isn't finished.
    public var unfinished: String?
    public var uncommitted: [ChangedFile]
    /// Commits the base doesn't have, and commits GitHub's copy of this branch doesn't have.
    public var ahead: Int
    public var unpushed: Int
    /// The state of this branch's pull request, if it has one.
    public var pull: PullRequest.State?
    /// Its pull request is merged, and commits were added since.
    public var movedOn: Bool

    public init(branch: String?, base: String, unfinished: String? = nil, uncommitted: [ChangedFile] = [], ahead: Int = 0, unpushed: Int = 0,
                pull: PullRequest.State? = nil, movedOn: Bool = false) {
        self.branch = branch; self.base = base; self.unfinished = unfinished; self.uncommitted = uncommitted
        self.ahead = ahead; self.unpushed = unpushed; self.pull = pull; self.movedOn = movedOn
    }

    public var hasOpenPull: Bool { pull == .open || pull == .draft }
}

/// What the button does, one step at a time. Each is only taken when it's needed, so pressing again after one
/// failed goes on from there. Nothing is ever pushed to the base branch (specs/Shipping.tla).
public enum ShipStep: Equatable, Sendable {
    /// A new branch from here, taking the commits and changes along.
    case branch
    /// The last pull request was merged: a new branch from the base as GitHub has it, taking the changes along.
    case branchFromBase
    /// These paths, and nothing else.
    case commit([String])
    case push
    case create
}

public enum ShipBlock: Error, Equatable, Sendable {
    case nothingToSend
    case unfinished(String)
    /// Merged, with commits since: which of them are new takes a look.
    case movedOn
}

/// Where a folder is in git: the top of its copy of the project, and what all the project's copies (worktrees) share.
public struct ProjectSpot: Equatable, Sendable {
    public var root: String?
    public var shared: String?
    public init(root: String? = nil, shared: String? = nil) { self.root = root; self.shared = shared }

    /// What git says to `rev-parse --show-toplevel --git-common-dir` in `folder`: the second can be written from there.
    public init(said: String?, in folder: String) {
        let lines = said?.split(separator: "\n").map(String.init) ?? []
        guard lines.count == 2 else { self.init(); return }
        let shared = lines[1].hasPrefix("/") ? URL(fileURLWithPath: lines[1]) : URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(lines[1])
        self.init(root: lines[0], shared: shared.standardizedFileURL.resolvingSymlinksInPath().path)
    }

    /// Whether a chat started at this spot, in `folder`, is followed to where its AI works: another copy of the same
    /// project, or a project inside a folder that isn't one. Anywhere else, it's still this project's chat.
    public func follows(to other: ProjectSpot, from folder: String) -> Bool {
        guard let root = other.root else { return false }
        guard let shared else { return root.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/") }
        return shared == other.shared
    }
}

public enum Shipping {
    public static func steps(_ s: ShipState, leavingOut: Set<String> = []) -> Result<[ShipStep], ShipBlock> {
        if let unfinished = s.unfinished { return .failure(.unfinished(unfinished)) }
        let chosen = s.uncommitted.filter { !leavingOut.contains($0.path) }.flatMap(\.gitPaths)
        let commit: [ShipStep] = chosen.isEmpty ? [] : [.commit(chosen)]
        let onBase = s.branch == nil || s.branch == s.base
        if !onBase, s.hasOpenPull {
            return commit.isEmpty && s.unpushed == 0 ? .failure(.nothingToSend) : .success(commit + [.push])
        }
        if !onBase, s.pull == .merged {
            if s.movedOn { return .failure(.movedOn) }
            return commit.isEmpty ? .failure(.nothingToSend) : .success([.branchFromBase] + commit + [.push, .create])
        }
        guard !commit.isEmpty || s.ahead > 0 else { return .failure(.nothingToSend) }
        return .success((onBase ? [.branch] : []) + commit + [.push, .create])
    }

    /// "Fix the login button" → "fix-the-login-button", or with a number after it when that's taken.
    public static func branchName(for title: String, taken: (String) -> Bool = { _ in false }) -> String {
        let plain = title.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        var name = ""
        for word in words {
            let next = name.isEmpty ? String(word.prefix(48)) : name + "-" + word
            if next.count > 48 { break }
            name = next
        }
        if name.isEmpty || name == "head" { name = "changes" }
        var candidate = name, n = 2
        while taken(candidate) { candidate = "\(name)-\(n)"; n += 1 }
        return candidate
    }

    /// "fix/login-button" → "Fix login button": a first name for a pull request.
    public static func title(fromBranch branch: String) -> String {
        let last = branch.split(separator: "/").suffix(branch.contains("/") ? 2 : 1).joined(separator: " ")
        let words = last.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// What a commit says when you don't: "Update Login.swift and 2 more files".
    public static func message(for files: [ChangedFile]) -> String {
        guard let first = files.first else { return "Update" }
        let verb = files.allSatisfy { $0.kind == .added } ? "Add" : files.allSatisfy { $0.kind == .deleted } ? "Remove"
            : files.allSatisfy { $0.kind == .renamed } ? "Move" : "Update"
        switch files.count {
        case 1: return "\(verb) \(first.name)"
        case 2: return "\(verb) \(first.name) and \(files[1].name)"
        default: return "\(verb) \(first.name) and \(files.count - 1) more files"
        }
    }
}

// MARK: - The project's files

/// The project's files as folders to open and close.
public struct FileTree: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let path: String
        /// What it's called in its folder; "Sources/App" for a folder that only holds another.
        public let name: String
        public let depth: Int
        public let isFolder: Bool
        /// Not its path alone: a list that shows it after another one of the same file would keep that one's row.
        public var id: String { (isFolder ? "folder " : "file ") + path }
    }

    final class Folder: @unchecked Sendable {
        var folders: [String: Folder] = [:]
        var files: [String] = []
    }
    /// Never changed once built.
    private let top: Folder
    public let count: Int

    public init(_ paths: [String]) {
        let top = Folder()
        for path in paths {
            let parts = path.split(separator: "/").map(String.init)
            guard let name = parts.last else { continue }
            var folder = top
            for part in parts.dropLast() {
                if let next = folder.folders[part] { folder = next } else {
                    let next = Folder()
                    folder.folders[part] = next
                    folder = next
                }
            }
            folder.files.append(name)
        }
        self.top = top
        count = paths.count
    }

    public static func == (a: FileTree, b: FileTree) -> Bool { a.top === b.top }

    /// The rows on screen: folders first, then files, each by name; what's in a folder only when it's open.
    public func rows(open: Set<String>) -> [Row] {
        var out: [Row] = []
        func before(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
        func add(_ folder: Folder, at prefix: String, depth: Int) {
            for name in folder.folders.keys.sorted(by: before) {
                var inside = folder.folders[name]!, path = prefix + name, shown = name
                while inside.files.isEmpty, inside.folders.count == 1, let only = inside.folders.first {
                    inside = only.value
                    path += "/" + only.key
                    shown += "/" + only.key
                }
                out.append(Row(path: path, name: shown, depth: depth, isFolder: true))
                if open.contains(path) { add(inside, at: path + "/", depth: depth + 1) }
            }
            for name in folder.files.sorted(by: before) {
                out.append(Row(path: prefix + name, name: name, depth: depth, isFolder: false))
            }
        }
        add(top, at: "", depth: 0)
        return out
    }
}
