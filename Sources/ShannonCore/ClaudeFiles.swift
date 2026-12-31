import Foundation

/// What Claude Code keeps in its own files about models, folders and settings. None of it is documented: when it isn't
/// as expected, nothing is known.
public enum ClaudeFiles {
    private static func read(_ json: Data) -> Fields { Fields(try? JSONSerialization.jsonObject(with: json)) }

    /// How much a model can hold, by the list in `~/.claude/cache/model-catalog/`. An answer can name the model with
    /// its date, `claude-haiku-4-5-20251001`, which the list leaves out.
    public static func window(of model: String, inCatalog json: Data) -> Int? {
        let entry = read(json)["catalog"]["config"].list("models").first { entry in
            entry.text("id").map { model == $0 || model.hasPrefix($0 + "-20") } ?? false
        }
        return (entry?["runtime"].all["max_input_tokens"] as? NSNumber)?.intValue.nilIfNotPositive
    }

    /// The size of `model` used in a folder the last time, by `~/.claude.json`, which is written as a session ends.
    public static func window(of model: String, lastUsedIn folder: String, claudeJSON json: Data) -> Int? {
        let used = read(json)["projects"][folder]["lastModelUsage"].all
        return used[model + "[1m]"] != nil ? ClaudeUsage.longWindow : used[model] != nil ? ClaudeUsage.usualWindow : nil
    }

    /// Whether `~/.claude.json` shows you told Claude you trust `folder`, or one it's in. Before that, Claude started
    /// there without a question would run what the folder's own settings name.
    public static func isTrusted(claudeJSON: Data, folder: String) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: claudeJSON) as? [String: Any],
              let projects = root["projects"] as? [String: Any] else { return false }
        var at = folder
        while true {
            if (projects[at] as? [String: Any])?["hasTrustDialogAccepted"] as? Bool == true { return true }
            let up = (at as NSString).deletingLastPathComponent
            if up == at || up.isEmpty { return false }
            at = up
        }
    }

    /// New chats in a folder start in the focus view, by the `viewMode` in your settings or, over those, its project's.
    public static func startsFocused(cwd: String?, home: String = NSHomeDirectory()) -> Bool {
        let mine = [home + "/.claude/settings.json"], its = cwd.map { [$0 + "/.claude/settings.json", $0 + "/.claude/settings.local.json"] } ?? []
        let modes = (mine + its).compactMap { path in FileManager.default.contents(atPath: path).flatMap { read($0).text("viewMode") } }
        return modes.last == "focus"
    }
}

private extension Int {
    var nilIfNotPositive: Int? { self > 0 ? self : nil }
}
