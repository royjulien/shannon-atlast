import Foundation
import ShannonCore

/// The model and effort a chat answers with, and changing them from Chat: Claude Code's own `/model` and
/// `/effort`, sent to the session as you'd type them. Models by version (`/model claude-opus-5-6`).
enum ModelChoice {
    /// What each family is for, said under its newest version.
    static let families: [String: String] = [
        "fable": "Claude's most capable", "opus": "Deep work", "sonnet": "Fast and capable", "haiku": "Fastest",
    ]

    /// The newest versions, offered even when Claude Code's saved list is older than Claude Code itself.
    static let known = ["claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"]

    /// How hard Claude thinks before answering, least to most.
    static let efforts: [(level: String, name: String)] = [
        ("low", "Low"), ("medium", "Medium"), ("high", "High"), ("xhigh", "Extra high"), ("max", "Max"),
    ]

    static func effortName(_ level: String) -> String {
        efforts.first { $0.level == level }?.name ?? level.capitalized
    }

    /// Every version you can switch to, by family, newest first; `current` among them.
    @MainActor static func options(including current: String?) -> [ClaudeModelOption] {
        ClaudeModels.list(catalog: catalog(), known: known, current: current)
    }

    /// The model's name as Chat shows it: "claude-opus-5-6" → "Opus 5.6".
    static func name(of model: String) -> String {
        guard let (family, version) = ClaudeModels.parse(model) else { return model }
        return ClaudeModels.name(family: family, version: version)
    }

    /// Under each family's newest version, what the family is for.
    static func detail(of option: ClaudeModelOption, in options: [ClaudeModelOption]) -> String? {
        options.first { $0.family == option.family } == option ? families[option.family] : nil
    }

    /// The efforts `option` takes, by name; all of them when unknown.
    static func efforts(of option: ClaudeModelOption?) -> [(level: String, name: String)] {
        guard let levels = option?.efforts else { return efforts }
        return levels.map { ($0, effortName($0)) }
    }

    /// The effort Claude Code saved for `model`, for a chat that hasn't answered yet.
    @MainActor static func savedEffort(model: String) -> String? {
        savedSettings().flatMap { ClaudeModels.savedEffort(settingsJSON: $0, model: model) }
    }

    /// What Claude answers with when its screen doesn't say: as it was started, else as its settings have it.
    @MainActor static func asked(arguments: [String]) -> ModelInUse? {
        var asked = ModelInUse.asked(.claude, arguments: arguments) ?? ModelInUse()
        asked.model = (asked.model ?? savedSettings().flatMap(ClaudeModels.savedModel))
            .map { ClaudeModels.version(of: $0, in: options(including: nil)) }
        return asked.model == nil ? nil : asked
    }

    @MainActor private static func savedSettings() -> Data? {
        if settings.map({ $0.read.timeIntervalSinceNow < -5 }) ?? true {
            settings = (.now, try? Data(contentsOf: ClaudeWatcher.claudeDir.appendingPathComponent("settings.json")))
        }
        return settings?.data
    }

    /// Claude Code's settings, read again at most every five seconds: the message field asks at each change of a chat.
    @MainActor private static var settings: (read: Date, data: Data?)?

    @MainActor private static var cached: (read: Date, models: [ClaudeModelOption])?

    /// Claude Code's model list, read again at most every minute.
    @MainActor private static func catalog() -> [ClaudeModelOption] {
        if let cached, cached.read.timeIntervalSinceNow > -60 { return cached.models }
        let models = ClaudeWatcher.modelCatalog().map(ClaudeModels.catalog) ?? []
        cached = (.now, models)
        return models
    }
}

extension AppModel {
    /// What the chat answers with: what you just picked, until a reply says otherwise; else what Claude
    /// hands the status line (`reported`: a typed /effort shows there before any reply), else its last reply's.
    func effort(ofPane paneID: UUID, reported: String? = nil) -> String? {
        if let queued = queuedPick[paneID]?.effort { return queued }
        let usage = agents[paneID]?.usage
        if let picked = pickedEffort[paneID], (usage?.lastReplyAt ?? .distantPast) < picked.at { return picked.level }
        return reported ?? agents[paneID]?.effort
    }

    /// The model you just picked, until Claude's next reply names the model itself.
    func pickedClaudeModel(ofPane paneID: UUID) -> String? {
        if let queued = queuedPick[paneID]?.model { return queued }
        guard let picked = pickedModel[paneID], (agents[paneID]?.usage?.lastReplyAt ?? .distantPast) < picked.at else { return nil }
        return picked.alias
    }

    /// Claude has to be running in the chat to take a change.
    func canChangeModel(ofPane paneID: UUID) -> Bool { agents[paneID] != nil }

    func pickModel(_ id: String, inPane paneID: UUID) {
        guard canChangeModel(ofPane: paneID) else { return }
        pick(model: id, effort: nil, ai: .claude, inPane: paneID)
    }

    func pickEffort(_ level: String, inPane paneID: UUID) {
        guard canChangeModel(ofPane: paneID) else { return }
        pick(model: nil, effort: level, ai: .claude, inPane: paneID)
    }

    /// A model or effort picked: sent at once between answers; while the AI answers (or asks you
    /// something) it's kept, shown as picked, and sent the moment it's done, as its app takes it then.
    func pick(model id: String?, effort level: String?, ai: AIProvider, inPane paneID: UUID) {
        var queued = queuedPick[paneID] ?? QueuedPick(ai: ai)
        if let id { queued.model = id; pickedModel[paneID] = (id, .now) }
        if let level { queued.effort = level; pickedEffort[paneID] = (level, .now) }
        queuedPick[paneID] = queued
        if (agents[paneID]?.status ?? .idle) == .idle { applyQueuedPick(paneID) }
    }

    /// Whether a pick waits for the AI to finish its answer.
    func pickWaits(inPane paneID: UUID) -> Bool { queuedPick[paneID] != nil }

    func applyQueuedPick(_ paneID: UUID) {
        guard let queued = queuedPick.removeValue(forKey: paneID) else { return }
        var commands: [String] = []
        switch queued.ai {
        case .claude:
            if let id = queued.model { commands.append("/model \(id)") }
            if let level = queued.effort { commands.append("/effort \(level)") }
        default:
            let ai = queued.ai
            if let level = queued.effort, let effort = ai.effortCommand(level) {
                if let id = queued.model, let command = ai.switchCommand(model: id, effort: nil) { commands.append(command) }
                commands.append(effort)
            } else if let id = queued.model ?? otherModel(ofPane: paneID, ai: ai)?.id,
                      let command = ai.switchCommand(model: id, effort: queued.effort) {
                // Codex takes both at once: `/model <model> --reasoning=<effort>`.
                commands.append(command)
            }
        }
        for (i, command) in commands.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 * Double(i)) { [weak self] in
                self?.send(command, toPane: paneID, pressReturn: true, focus: false)
            }
        }
        // Shown as picked until the next answer says what it used.
        if let id = queued.model { pickedModel[paneID] = (id, .now) }
        if let level = queued.effort { pickedEffort[paneID] = (level, .now) }
    }
}

/// A model or effort picked while the AI was answering, sent when it's done.
struct QueuedPick {
    let ai: AIProvider
    var model: String?
    var effort: String?
}
