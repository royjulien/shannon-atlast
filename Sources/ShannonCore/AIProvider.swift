import Foundation

/// The AIs a session can run, each through its maker's own command-line app, signed in with your
/// subscription or with an API key. Shannon starts the app in a terminal, as you would, and never touches
/// its sign-in: the app keeps it.
public enum AIProvider: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Antigravity is Google's own app for its plans; Gemini CLI (`google`) only takes an API key or a company's license.
    case claude, openai, grok, antigravity, google

    public var id: String { rawValue }

    /// What people call it.
    public var name: String {
        switch self {
        case .claude: "Claude"
        case .openai: "Codex"
        case .grok: "Grok"
        case .antigravity: "Antigravity"
        case .google: "Gemini"
        }
    }

    /// By what people call it, and by names it has or had: "ChatGPT", "gemini".
    public static func named(_ name: String) -> AIProvider? {
        switch name.trimmingCharacters(in: .whitespaces).lowercased() {
        case "claude", "claude code": .claude
        case "codex", "chatgpt", "gpt", "openai": .openai
        case "grok", "grok build", "xai": .grok
        case "antigravity", "antigravity cli", "agy", "google", "google antigravity": .antigravity
        case "gemini", "gemini cli": .google
        default: nil
        }
    }

    public var maker: String {
        switch self {
        case .claude: "Anthropic"
        case .openai: "OpenAI"
        case .grok: "xAI"
        case .antigravity, .google: "Google"
        }
    }

    /// The app that runs it (Claude Code, Codex…), and the commands it answers to.
    public var appName: String {
        switch self {
        case .claude: "Claude Code"
        case .openai: "Codex"
        case .grok: "Grok Build"
        case .antigravity: "Antigravity CLI"
        case .google: "Gemini CLI"
        }
    }

    /// Its program, by the names it installs under.
    public var programs: [String] {
        switch self {
        case .claude: ["claude"]
        case .openai: ["codex"]
        case .grok: ["grok"]
        // Not "antigravity": by that name it may be Google's editor.
        case .antigravity: ["agy"]
        case .google: ["gemini"]
        }
    }

    /// What its running process can be called besides. Homebrew's `agy` is a script that runs `…/antigravity-cli/<version>/antigravity`.
    public static func isAntigravity(_ path: String) -> Bool { path.hasSuffix("/antigravity") && path.contains("/antigravity-cli/") }

    /// Where it installs besides the PATH.
    public var knownFolders: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        // Last: where Shannon installs an app itself (Settings › AI), when the Mac has none of its own.
        let common = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin",
                      "\(home)/Library/Application Support/Shannon/ai/bin"]
        switch self {
        case .claude: return ["\(home)/.claude/local"] + common
        case .grok: return ["\(home)/.grok/bin"] + common
        default: return common
        }
    }

    public var logoutCommand: String? {
        switch self {
        case .claude: "claude auth logout"
        case .openai: "codex logout"
        case .grok: "grok logout"
        case .antigravity: "agy logout"
        case .google: nil
        }
    }

    /// The subscription it signs in with.
    public var subscription: String {
        switch self {
        case .claude: "Claude Pro or Max"
        case .openai: "ChatGPT Plus, Pro or Business"
        case .grok: "SuperGrok or X Premium+"
        case .antigravity, .google: "a Google account"
        }
    }

    /// The variable its app reads an API key from.
    public var apiKeyVariable: String {
        switch self {
        case .claude: "ANTHROPIC_API_KEY"
        case .openai: "OPENAI_API_KEY"
        case .grok: "XAI_API_KEY"
        case .antigravity, .google: "GEMINI_API_KEY"
        }
    }

    /// Where to get a key.
    public var apiKeyPage: URL {
        switch self {
        case .claude: URL(string: "https://console.anthropic.com/settings/keys")!
        case .openai: URL(string: "https://platform.openai.com/api-keys")!
        case .grok: URL(string: "https://console.x.ai")!
        case .antigravity, .google: URL(string: "https://aistudio.google.com/apikey")!
        }
    }

    /// The provider of a command line ("grok -m grok-4.7", "/opt/homebrew/bin/codex").
    public static func of(command: String) -> AIProvider? {
        let first = command.split(separator: " ").prefix(4)
        if first.contains(where: { isAntigravity(String($0)) }) { return .antigravity }
        let words = first.map { String($0.split(separator: "/").last ?? "") }
        return allCases.first { provider in words.contains { provider.programs.contains($0) } }
    }

    // MARK: Starting a session

    /// The command that starts a new session, with a model and effort if picked.
    public func startCommand(program: String? = nil, model: String? = nil, effort: String? = nil) -> String {
        var words = [program ?? programs[0]]
        let model = model?.isEmpty == false ? model : nil
        switch self {
        case .claude:
            if let model { words += ["--model", model] }
            if let effort { words += ["--effort", effort] }
        case .openai:
            if let model { words += ["-m", model] }
            if let effort { words += ["-c", "model_reasoning_effort=\(effort)"] }
        case .grok:
            if let model { words += ["-m", model] }
            if let effort { words += ["--effort", effort] }
        case .antigravity:
            if let model { words += ["--model", model] }
            if let effort { words += ["--effort", effort] }
        case .google:
            if let model { words += ["-m", model] }
        }
        return words.map(AgentSessionRef.shellQuote).joined(separator: " ")
    }

    /// What a first message goes after: alone, Gemini would answer it and quit, and Antigravity refuses it.
    public var firstMessageFlag: String { self == .google || self == .antigravity ? " -i" : "" }

    /// Changing the model in a running session, as typed in it; nil when it has to start again.
    public func switchCommand(model: String, effort: String?) -> String? {
        switch self {
        case .claude: "/model \(model)"
        case .openai: "/model \(model)" + (effort.map { " --reasoning=\($0)" } ?? "")
        // Its models' full names have the effort in them: "gemini-4-neon-high".
        case .antigravity: "/model \(model)" + (effort.map { "-\($0)" } ?? "")
        case .google: "/model set \(model)"
        case .grok: "/model \(model)" + (effort.map { " \($0)" } ?? "")
        }
    }

    public func effortCommand(_ effort: String) -> String? {
        switch self {
        case .claude, .grok, .antigravity: "/effort \(effort)"
        case .openai, .google: nil
        }
    }
}

