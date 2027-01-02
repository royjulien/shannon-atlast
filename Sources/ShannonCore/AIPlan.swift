import Foundation

/// The plan an AI runs on: what it's called, whose it is, and who can change it. Each AI's own app says so; Shannon
/// reads no sign-in, and knows neither the price nor the day it renews.
public struct AIPlan: Equatable, Sendable {
    /// Who can change it, and where.
    public enum Kind: Equatable, Sendable {
        /// Nothing is paid: there's only up.
        case free
        /// Yours: changed on the company's own page.
        case own
        /// A company's or a team's. `canChange` when you're the one who can.
        case team(canChange: Bool)
        /// Bought in a store's app, and changed there.
        case store(String)
    }

    /// As the company calls it: "Ultra", "Plus". Nil when its app doesn't say.
    public var name: String?
    public var email: String?
    public var kind: Kind

    public init(name: String?, email: String? = nil, kind: Kind = .own) { self.name = name; self.email = email; self.kind = kind }

    // MARK: Claude

    /// From what Claude Code knows of the account it's signed in to (`oauthAccount` in `~/.claude.json`, which holds no
    /// sign-in) and what `claude auth status` said. Only the same account's: that file can be older than the sign-in.
    public init?(claude status: ClaudeAccountStatus, state: Data?) {
        guard status.signedIn else { return nil }
        let root = state.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let all = root?["oauthAccount"] as? [String: Any]
        let same = all.flatMap { account in
            (account["emailAddress"] as? String).map { mine in status.email.map { $0.caseInsensitiveCompare(mine) == .orderedSame } ?? true } == true ? account : nil
        }
        // An API key's organization has neither.
        let word = status.plan ?? (same?["organizationType"] as? String).map { $0.replacing("claude_", with: "") }
        guard let word, !word.isEmpty else { return nil }
        // Ultra was Max's bigger size, and the command says "max" for both.
        let display = (same?["planDisplayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (word.lowercased() == "max" ? nil : Self.spoken(word))
        let kind: Kind = switch word.lowercased() {
        case "free": .free
        case "team", "enterprise":
            .team(canChange: ["admin", "owner", "primary_owner", "billing"].contains(same?["organizationRole"] as? String ?? ""))
        default:
            switch same?["billingType"] as? String {
            case let type? where type.contains("apple"): .store("Apple")
            case let type? where type.contains("google"): .store("Google Play")
            default: .own
            }
        }
        self.init(name: display, email: status.email ?? same?["emailAddress"] as? String, kind: kind)
    }

    // MARK: Codex

    /// What `codex app-server` is asked, a line each: who's signed in.
    public static let codexQuestion = """
        {"method":"initialize","id":0,"params":{"clientInfo":{"name":"shannon","title":"Shannon","version":"1"}}}
        {"method":"initialized","params":{}}
        {"method":"account/read","id":1,"params":{"refreshToken":false}}

        """

    /// Its answer, among the other lines it writes. Nil without one.
    public static func codexAnswer(in text: String) -> [String: Any]? {
        for line in text.split(separator: "\n") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  (object["id"] as? NSNumber)?.intValue == 1 else { continue }
            return object["result"] as? [String: Any] ?? [:]
        }
        return nil
    }

    /// Nil for an API key, which has no plan.
    public init?(codex text: String) {
        guard let account = Self.codexAnswer(in: text)?["account"] as? [String: Any], account["type"] as? String == "chatgpt" else { return nil }
        let word = (account["planType"] as? String ?? "").lowercased()
        let (name, kind): (String?, Kind) = switch word {
        case "", "unknown": (nil, .own)
        case "free": ("Free", .free)
        case "prolite": ("Pro", .own)
        // The company's own plans come in many, which its people never hear the names of.
        case _ where word.contains("business") || word == "team": ("Business", .team(canChange: false))
        case _ where word.hasPrefix("ent"): ("Enterprise", .team(canChange: false))
        case _ where word.hasPrefix("edu"): ("Edu", .team(canChange: false))
        default: (Self.spoken(word), .own)
        }
        self.init(name: name, email: account["email"] as? String, kind: kind)
    }

    // MARK: Grok

    /// From `grok usage --json`. Nil for an API key, or when it can't tell.
    public init?(grok json: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
        switch object["status"] as? String {
        case "ok":
            guard let name = object["plan"] as? String, !name.isEmpty else { self.init(name: nil); return }
            self.init(name: name, kind: name.caseInsensitiveCompare("free") == .orderedSame ? .free : name.lowercased().hasPrefix("team") ? .team(canChange: false) : .own)
        case "managedByTeam": self.init(name: "Team", kind: .team(canChange: false))
        default: return nil
        }
    }

    /// "pro_plus" as people would write it: "Pro Plus".
    static func spoken(_ word: String) -> String {
        word.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " }).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    // MARK: Saying it

    /// Which way it can go, for the plans known by name. Nil for the others: names come and go.
    private func ways(_ ai: AIProvider) -> String? {
        if kind == .free { return "a bigger plan" }
        let middle: Set<String>, top: Set<String>
        switch ai {
        case .claude: (middle, top) = (["pro", "max"], ["ultra"])
        case .openai: (middle, top) = (["go", "plus"], []) // Pro comes in several sizes, all called so
        case .grok: (middle, top) = (["plus", "premium", "super"], ["ultra"])
        case .antigravity, .google: return nil
        }
        let name = name?.lowercased() ?? ""
        return top.contains(name) ? "a smaller plan" : middle.contains(name) ? "a bigger or smaller plan" : nil
    }

    /// Under the AI's name in Settings: "Max plan, ana@home.example".
    public func line(_ ai: AIProvider) -> String {
        let plan = name.map { "\(ai == .openai ? "ChatGPT " : "")\($0) plan" } ?? (ai == .antigravity ? "Signed in with your Google account" : "Signed in with your plan")
        return [plan, email].compactMap(\.self).joined(separator: ", ")
    }

    /// You can change it yourself, as far as Shannon knows.
    public var isYoursToChange: Bool {
        switch kind { case .free, .own: true; case .team(let can): can; case .store: false }
    }

    /// How it's changed, in a sentence.
    public func how(_ ai: AIProvider) -> String {
        let site = Self.site(ai)
        switch kind {
        case .team(canChange: false): return "This is a team plan. Only its admin can change it, on \(site)."
        case .team: return "This is a team plan, and you can change it. You confirm it on \(site)."
        case .store(let store):
            return "You pay for this plan through \(store), so you change it there, in your subscriptions."
        case .free, .own:
            if let ways = ways(ai) { return "You can move to \(ways). You confirm it on \(site)." }
            return "You can change your plan on \(site). Nothing changes until you confirm it there."
        }
    }

    // MARK: Changing it

    /// The company's own page, where a plan is changed and paid for. Nil for an AI that has none.
    public static func page(_ ai: AIProvider, free: Bool) -> URL? {
        switch ai {
        case .claude: URL(string: "https://claude.ai/settings/billing")
        case .openai: URL(string: free ? "https://chatgpt.com/pricing" : "https://chatgpt.com/settings/account")
        case .grok: URL(string: "https://grok.com/dashboard/billing")
        case .antigravity: URL(string: "https://one.google.com/ai")
        case .google: nil
        }
    }

    public static func site(_ ai: AIProvider) -> String {
        switch ai {
        case .claude: "claude.ai"
        case .openai: "chatgpt.com"
        case .grok: "grok.com"
        case .antigravity, .google: "Google One"
        }
    }
}

extension PlanUsage {
    /// From `grok usage --json`: one limit, for a week or a month.
    public init?(grok json: Data, at: Date) {
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any], object["status"] as? String == "ok",
              let used = object["usedPercent"] as? NSNumber, used.doubleValue.isFinite, used.doubleValue >= 0 else { return nil }
        let resets = (object["resetsAt"] as? String).flatMap { try? Date.ISO8601FormatStyle().parse($0) }
        let kind: Limit.Kind = object["period"] as? String == "monthly" ? .other("monthly") : .week
        let more = object["payAsYouGo"] as? [String: Any]
        func dollars(_ key: String) -> String? { (more?[key] as? NSNumber).map { Self.money($0.doubleValue, "USD") } }
        let on = ["limited", "unlimited", "noPersonalLimit"].contains(more?["mode"] as? String ?? "")
        self.init(limits: [Limit(kind, percent: used.doubleValue, resetsAt: resets)],
                  credits: Credits(on: on, spent: dollars("usedCents"), cap: dollars("limitCents")), at: at)
    }
}
