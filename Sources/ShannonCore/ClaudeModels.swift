import Foundation

/// One Claude model you can switch a chat to: a version, as Claude Code names it ("Opus 5.6"), with the
/// efforts it takes.
public struct ClaudeModelOption: Equatable, Sendable {
    public let id: String
    public let name: String
    public let family: String
    public let version: [Int]
    /// The efforts it takes, least to most: nil when unknown, empty when it takes none.
    public var efforts: [String]?
    public var defaultEffort: String?

    public init(id: String, name: String, family: String, version: [Int], efforts: [String]? = nil, defaultEffort: String? = nil) {
        self.id = id
        self.name = name
        self.family = family
        self.version = version
        self.efforts = efforts
        self.defaultEffort = defaultEffort
    }
}

/// The Claude models to offer: each version Claude Code lists for the account, the newest ones it knows
/// even if its list is older, and the one the chat uses now.
public enum ClaudeModels {
    /// Most capable first.
    public static let families = ["fable", "opus", "sonnet", "haiku"]

    /// "claude-opus-5-6", "Opus 5.6 (1M context)" or "claude-haiku-4-5-20251001" → ("opus", [5, 6]).
    /// A bare "opus" has no version.
    public static func parse(_ text: String) -> (family: String, version: [Int])? {
        let tokens = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard let at = tokens.firstIndex(where: families.contains) else { return nil }
        // Up to two short numbers: a date (20251001) or "1m" ends it.
        let version = tokens[(at + 1)...].prefix { $0.count <= 2 && $0.allSatisfy(\.isNumber) }.prefix(2).compactMap { Int($0) }
        return (tokens[at], version)
    }

    /// Whether two ways of naming a model ("claude-opus-5-6", "Opus 5.6") are the same version.
    public static func same(_ a: String, _ b: String) -> Bool {
        guard let x = parse(a), let y = parse(b) else { return a == b }
        return x.family == y.family && x.version == y.version
    }

    /// "Opus 5.6".
    public static func name(family: String, version: [Int]) -> String {
        family.capitalized + (version.isEmpty ? "" : " " + version.map(String.init).joined(separator: "."))
    }

    /// The models in Claude Code's model catalog (`~/.claude/cache/model-catalog/*.json`, an undocumented
    /// file), leaving out those it marks disabled or deprecated. Empty if it isn't as expected.
    public static func catalog(_ data: Data) -> [ClaudeModelOption] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let config = (root["catalog"] as? [String: Any])?["config"] as? [String: Any],
              let models = config["models"] as? [[String: Any]] else { return [] }
        return models.compactMap { entry in
            guard let id = entry["id"] as? String, entry["disabled"] as? Bool != true,
                  entry["section"] as? String != "deprecated",
                  let (family, version) = parse(id), !version.isEmpty else { return nil }
            let runtime = entry["runtime"] as? [String: Any]
            let thinking = (entry["thinking"] as? [String: Any])?["type"] as? String
            let efforts = runtime?["effort_levels"] as? [String] ?? (thinking == "none" ? [] : nil)
            return ClaudeModelOption(id: id, name: entry["name"] as? String ?? name(family: family, version: version),
                                     family: family, version: version, efforts: efforts,
                                     defaultEffort: runtime?["default_effort"] as? String)
        }
    }

    /// The catalog's models, plus `known` ids and `current` when the catalog doesn't have them, one per
    /// version: by family, newest first.
    public static func list(catalog: [ClaudeModelOption], known: [String], current: String?) -> [ClaudeModelOption] {
        var options = catalog
        for id in known + [current].compactMap({ $0 }) {
            guard let (family, version) = parse(id), !version.isEmpty,
                  !options.contains(where: { $0.family == family && $0.version == version }) else { continue }
            // A display name ("Opus 5.6") becomes the id Claude Code takes.
            let modelID = id.lowercased().hasPrefix("claude-") ? id : "claude-\(family)-" + version.map(String.init).joined(separator: "-")
            // Its efforts as its family's newest listed one.
            let sibling = options.filter { $0.family == family }.max { $0.version.lexicographicallyPrecedes($1.version) }
            options.append(ClaudeModelOption(id: modelID, name: name(family: family, version: version), family: family,
                                             version: version, efforts: sibling?.efforts, defaultEffort: sibling?.defaultEffort))
        }
        var seen = Set<String>()
        return options
            .filter { seen.insert($0.family + $0.version.map(String.init).joined(separator: ".")).inserted }
            .sorted {
                let a = families.firstIndex(of: $0.family) ?? families.count, b = families.firstIndex(of: $1.family) ?? families.count
                return a != b ? a < b : $1.version.lexicographicallyPrecedes($0.version)
            }
    }

    /// The model Claude Code starts new sessions with, once you've picked one (`model` in `~/.claude/settings.json`).
    public static func savedModel(settingsJSON: Data) -> String? {
        let root = try? JSONSerialization.jsonObject(with: settingsJSON) as? [String: Any]
        return (root?["model"] as? String).flatMap { parse($0) == nil ? nil : $0 }
    }

    /// The version a name without one stands for ("opus", "opus[1m]"): its family's newest.
    public static func version(of name: String, in options: [ClaudeModelOption]) -> String {
        guard let (family, version) = parse(name), version.isEmpty else { return name }
        return options.first { $0.family == family }?.id ?? name
    }

    /// The effort Claude Code saved for `model` (`modelSettings` in `~/.claude/settings.json`), used when
    /// the chat hasn't answered at one yet.
    public static func savedEffort(settingsJSON: Data, model: String) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: settingsJSON) as? [String: Any],
              let settings = root["modelSettings"] as? [String: Any] else { return nil }
        for (id, value) in settings where same(id, model) {
            if let level = (value as? [String: Any])?["effortLevel"] as? String { return level }
        }
        return nil
    }
}
