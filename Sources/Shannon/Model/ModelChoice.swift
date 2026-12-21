import Foundation
import ShannonCore

/// The model and effort a chat answers with, and changing them from Chat: Claude Code's own `/model` and
/// `/effort`, sent to the session as you'd type them.
enum ModelChoice {
    /// The models Claude Code takes by name, most capable first.
    static let models: [(alias: String, name: String, detail: String)] = [
        ("fable", "Fable", "Claude's most capable"),
        ("opus", "Opus", "Deep work"),
        ("sonnet", "Sonnet", "Fast and capable"),
        ("haiku", "Haiku", "Fastest"),
    ]

    /// How hard Claude thinks before answering, least to most.
    static let efforts: [(level: String, name: String)] = [
        ("low", "Low"), ("medium", "Medium"), ("high", "High"), ("xhigh", "Extra high"), ("max", "Max"),
    ]

    static func effortName(_ level: String) -> String {
        efforts.first { $0.level == level }?.name ?? level.capitalized
    }

    /// "claude-opus-5-5" or "Opus 5.5" → "opus".
    static func alias(ofModel model: String) -> String? {
        let lower = model.lowercased()
        return models.first { lower.contains($0.alias) }?.alias
    }
}

extension AppModel {
    /// What the chat answers with: what you just picked, until a reply says otherwise; else its last reply's.
    func effort(ofPane paneID: UUID) -> String? {
        if let queued = queuedPick[paneID]?.effort { return queued }
        let usage = agents[paneID]?.usage
        if let picked = pickedEffort[paneID], (usage?.lastReplyAt ?? .distantPast) < picked.at { return picked.level }
        return usage?.effort
    }

    /// The model you just picked, by alias, until Claude's next reply names the model itself.
    func pickedModelAlias(ofPane paneID: UUID) -> String? {
        if let queued = queuedPick[paneID]?.model { return queued }
        guard let picked = pickedModel[paneID], (agents[paneID]?.usage?.lastReplyAt ?? .distantPast) < picked.at else { return nil }
        return picked.alias
    }

    /// Claude has to be running in the chat to take a change.
    func canChangeModel(ofPane paneID: UUID) -> Bool { agents[paneID] != nil }

    func pickModel(_ alias: String, inPane paneID: UUID) {
        guard canChangeModel(ofPane: paneID) else { return }
        pick(model: alias, effort: nil, ai: .claude, inPane: paneID)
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
