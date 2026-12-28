import Foundation

/// Something Claude does on a schedule, here on this Mac: a new session in a project, started with the
/// routine's words, in Shannon's browser as that project's profile. It runs while Shannon is open; a time
/// missed while it was closed runs once when it opens again.
public struct Routine: Codable, Hashable, Sendable, Identifiable {
    public enum Repeat: String, Codable, CaseIterable, Sendable {
        case hourly, daily, weekdays, weekly
        /// As the browser tools say it.
        public var word: String { switch self { case .hourly: "hour"; case .daily: "day"; case .weekdays: "weekday"; case .weekly: "week" } }
    }

    public var id: UUID
    public var name: String
    /// What Claude is asked to do, each time.
    public var prompt: String
    /// The project it runs in; nil for your home folder.
    public var projectID: UUID?
    public var repeats: Repeat
    /// Local time. An hourly routine uses only the minute.
    public var hour: Int
    public var minute: Int
    /// For a weekly routine: 1 is Sunday, as in Calendar.
    public var weekday: Int
    public var paused: Bool
    public var created: Date
    public var lastRun: Date?
    /// The session its last run started.
    public var lastTab: UUID?
    /// Counts from here, not before: set when it's resumed or its time changes, so nothing it "missed" runs at once.
    public var startsFrom: Date?
    /// Why the last run couldn't start, if it couldn't.
    public var problem: String?
    /// The AI it runs with; nil is Claude.
    public var ai: AIProvider?
    /// Runs in the background only (a job for something else): its runs aren't listed in the sidebar,
    /// only under Scheduled, unless one needs you.
    public var hidesRuns: Bool?
    /// The browser profile it was made in, and runs in; nil: its project's.
    public var profile: String?

    public init(id: UUID = UUID(), name: String, prompt: String, projectID: UUID?, repeats: Repeat = .daily,
                hour: Int = 9, minute: Int = 0, weekday: Int = 2, paused: Bool = false, created: Date = Date()) {
        self.id = id; self.name = name; self.prompt = prompt; self.projectID = projectID; self.repeats = repeats
        self.hour = hour; self.minute = minute; self.weekday = weekday; self.paused = paused; self.created = created
    }

