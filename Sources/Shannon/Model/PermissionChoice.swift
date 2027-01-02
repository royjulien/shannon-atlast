import Foundation
import ShannonCore

/// What a chat's AI may do without asking, changed from Chat the way its own app takes it: Claude Code
/// and Gemini CLI with Shift+Tab until their screen shows the mode, Codex and Grok with their commands.
extension AppModel {
    /// The mode it's in: a pick on its way, else what its screen shows, else what you picked last,
    /// else what its session file says.
    func permission(ofPane paneID: UUID, ai: AIProvider) -> String? {
        if let queued = queuedPermission[paneID] { return queued.id }
        if ai.cyclesPermissions, let session = sessions.existing(paneID), let shown = ai.permissionOnScreen(session.screenRows()) {
            return shown
        }
        let file = agents[paneID]?.transcriptPath.flatMap { conversationFeed($0).conversation.permissionMode }
        if let picked = pickedPermission[paneID], file == nil || ai != .openai { return picked.id }
        return file
    }

    /// Sent at once when it can take it; held while it answers (or asks you something) and sent the
    /// moment it's done. Claude Code and Gemini CLI take Shift+Tab mid-answer too, but not over a question.
    func pickPermission(_ id: String, ai: AIProvider, inPane paneID: UUID) {
        permissionTrouble[paneID] = nil
        queuedPermission[paneID] = (ai, id)
        let status = agents[paneID]?.status ?? .idle
        if status == .idle || (ai.cyclesPermissions && status == .busy && !asksSomething(paneID)) { applyQueuedPermission(paneID) }
    }

    func permissionWaits(inPane paneID: UUID) -> Bool { queuedPermission[paneID] != nil }

    func applyQueuedPermission(_ paneID: UUID) {
        guard let (ai, id) = queuedPermission[paneID] else { return }
        if ai.cyclesPermissions {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let reached = await self.cyclePermission(to: id, ai: ai, inPane: paneID)
                self.queuedPermission[paneID] = nil
                if reached { self.pickedPermission[paneID] = (id, .now) } else {
                    let name = ai.permissions.first { $0.id == id }?.name ?? id
                    self.permissionTrouble[paneID] = "“\(name)” isn’t available in this session."
                }
            }
        } else {
            queuedPermission[paneID] = nil
            let current = permission(ofPane: paneID, ai: ai)
            pickedPermission[paneID] = (id, .now)
            guard id != current, let command = ai.permissionCommand(id, from: current) else { return }
            send(command, toPane: paneID, pressReturn: true, focus: false)
        }
    }

    /// Presses its key until the screen shows `target`, one press at a time, each read back; stops
    /// when the modes come round again without it (one this session doesn't offer).
    private func cyclePermission(to target: String, ai: AIProvider, inPane paneID: UUID) async -> Bool {
        var seen: [String] = []
        for _ in 0..<8 {
            guard let session = sessions.existing(paneID), let now = ai.permissionOnScreen(session.screenRows()) else { return false }
            if now == target { return true }
            if seen.contains(now) { return false }
            seen.append(now)
            session.view.send(txt: ai.permissionKey(from: now, to: target))
            // Until the screen shows the next mode, at most a second.
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(50))
                if let after = ai.permissionOnScreen(session.screenRows()), after != now { break }
            }
        }
        return false
    }
}