/// A model an AI offers, and how hard it can think.
public struct AIModel: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public var detail: String?
    /// Least to most; empty when it has no such setting.
    public var efforts: [AIEffort]
    public var defaultEffort: String?

    public init(id: String, name: String, detail: String? = nil, efforts: [AIEffort] = [], defaultEffort: String? = nil) {
        self.id = id; self.name = name; self.detail = detail; self.efforts = efforts; self.defaultEffort = defaultEffort
    }
}

public struct AIEffort: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }

    public static let standard: [AIEffort] = [
        AIEffort(id: "low", name: "Low"), AIEffort(id: "medium", name: "Medium"), AIEffort(id: "high", name: "High"),
        AIEffort(id: "xhigh", name: "X-High"),
    ]
}

extension AIProvider {
    /// Claude Code's own names for Claude's models. The other AIs' models come from their apps, once you're
    /// signed in (`grokModels(listed:cache:)`, `codexModels`, `geminiModels`): never guessed.
    public func models() -> [AIModel] {
        guard self == .claude else { return [] }
        let efforts = AIEffort.standard + [AIEffort(id: "max", name: "Max")]
        return [
            AIModel(id: "fable", name: "Fable", detail: "Claude’s most capable", efforts: efforts),
            AIModel(id: "opus", name: "Opus", detail: "Deep work", efforts: efforts),
            AIModel(id: "sonnet", name: "Sonnet", detail: "Fast and capable", efforts: efforts),
            AIModel(id: "haiku", name: "Haiku", detail: "Fastest", efforts: efforts),
        ]
    }

    /// `grok models` lists what your account has ("  * grok-4.6 (default)", "  - grok-4.5"); Grok's own
    /// cache, once signed in, adds each one's name and efforts.
    public static func grokModels(listed: String, cache: Data?) -> [AIModel] {
        let cached = cache.flatMap(grokModels) ?? []
        let ids = listed.split(separator: "\n").compactMap { line -> (String, Bool)? in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("* ") || t.hasPrefix("- ") else { return nil }
            let rest = t.dropFirst(2)
            let id = rest.split(separator: " ").first.map(String.init) ?? ""
            return id.isEmpty ? nil : (id, rest.contains("(default)"))
        }
        if ids.isEmpty { return cached }
        return ids.map { id, isDefault -> AIModel in
            var model = cached.first { $0.id == id } ?? AIModel(id: id, name: id)
            if isDefault, model.detail == nil { model.detail = "Default" }
            return model
        }
    }

    /// The models Codex keeps for your account once signed in (`~/.codex/models_cache.json`), with the
    /// efforts each takes; none until Codex has listed them. The one its settings (`config.toml`) start
    /// sessions with comes first, with the effort they set.
    public static func codexModels(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [AIModel] {
        guard let data = try? Data(contentsOf: home.appending(path: ".codex/models_cache.json")) else { return [] }
        let config = (try? String(contentsOf: home.appending(path: ".codex/config.toml"), encoding: .utf8)) ?? ""
        return codexModels(cache: data, config: config)
    }

    /// A top-level `key = "value"` of Codex's `config.toml`, before its first [section].
    static func tomlValue(_ key: String, in config: String) -> String? {
        for line in config.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") { return nil }
            let parts = t.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0] == key else { continue }
            let value = parts[1].split(separator: "#").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return nil
    }