    /// When it runs, as the browser tools say it: "weekday" at "07:30", "week" on "monday". Returns what's wrong with
    /// it, for the AI, if something is.
    public mutating func set(every: String, time: String?, weekday day: String?) -> String? {
        let new: Repeat
        switch every.lowercased() {
        case "hour", "hourly": new = .hourly
        case "day", "daily": new = .daily
        case "weekday", "weekdays": new = .weekdays
        case "week", "weekly": new = .weekly
        default: return "every must be hour, day, weekday or week."
        }
        var at = (hour: 9, minute: 0)
        if let time, !time.isEmpty {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return "time must be HH:MM, 24-hour, like 07:30." }
            at = (parts[0], parts[1])
        }
        if new == .weekly, day != nil || repeats != .weekly {
            let names = Calendar(identifier: .gregorian).weekdaySymbols.map { $0.lowercased() }
            guard let day = day?.lowercased(), day.count >= 3, let i = names.firstIndex(where: { $0.hasPrefix(day.prefix(3)) }) else {
                return "A weekly routine needs weekday, like monday."
            }
            weekday = i + 1
        }
        (repeats, hour, minute) = (new, at.hour, at.minute)
        return nil
    }

    /// Takes what can be changed from `new`: how its runs went stays. A changed time counts from now: the new one
    /// isn't "missed" already.
    public mutating func edit(as new: Routine, now: Date = Date()) {
        if repeats != new.repeats || hour != new.hour || minute != new.minute || weekday != new.weekday { startsFrom = now }
        name = new.name; prompt = new.prompt; projectID = new.projectID; ai = new.ai; hidesRuns = new.hidesRuns; profile = new.profile
        repeats = new.repeats; hour = new.hour; minute = new.minute; weekday = new.weekday
    }

    /// The window a run goes in: one of its profile, whichever you're in. The one with its project's sessions before
    /// others, then those in `preferred`, in that order. Nil with no window of that profile: it gets one of its own, and
    /// is never listed in another profile's.
    public static func window(profile: String?, project: UUID?, in windows: [WindowLayout], preferred: [UUID] = [],
                              showing: (WindowLayout) -> String?) -> UUID? {
        func isHome(_ w: WindowLayout) -> Bool { project != nil && w.tabs.contains { $0.projectID == project && $0.routineID == nil } }
        let first = preferred.compactMap { id in windows.first { $0.id == id } } + windows.filter { !preferred.contains($0.id) }
        guard let profile else { return first.first?.id }
        let its = first.filter { showing($0) == profile }
        return (its.first(where: isHome) ?? its.first { !$0.isEmpty } ?? its.first)?.id
    }

    /// The first time it's due after `date`.
    public func next(after date: Date, calendar: Calendar = .current) -> Date {
        var parts = DateComponents()
        parts.minute = minute
        parts.second = 0
        switch repeats {
        case .hourly: break
        case .daily, .weekdays: parts.hour = hour
        case .weekly: parts.hour = hour; parts.weekday = weekday
        }
        var from = date
        let done = calendar.dateComponents([.hour, .minute], from: date)
        let passed = (done.hour ?? 0, done.minute ?? 0) >= (hour, minute)
        for _ in 0..<10 {
            guard let found = calendar.nextDate(after: from, matching: parts, matchingPolicy: .nextTime, direction: .forward) else { break }
            // A weekday routine skips Saturdays and Sundays.
            if repeats == .weekdays, calendar.isDateInWeekend(found) { from = found; continue }
            // When the clocks go back, 1:30 comes twice: once that day is enough.
            if repeats != .hourly, passed, calendar.isDate(found, inSameDayAs: date) { from = found; continue }
            return found
        }
        return date.addingTimeInterval(86_400)
    }

    /// Time to run: a time came since it last ran (or since it was made).
    public func isDue(now: Date, calendar: Calendar = .current) -> Bool {
        !paused && next(after: [lastRun, startsFrom, created].compactMap { $0 }.max()!, calendar: calendar) <= now
    }

    /// "Every day at 9:00 AM".
    public func schedule(calendar: Calendar = .current, locale: Locale = .current) -> String {
        var time: String {
            var c = DateComponents(); c.hour = hour; c.minute = minute
            let date = calendar.date(from: c) ?? Date()
            return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        }
        switch repeats {
        case .hourly: return minute == 0 ? "Every hour" : "Every hour at :\(String(format: "%02d", minute))"
        case .daily: return "Every day at \(time)"
        case .weekdays: return "Weekdays at \(time)"
        case .weekly:
            let names = calendar.standaloneWeekdaySymbols
            let day = names.indices.contains(weekday - 1) ? names[weekday - 1] : "Monday"
            return "Every \(day) at \(time)"
        }
    }
}

/// The runs of one routine that are still listed: one row in the sidebar, whose latest run is the one a click opens.
public struct RoutineRuns: Identifiable, Hashable, Sendable {
    /// The routine's.
    public let id: UUID
    public let latest: TerminalTab
    /// Newest first.
    public let earlier: [TerminalTab]
    public var all: [TerminalTab] { [latest] + earlier }

    /// `runs`, one entry per routine, in the order of `routines` (then those of routines that are gone): an entry keeps
    /// its place when its routine runs again. In `runs` the later one is the newer, unless they say when they ran.
    public static func grouped(_ runs: [TerminalTab], routines: [UUID]) -> [RoutineRuns] {
        var ids: [UUID] = [], its: [UUID: [TerminalTab]] = [:]
        for run in runs {
            guard let id = run.routineID else { continue }
            if its[id] == nil { ids.append(id) }
            its[id, default: []].append(run)
        }
        return (routines.filter { its[$0] != nil } + ids.filter { !routines.contains($0) }).compactMap { id in
            let newest = (its[id] ?? []).enumerated().sorted {
                ($0.element.ranAt ?? .distantPast, $0.offset) > ($1.element.ranAt ?? .distantPast, $1.offset)
            }.map(\.element)
            return newest.first.map { RoutineRuns(id: id, latest: $0, earlier: Array(newest.dropFirst())) }
        }
    }
}

