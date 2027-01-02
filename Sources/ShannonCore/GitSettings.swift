import Foundation

/// A project's own git settings can name programs git runs whenever it reads a file (`filter.<name>.clean`). A
/// project that came as a folder, not a clone, brings those along: looking at what changed in it must not start them.
/// The ones in your own settings (git-lfs, say) are yours, and stay.
public enum GitSettings {
    /// What to ask git for, once per look: `git config` and these. All of them: asked for by a pattern, git leaves out
    /// a name that isn't text, and still runs its program.
    public static let question = ["config", "--null", "--show-scope", "--list"]

    /// Settings that turn the project's own programs off, given git's answer to `question`. Nil when one of them has
    /// a name in other letters than plain ones: on its way back to git a Mac writes é another way, which to git is
    /// another name. Then there's no looking.
    public static func off(_ answer: String) -> [(key: String, value: String)]? {
        // By bytes: an accent alone after a dot is one letter with it, and no dot any more.
        let filter = Array("filter.".utf8), dot = UInt8(ascii: ".")
        var filters: Set<String> = [], extended = false
        let parts = answer.utf8.split(separator: 0, omittingEmptySubsequences: false)
        for i in stride(from: 0, to: parts.count - 1, by: 2) where !parts[i].elementsEqual("system".utf8) && !parts[i].elementsEqual("global".utf8) {
            let key = parts[i + 1].prefix { $0 != UInt8(ascii: "\n") }
            if key.starts(with: "lfs.extension.".utf8) { extended = true }
            // "filter.<name>.<setting>": the name can hold dots, or nothing, and capitals count in it.
            guard key.starts(with: filter), let end = key.lastIndex(of: dot) else { continue }
            let start = key.index(key.startIndex, offsetBy: filter.count)
            guard end >= start else { continue }
            guard let name = String(key[start..<end]), name.utf8.allSatisfy({ $0 < 0x80 }) else { return nil }
            filters.insert(name)
        }
        // git-lfs runs the extensions a project names, whoever set git-lfs up.
        let lfs = filters.remove("lfs") != nil
        if extended {
            filters.insert("lfs")
        }
        var out = filters.sorted().flatMap { name in [("clean", ""), ("smudge", ""), ("process", ""), ("required", "false")].map { (key: "filter.\(name).\($0.0)", value: $0.1) } }
        // Set up in this project alone (`git lfs install --local`): git-lfs itself, whatever the project calls by that name.
        if lfs, !extended {
            out += [("filter.lfs.clean", "git-lfs clean -- %f"), ("filter.lfs.smudge", "git-lfs smudge -- %f"), ("filter.lfs.process", "git-lfs filter-process"), ("filter.lfs.required", "false")]
        }
        return out
    }
}
