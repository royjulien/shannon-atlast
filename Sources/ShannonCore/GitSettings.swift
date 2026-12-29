import Foundation

/// A project's own git settings can name programs git runs whenever it reads a file (`filter.<name>.clean`). A
/// project that came as a folder, not a clone, brings those along: looking at what changed in it must not start them.
/// The ones in your own settings (git-lfs, say) are yours, and stay.
public enum GitSettings {
    /// What to ask git for, once per look: `git config` and these.
    public static let question = ["config", "--null", "--show-scope", "--get-regexp", #"^(filter|lfs\.extension)\."#]

    /// Settings that turn the project's own programs off, given git's answer to `question`.
    public static func off(_ answer: String) -> [(key: String, value: String)] {
        var filters: Set<String> = [], extended = false
        let parts = answer.split(separator: "\0", omittingEmptySubsequences: false)
        for i in stride(from: 0, to: parts.count - 1, by: 2) where parts[i] != "system" && parts[i] != "global" {
            let key = parts[i + 1].prefix { $0 != "\n" }
            if key.hasPrefix("lfs.extension.") { extended = true }
            // "filter.<name>.<setting>": the name can hold dots, and capitals count in it.
            guard key.hasPrefix("filter."), let end = key.lastIndex(of: "."), end > key.index(key.startIndex, offsetBy: 7) else { continue }
            filters.insert(String(key[key.index(key.startIndex, offsetBy: 7)..<end]))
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