    public static func codexModels(cache data: Data, config: String) -> [AIModel] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let list = (root as? [[String: Any]]) ?? ((root as? [String: Any])?["models"] as? [[String: Any]]) ?? []
        var models = codexModels(list)
        if let id = tomlValue("model", in: config), let i = models.firstIndex(where: { $0.id == id }) {
            var model = models.remove(at: i)
            model.detail = "Default"
            if let effort = tomlValue("model_reasoning_effort", in: config), model.efforts.contains(where: { $0.id == effort }) {
                model.defaultEffort = effort
            }
            models.insert(model, at: 0)
        }
        return models
    }

    static func codexModels(_ list: [[String: Any]]) -> [AIModel] {
        list.compactMap { m -> AIModel? in
            guard let id = m["slug"] as? String ?? m["id"] as? String ?? m["model"] as? String else { return nil }
            if let visibility = m["visibility"] as? String, visibility != "list" { return nil }
            let levels = m["supported_reasoning_levels"] as? [[String: Any]] ?? m["supported_reasoning_efforts"] as? [[String: Any]] ?? []
            let efforts = levels.compactMap { l -> AIEffort? in
                guard let e = l["effort"] as? String ?? l["id"] as? String ?? l["value"] as? String else { return nil }
                return AIEffort(id: e, name: e == "xhigh" ? "X-High" : e.capitalized)
            }
            return AIModel(id: id, name: m["display_name"] as? String ?? m["name"] as? String ?? id,
                           detail: m["description"] as? String, efforts: efforts,
                           defaultEffort: m["default_reasoning_level"] as? String ?? m["default_reasoning_effort"] as? String)
        }
    }

    /// `agy models`: one line for each model and effort your account has ("gemini-4-neon-high<tab>Gemini 4 Neon (High)"). Here
    /// each model is one, with the efforts it takes.
    public static func antigravityModels(listed: String) -> [AIModel] {
        var models: [AIModel] = []
        for line in listed.split(separator: "\n") {
            let parts = line.split(separator: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 2, !parts[0].isEmpty, !parts[0].contains(" ") else { continue }
            let (model, effort) = antigravityModel(parts[0])
            let name = parts[1].replacing(/\s*\((?:Low|Medium|High|X-?High|Extra(?: High)?)\)$/.ignoresCase(), with: "")
            let level = effort.flatMap { e in AIEffort.standard.first { $0.id == e } }
            if let i = models.firstIndex(where: { $0.id == model }) {
                if let level, !models[i].efforts.contains(level) { models[i].efforts.append(level) }
            } else {
                models.append(AIModel(id: model, name: name, efforts: level.map { [$0] } ?? []))
            }
        }
        let order = AIEffort.standard.map(\.id)
        for i in models.indices { models[i].efforts.sort { (order.firstIndex(of: $0.id) ?? 9) < (order.firstIndex(of: $1.id) ?? 9) } }
        return models
    }

    /// What makes it use the key it's given (`GEMINI_API_KEY`) for one run, whatever its settings say.
    public static let antigravityWithKey = ["--settings", #"{"modelProvider":"gemini"}"#]

    /// "gemini-4-neon-high": the model, and how hard it thinks.
    public static func antigravityModel(_ id: String) -> (model: String, effort: String?) {
        guard let dash = id.lastIndex(of: "-"), case let end = String(id[id.index(after: dash)...]), AIEffort.standard.contains(where: { $0.id == end }) else { return (id, nil) }
        return (String(id[..<dash]), end)
    }

    /// Signed in to Gemini CLI with Google: its settings say so (`security.auth.selectedType`), and its
    /// sign-in is there (only whether `oauth_creds.json` exists is looked at, never what's in it).
    public static func geminiSignedIn(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let settings = (try? Data(contentsOf: home.appending(path: ".gemini/settings.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let type = ((settings?["security"] as? [String: Any])?["auth"] as? [String: Any])?["selectedType"] as? String
        return (type == nil || type == "oauth-personal")
            && FileManager.default.fileExists(atPath: home.appending(path: ".gemini/oauth_creds.json").path)
    }

    /// Gemini CLI asks how to sign in until its settings say so, even with a key at hand. You gave Shannon a key for it:
    /// this says so there, as picking "Gemini API key" on its own screen would. The rest of the file stays, word for
    /// word, and so does another choice of yours, but for `now`: you've just added the key, so it's the key you want,
    /// not the account you tried before.
    @discardableResult
    public static func geminiUsesItsKey(home: URL = FileManager.default.homeDirectoryForCurrentUser, now: Bool = false) -> Bool {
        let file = home.appending(path: ".gemini/settings.json"), key = "gemini-api-key"
        let type = #""selectedType": "\#(key)""#, auth = #""auth": {\#(type)}"#, choice = #""security": {\#(auth)}"#
        guard FileManager.default.fileExists(atPath: file.path) else {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            return (try? Data("{\n  \(choice)\n}\n".utf8).write(to: file)) != nil
        }
        func read(_ text: String) -> [String: Any]? { try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] }
        func chosen(_ settings: [String: Any]?) -> String? { ((settings?["security"] as? [String: Any])?["auth"] as? [String: Any])?["selectedType"] as? String }
        // What isn't plain JSON (a comment in it) is left to Gemini, which then asks.
        guard let text = try? String(contentsOf: file, encoding: .utf8), let settings = read(text) else { return false }
        /// The text with one thing more at the start of an object.
        func adding(_ what: String, after start: String.Index, isEmpty: Bool) -> String {
            text[...start] + "\n  " + what + (isEmpty ? "\n" : ",") + text[text.index(after: start)...]
        }
        func opening(_ name: String, from: String.Index) -> String.Index? {
            text.range(of: #""\#(name)"\s*:\s*\{"#, options: .regularExpression, range: from..<text.endIndex).map { text.index(before: $0.upperBound) }
        }
        var new: String?
        if let security = settings["security"] as? [String: Any] {
            guard now, let at = opening("security", from: text.startIndex) else { return false }
            if let had = security["auth"] as? [String: Any] {
                guard let inside = opening("auth", from: at) else { return false }
                if had["selectedType"] != nil, let old = text.range(of: #""selectedType"\s*:\s*("[^"]*"|null)"#, options: .regularExpression, range: inside..<text.endIndex) {
                    new = text.replacingCharacters(in: old, with: type)
                } else {
                    new = adding(type, after: inside, isEmpty: had.isEmpty)
                }
            } else if security["auth"] == nil {
                new = adding(auth, after: at, isEmpty: security.isEmpty)
            }
        } else if settings["security"] == nil, let start = text.firstIndex(of: "{") {
            new = adding(choice, after: start, isEmpty: settings.isEmpty)
        }
        // Only if it then says that, and has all it had.
        guard let new, let after = read(new), chosen(after) == key, Set(after.keys).isSuperset(of: settings.keys) else { return false }
        return (try? Data(new.utf8).write(to: file.resolvingSymlinksInPath())) != nil
    }

    /// The small script that starts an AI's app with the key you gave Shannon for it: `ai-run google <command>`. The
    /// command can begin with a variable (`PATH=…`, for an app Shannon installed), which only a shell or `env` reads:
    /// run as it was, no app Shannon installed could start with a key.
    public static func keyRunner(keys: String) -> String {
        """
        #!/bin/sh
        # Shannon: runs an AI's app with the API key you gave Shannon for it.
        key="\(keys)/$1.env"
        shift
        [ -f "$key" ] && . "$key"
        exec /usr/bin/env "$@"

        """
    }

    /// `gemini --list-models -o json`: the models your account has.
    public static func geminiModels(listed: String) -> [AIModel] {
        guard let start = listed.firstIndex(of: "["),
              let list = try? JSONSerialization.jsonObject(with: Data(listed[start...].utf8)) as? [[String: Any]] else { return [] }
        return list.compactMap { m in
            guard let id = m["modelId"] as? String ?? m["id"] as? String else { return nil }
            return AIModel(id: id, name: m["displayName"] as? String ?? m["name"] as? String ?? id, detail: m["description"] as? String)
        }
    }

    /// Grok keeps the models your plan has in `~/.grok/models_cache.json`.
    static func grokModels(_ data: Data) -> [AIModel]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = root["models"] as? [String: Any] else { return nil }
        return models.compactMap { key, value -> AIModel? in
            guard let info = (value as? [String: Any])?["info"] as? [String: Any], info["hidden"] as? Bool != true else { return nil }
            let efforts = (info["reasoning_efforts"] as? [[String: Any]] ?? []).compactMap { e -> (AIEffort, Bool)? in
                guard let id = e["value"] as? String ?? e["id"] as? String else { return nil }
                return (AIEffort(id: id, name: e["label"] as? String ?? id.capitalized), e["default"] as? Bool == true)
            }
            let order = ["minimal", "low", "medium", "high", "xhigh", "max"]
            let sorted = efforts.sorted { (order.firstIndex(of: $0.0.id) ?? 9) < (order.firstIndex(of: $1.0.id) ?? 9) }
            return AIModel(id: info["id"] as? String ?? key, name: info["name"] as? String ?? key,
                           detail: info["description"] as? String, efforts: sorted.map(\.0), defaultEffort: sorted.first { $0.1 }?.0.id)
        }
        .sorted { $0.name > $1.name }
    }
}