/// A run whose session gave way to a later one of its routine: the conversation it was.
public struct EarlierRun: Codable, Hashable, Sendable, Identifiable {
    public var session: AgentSessionRef
    public var ranAt: Date?
    /// The file Chat read it from, when it was known (another AI's is Shannon's own copy).
    public var transcript: String?
    public var id: String { session.sessionID }

    /// Most kept: four days of every hour, three months of every day. The older ones are still in Search.
    public static let most = 100

    public init(session: AgentSessionRef, ranAt: Date?, transcript: String?) {
        self.session = session; self.ranAt = ranAt; self.transcript = transcript
        self.session.ended = nil
    }

    /// An answer on one line: its first with words in it, without the marks of a heading, a list or bold.
    public static func line(_ answer: [String]) -> String? {
        for line in answer.joined(separator: "\n").split(whereSeparator: \.isNewline) {
            let words = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "").drop { "#>-*•| \t".contains($0) }
            if words.contains(where: \.isLetter) { return String(words) }
        }
        return nil
    }

    /// What `latest` keeps once `runs` gave way to it: theirs and its own, each once, oldest first.
    public static func kept(_ runs: [EarlierRun]) -> [EarlierRun] {
        var seen = Set<String>()
        return Array(runs.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }.enumerated().sorted {
            ($0.element.ranAt ?? .distantPast, $0.offset) < ($1.element.ranAt ?? .distantPast, $1.offset)
        }.map(\.element).suffix(most))
    }
}

/// Reads and writes the routines, `routines.json` beside the layout.
public struct RoutineStore: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    public static func beside(_ layout: LayoutStore) -> RoutineStore {
        RoutineStore(url: layout.url.deletingLastPathComponent().appendingPathComponent("routines.json"))
    }

    public func load() -> [Routine] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Routine].self, from: data)) ?? []
    }

    public func save(_ routines: [Routine]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(routines).write(to: url, options: .atomic)
    }
}

/// A cron line (`30 22 * * 1-5`, in UTC as Claude's servers keep them) in words, in your own time.
public enum CronWords {
    /// "Weekdays at 6:30 PM", "Every day at 7:00 AM", "Every hour", or nil if it's not one of the usual ones.
    public static func describe(_ cron: String, timeZone: TimeZone = .current, locale: Locale = .current) -> String? {
        let fields = cron.split(separator: " ").map(String.init)
        guard fields.count == 5 else { return nil }
        guard fields[2] == "*", fields[3] == "*" else { return nil }
        guard let minutes = values(fields[0], 0...59), let hours = values(fields[1], 0...23), let days = values(fields[4], 0...7)
        else { return nil }
        let weekdays = Set(days.map { $0 % 7 })
        // Every N minutes, every hour, every N hours: the same whatever the zone.
        if minutes.count > 1 {
            guard hours.count == 24, weekdays.count == 7, let step = evenStep(minutes, in: 60) else { return nil }
            return "Every \(step) minutes"
        }
        if hours.count > 1 {
            if weekdays.count == 7, let step = evenStep(hours, in: 24) { return step == 1 ? "Every hour" : "Every \(step) hours" }
            // A few times a day: on which days, from the first one.
            guard let days = dayWords(weekdays, hour: hours[0], minute: minutes[0], timeZone: timeZone, locale: locale) else { return nil }
            return "\(days), \(hours.count) times a day"
        }
        guard let (localDays, time) = week(weekdays, hour: hours[0], minute: minutes[0], timeZone: timeZone, locale: locale) else { return nil }
        if localDays.count == 7 { return "Every day at \(time)" }
        if localDays == [1, 2, 3, 4, 5] { return "Weekdays at \(time)" }
        var named = Calendar(identifier: .gregorian); named.locale = locale
        let order = [1, 2, 3, 4, 5, 6, 0]
        let names = order.filter(localDays.contains).map { localDays.count == 1 ? named.standaloneWeekdaySymbols[$0] : named.shortWeekdaySymbols[$0] }
        return localDays.count == 1 ? "Every \(names[0]) at \(time)" : names.joined(separator: ", ") + " at \(time)"
    }

