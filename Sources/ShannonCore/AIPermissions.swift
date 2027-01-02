import Foundation

/// What an AI may do without asking you, as its own app names the choices.
public struct AIPermission: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    /// It acts without asking you first.
    public let risky: Bool

    public init(_ id: String, _ name: String, _ detail: String, risky: Bool = false) {
        self.id = id; self.name = name; self.detail = detail; self.risky = risky
    }
}

extension AIProvider {
    /// Its choices, the most careful first. Each app takes a change in a running session its own way:
    /// Claude Code, Antigravity and Gemini CLI with Shift+Tab (read back off their screen), Codex with `/permissions`,
    /// Grok with `/always-approve` and `/auto-review`.
    public var permissions: [AIPermission] {
        switch self {
        case .claude: [
            AIPermission("default", "Ask first", "Asks before it edits files or runs commands"),
            AIPermission("acceptEdits", "Accept edits", "Edits files on its own; asks before commands"),
            AIPermission("plan", "Plan first", "Reads and makes a plan; changes nothing"),
            AIPermission("auto", "Auto", "Goes ahead with what’s safe; asks about the rest"),
            AIPermission("bypassPermissions", "Never ask", "Does everything without asking", risky: true),
        ]
        case .openai: [
            AIPermission("read-only", "Read only", "Reads your files; asks before any change"),
            AIPermission("ask", "Ask first", "Works in this folder; asks before going outside it"),
            AIPermission("auto-review", "Approve for me", "A reviewer approves what’s safe; asks about the rest"),
            AIPermission("full-access", "Full access", "Edits anything and uses the internet without asking", risky: true),
        ]
        case .grok: [
            AIPermission("ask", "Ask first", "Asks before it edits files or runs commands"),
            AIPermission("auto-review", "Auto-review", "Goes ahead with what’s safe; asks about the rest"),
            AIPermission("always-approve", "Always approve", "Does everything without asking", risky: true),
        ]
        case .antigravity: [
            AIPermission("default", "Ask first", "Edits files in this folder; asks before commands"),
            AIPermission("acceptEdits", "Accept edits", "Edits files on its own; asks before commands"),
            AIPermission("plan", "Plan first", "Reads and makes a plan; changes nothing"),
        ]
        case .google: [
            AIPermission("default", "Ask first", "Asks before it edits files or runs commands"),
            AIPermission("autoEdit", "Accept edits", "Edits files on its own; asks before commands"),
            AIPermission("plan", "Plan first", "Reads and makes a plan; changes nothing"),
            AIPermission("yolo", "Never ask", "Does everything without asking", risky: true),
        ]
        }
    }

    /// Changed by pressing keys until its screen shows the mode (Claude Code, Antigravity, Gemini CLI).
    public var cyclesPermissions: Bool { self == .claude || self == .google || self == .antigravity }

    /// The command its prompt takes for `id`, given the mode it's in (Codex, Grok).
    public func permissionCommand(_ id: String, from current: String?) -> String? {
        switch (self, id) {
        case (.openai, "read-only"): "/permissions :read-only --approval-policy=on-request --reviewer=user"
        case (.openai, "ask"): "/permissions :workspace --approval-policy=on-request --reviewer=user"
        case (.openai, "auto-review"): "/permissions :workspace --approval-policy=on-request --reviewer=auto_review"
        case (.openai, "full-access"): "/permissions :danger-full-access --approval-policy=never --reviewer=user"
        // `/auto-review` toggles it (and leaves always-approve for it); `/always-approve off` leaves that.
        case (.grok, "ask"): current == "auto-review" ? "/auto-review" : "/always-approve off"
        case (.grok, "auto-review"): current == "auto-review" ? nil : "/auto-review"
        case (.grok, "always-approve"): "/always-approve on"
        default: nil
        }
    }

    /// Codex's mode, from what its session file says it runs with.
    public static func codexPermission(profile: String?, reviewer: String?) -> String? {
        switch profile {
        case ":read-only": "read-only"
        case ":danger-full-access": "full-access"
        case ":workspace": reviewer == "auto_review" ? "auto-review" : "ask"
        default: nil
        }
    }

    /// The mode its screen shows under its message box; nil when that isn't on screen.
    public func permissionOnScreen(_ rows: [String]) -> String? {
        switch self {
        case .claude:
            // Claude Code's box: a rule, "❯ …", a rule; its mode is on the rows under it
            // ("⏵⏵ accept edits on (shift+tab to cycle)"), nothing there when it asks first.
            guard let prompt = rows.indices.last(where: { i in
                i > 0 && rows[i].trimmingCharacters(in: .whitespaces).hasPrefix("❯") && rows[i - 1].contains("──")
            }) else { return nil }
            let footer = rows[(prompt + 1)...].joined(separator: " ").lowercased()
            if footer.contains("bypass permissions") { return "bypassPermissions" }
            if footer.contains("accept edits on") { return "acceptEdits" }
            if footer.contains("plan mode") { return "plan" }
            if footer.contains("auto mode") { return "auto" }
            if footer.contains("don't ask") || footer.contains("don’t ask") { return "dontAsk" }
            return "default"
        case .antigravity:
            // Under its field, beside the model: "accept-edits · Gemini 4 Neon · high"; only the model when it asks first.
            guard AIScreen.antigravityField(rows) != nil, let footer = rows.last(where: { !$0.allSatisfy(\.isWhitespace) }),
                  let right = footer.range(of: "   ", options: .backwards) else { return nil }
            return switch footer[right.upperBound...].split(separator: " ").first { case "accept-edits": "acceptEdits"; case "plan": "plan"; case "auto": "auto"; default: "default" }
        case .google:
            // Gemini CLI's footer: "auto-accept edits shift+tab to plan", "plan shift+tab to manual",
            // "YOLO ctrl+y", or "shift+tab to accept edits" when it asks first.
            let footer = rows.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.suffix(6).joined(separator: " ")
            if footer.contains("auto-accept edits") { return "autoEdit" }
            if footer.contains("YOLO") { return "yolo" }
            if footer.lowercased().contains("to manual") { return "plan" }
            if footer.lowercased().contains("to accept edits") { return "default" }
            return nil
        case .openai, .grok:
            return nil
        }
    }

    /// The key that moves it on: Shift+Tab, or Gemini's Ctrl+Y in and out of YOLO.
    public func permissionKey(from current: String, to target: String) -> String {
        if self == .google, current == "yolo" || target == "yolo" { return "\u{19}" }
        return "\u{1b}[Z"
    }
}
