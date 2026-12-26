import Foundation

/// How much of a subscription is used, and what happens when it runs out: Claude stops, or goes on with paid
/// credits. Claude's comes from Claude Code's own `/usage` report, ChatGPT's from what its app writes in each
/// chat's file; both are the service's own numbers, and nothing here reads a sign-in.
public struct PlanUsage: Equatable, Sendable {
    public struct Limit: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            /// The one that starts over every few hours.
            case hours(Int)
            case week
            /// A weekly limit of one model's own.
            case weekOf(String)
            case other(String)
        }
        public enum Level: Int, Comparable, Sendable {
            case normal, warning, critical
            public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        }

        public var kind: Kind
        public var percent: Double
        public var resetsAt: Date?
        /// As the service grades it, where it does.
        public var level: Level

        public init(_ kind: Kind, percent: Double, resetsAt: Date? = nil, level: Level? = nil) {
            self.kind = kind; self.percent = percent; self.resetsAt = resetsAt
            self.level = max(level ?? (percent >= 90 ? .critical : percent >= 75 ? .warning : .normal), percent >= 100 ? .critical : .normal)
        }

        public var isReached: Bool { percent >= 100 }

        /// "weekly limit", "5-hour limit", "weekly Fable limit".
        public var name: String {
            switch kind {
            case .hours(let hours): "\(hours)-hour limit"
            case .week: "weekly limit"
            case .weekOf(let model): "weekly \(model) limit"
            case .other(let name): "\(name) limit"
            }
        }

        public var title: String { name.prefix(1).uppercased() + name.dropFirst() }

        /// When it runs out if you go on as you have since it last started over, if that's before it starts over
        /// again. Only for a weekly limit, and only once there's a day and a fifth of it to go by.
        public func runsOut(now: Date) -> Date? {
            guard let elapsed = elapsed(now: now), percent >= 20, !isReached, let resetsAt else { return nil }
            let out = now.addingTimeInterval((100 - percent) * elapsed / percent)
            return out < resetsAt.addingTimeInterval(-6 * 3600) ? out : nil
        }

        /// Since the week began, once that says something.
        fileprivate func elapsed(now: Date) -> TimeInterval? {
            switch kind { case .week, .weekOf: break; default: return nil }
            guard let resetsAt, case let elapsed = 7 * 86_400 - resetsAt.timeIntervalSince(now), elapsed >= 86_400 else { return nil }
            return elapsed
        }
    }

    /// Paid use past the limits.
    public struct Credits: Equatable, Sendable {
        /// They pay once a limit is reached. Off: nothing past the limits is charged, or answered.
        public var on: Bool
        public var spent: String?
        public var cap: String?

        public init(on: Bool, spent: String? = nil, cap: String? = nil) { self.on = on; self.spent = spent; self.cap = cap }
    }

    public var limits: [Limit]
    public var credits: Credits
    public var at: Date

    public init(limits: [Limit], credits: Credits = Credits(on: false), at: Date) {
        self.limits = limits; self.credits = credits; self.at = at
    }

    // MARK: Reading

    /// From `claude -p --output-format stream-json /usage`: the report on the message that answers it. Nil without
    /// one: signed out, an API key, an older Claude Code, or the service didn't answer.
    public init?(claudeStream text: String, at: Date) {
        for line in text.split(separator: "\n") where line.contains("\"usage_report\"") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let report = object["usage_report"] as? [String: Any],
                  let rates = report["rate_limits"] as? [String: Any],
                  let rows = rates["limits"] as? [[String: Any]] else { continue }
            let limits = rows.compactMap(Self.claudeLimit)
            guard !limits.isEmpty else { continue }
            self.init(limits: limits, credits: Self.claudeCredits(rates["extra_usage"] as? [String: Any]), at: at)
            return
        }
        return nil
    }

    private static func claudeLimit(_ row: [String: Any]) -> Limit? {
        guard let kind = row["kind"] as? String, let percent = number(row["percent"]) else { return nil }
        let scope = row["scope"] as? [String: Any]
        let scoped = ["model", "surface"].lazy.compactMap { (scope?[$0] as? [String: Any])?["display_name"] as? String }.first
        let level: Limit.Level? = switch row["severity"] as? String {
        case "normal": .normal
        case "warning": .warning
        case "critical": .critical
        default: nil
        }
        let named: Limit.Kind = switch kind {
        case "session": .hours(5)
        case "weekly_all": .week
        default: scoped.map(Limit.Kind.weekOf) ?? .other((row["group"] as? String ?? kind).replacingOccurrences(of: "_", with: " "))
        }
        return Limit(named, percent: percent, resetsAt: (row["resets_at"] as? String).flatMap(date), level: level)
    }

    private static func claudeCredits(_ extra: [String: Any]?) -> Credits {
        guard let extra else { return Credits(on: false) }
        let currency = extra["currency"] as? String ?? "USD"
        return Credits(on: extra["is_enabled"] as? Bool ?? false,
                       spent: number(extra["used_credits"]).map { money($0, currency) },
                       cap: number(extra["monthly_limit"]).map { money($0, currency) })
    }

    /// From a `token_count` in one of Codex's chat files. Nil for another limit than the plan's own.
    public init?(codex rates: [String: Any], at: Date) {
        if let id = rates["limit_id"] as? String, id != "codex" { return nil }
        let limits = ["primary", "secondary"].compactMap { key -> Limit? in
            guard let window = rates[key] as? [String: Any], let percent = Self.number(window["used_percent"]) else { return nil }
            let minutes = Int(Self.number(window["window_minutes"]) ?? 0)
            let kind: Limit.Kind = switch minutes {
            case 10_080: .week
            case 40_320...: .other("monthly")
            case 2_880...: .other("\(minutes / 1_440)-day")
            case 60...: .hours(minutes / 60)
            default: .other("usage")
            }
            return Limit(kind, percent: percent, resetsAt: Self.number(window["resets_at"]).map { Date(timeIntervalSince1970: $0) })
        }
        guard !limits.isEmpty else { return nil }
        let credits = rates["credits"] as? [String: Any]
        let on = credits?["has_credits"] as? Bool == true || credits?["unlimited"] as? Bool == true
        self.init(limits: limits, credits: Credits(on: on), at: at)
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite, number.doubleValue >= 0 else { return nil }
        return number.doubleValue
    }

    private static func date(_ text: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
    }

    /// The service counts in the currency's smallest unit: cents, or yen.
    static func money(_ minor: Double, _ currency: String) -> String {
        let format = NumberFormatter()
        format.numberStyle = .currency
        format.currencyCode = currency
        return format.string(from: (minor / pow(10, Double(format.maximumFractionDigits))) as NSNumber) ?? "\(minor)"
    }

    // MARK: Saying it

    /// Without the limits that have started over since: what's used of those isn't known yet.
    public func current(now: Date) -> [Limit] { limits.filter { $0.resetsAt.map { $0 > now } ?? true } }

    /// Whether a limit started over since these numbers came in.
    public func isPast(now: Date) -> Bool { current(now: now).count < limits.count }

    /// The one to show for a chat with this model: the week's, unless another is closer to stopping it.
    public func headline(model: String?, now: Date) -> Limit? {
        let applies = current(now: now).filter {
            guard case .weekOf(let name) = $0.kind else { return true }
            return model?.localizedCaseInsensitiveContains(name) == true
        }
        // Several reached: it stops until the last of them starts over.
        if let reached = applies.filter(\.isReached).max(by: { ($0.resetsAt ?? .distantFuture) < ($1.resetsAt ?? .distantFuture) }) { return reached }
        if let close = applies.filter({ $0.level > .normal }).max(by: { $0.percent < $1.percent }) { return close }
        return applies.first { $0.kind == .week } ?? applies.first
    }

    /// The line under the message field: whole, without the pace, and for where there's little room.
    public struct Line: Equatable, Sendable {
        public var text: String
        public var medium: String
        public var short: String
        public var level: Limit.Level
    }

    public func line(model: String?, now: Date) -> Line? {
        guard let limit = headline(model: model, now: now) else { return nil }
        let resets = limit.resetsAt.map { " · resets in \(Self.left(until: $0, now: now))" } ?? ""
        if limit.isReached {
            if credits.on {
                let past = "Past the \(limit.name) · now on paid credits"
                return Line(text: past + (credits.spent.map { " (\($0) this month)" } ?? ""), medium: past,
                            short: "On paid credits", level: .critical)
            }
            let reached = "\(limit.title) reached" + resets
            return Line(text: reached, medium: reached, short: "Limit reached", level: .critical)
        }
        let used = "\(Int(limit.percent.rounded(.down)))%"
        // The week's is the usual one: only another is named.
        let medium = (limit.kind == .week ? "\(used) used" : "\(used) of \(limit.name) used") + resets
        let pace = limit.runsOut(now: now).map { " · at this pace, runs out \(Self.day($0, now: now))" } ?? ""
        return Line(text: medium + pace, medium: medium, short: "\(used) used", level: limit.level)
    }

    /// Whether it lasts, for the week's limit; nil while it's too early to tell.
    public func outlook(now: Date) -> String? {
        guard let week = current(now: now).first(where: { $0.kind == .week }), !week.isReached else { return nil }
        if let out = week.runsOut(now: now) { return "At this pace the week’s limit runs out \(Self.day(out, now: now)), before it resets." }
        return week.elapsed(now: now) == nil ? nil : "At this pace you’re good for the week."
    }

    /// As exact as it's close: "3 days", "5 hours", then from three hours on "2h 10m", "45m".
    static func left(until date: Date, now: Date) -> String {
        func some(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
        let minutes = max(1, Int(date.timeIntervalSince(now)) / 60), hours = (minutes + 30) / 60
        if hours >= 24 { return some((minutes + 720) / 1440, "day") }
        if minutes >= 180 { return some(hours, "hour") }
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h" + (minutes % 60 == 0 ? "" : " \(minutes % 60)m")
    }

    /// "in 5 hours" within a day, then "Fri 3 PM".
    public static func when(_ date: Date, now: Date) -> String {
        if date.timeIntervalSince(now) < 86_400 { return "in " + left(until: date, now: now) }
        return date.formatted(.dateTime.weekday(.abbreviated).hour())
    }

    static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let next = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: next) { return "tomorrow" }
        return date.formatted(.dateTime.weekday(.wide))
    }
}