    /// Where a UTC time on some UTC weekdays (0 is Sunday) falls in your zone over one week: the days, and the time.
    private static func week(_ weekdays: Set<Int>, hour: Int, minute: Int, timeZone: TimeZone, locale: Locale) -> (Set<Int>, String)? {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        var local = Calendar(identifier: .gregorian); local.timeZone = timeZone
        let monday = utc.date(from: DateComponents(year: 2026, month: 1, day: 5))!
        var localDays = Set<Int>(), times = Set<String>()
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
        for d in 0..<7 {
            let day = utc.date(byAdding: .day, value: d, to: monday)!
            guard weekdays.contains(utc.component(.weekday, from: day) - 1) else { continue }
            let at = utc.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
            localDays.insert(local.component(.weekday, from: at) - 1)
            times.insert(at.formatted(style))
        }
        guard times.count == 1, let time = times.first else { return nil }
        return (localDays, time)
    }

    /// "Every day", "Weekdays", "Mon, Wed": the days only.
    private static func dayWords(_ weekdays: Set<Int>, hour: Int, minute: Int, timeZone: TimeZone, locale: Locale) -> String? {
        guard let (localDays, _) = week(weekdays, hour: hour, minute: minute, timeZone: timeZone, locale: locale) else { return nil }
        if localDays.count == 7 { return "Every day" }
        if localDays == [1, 2, 3, 4, 5] { return "Weekdays" }
        var named = Calendar(identifier: .gregorian); named.locale = locale
        let names = [1, 2, 3, 4, 5, 6, 0].filter(localDays.contains).map { localDays.count == 1 ? named.standaloneWeekdaySymbols[$0] + "s" : named.shortWeekdaySymbols[$0] }
        return names.joined(separator: ", ")
    }

    /// `*`, `5`, `1-5`, `*/15`, `0,30`, `9-17/2`.
    static func values(_ field: String, _ range: ClosedRange<Int>) -> [Int]? {
        var out = Set<Int>()
        for part in field.split(separator: ",") {
            let pieces = part.split(separator: "/", maxSplits: 1).map(String.init)
            let step = pieces.count == 2 ? Int(pieces[1]) : 1
            guard let step, step > 0 else { return nil }
            let span: ClosedRange<Int>
            if pieces[0] == "*" { span = range }
            else if let dash = pieces[0].firstIndex(of: "-") {
                guard let a = Int(pieces[0][..<dash]), let b = Int(pieces[0][pieces[0].index(after: dash)...]), a <= b,
                      range.contains(a), range.contains(b) else { return nil }
                span = a...b
            } else {
                guard let a = Int(pieces[0]), range.contains(a) else { return nil }
                span = pieces.count == 2 ? a...range.upperBound : a...a
            }
            out.formUnion(stride(from: span.lowerBound, through: span.upperBound, by: step))
        }
        return out.isEmpty ? nil : out.sorted()
    }

    /// 0, 15, 30, 45 → 15: evenly round the clock.
    private static func evenStep(_ values: [Int], in cycle: Int) -> Int? {
        guard values.count > 1 else { return nil }
        let step = values[1] - values[0]
        guard step > 0, cycle % step == 0, values.count == cycle / step,
              zip(values, values.dropFirst()).allSatisfy({ $1 - $0 == step }) else { return nil }
        return step
    }
}
