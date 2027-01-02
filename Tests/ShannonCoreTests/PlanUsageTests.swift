import Foundation
import Testing
@testable import ShannonCore

@Suite struct PlanUsageTests {
    private let now = ISO8601DateFormatter().date(from: "2026-12-02T18:00:00Z")!

    /// As Claude Code answers `/usage` with `--output-format stream-json`, with a limit it doesn't have yet.
    private func stream(_ rates: String) -> String {
        """
        {"type":"system","subtype":"init","session_id":"0"}
        {"type":"assistant","message":{"model":"<synthetic>","role":"assistant","content":[{"type":"text","text":"Current week (all models): 78% used"}]},"usage_report":{"session":{"total_cost_usd":0},"rate_limits":\(rates)}}
        {"type":"result","subtype":"success","result":"Last 24h\\n  72%  Start fresh when you switch tasks"}
        """
    }

    private func rates(session: Int = 12, week: Int = 40, severity: String = "normal", extra: String = "null") -> String {
        """
        {"limits":[
        {"kind":"session","group":"session","percent":\(session),"resets_at":"2026-12-02T20:10:00+00:00","scope":null,"severity":"normal","is_active":false},
        {"kind":"weekly_all","group":"weekly","percent":\(week),"resets_at":"2026-12-05T18:00:00.395273+00:00","scope":null,"severity":"\(severity)","is_active":true},
        {"kind":"weekly_scoped","group":"weekly","percent":91,"resets_at":"2026-12-05T18:00:00+00:00","scope":{"model":{"display_name":"Fable"},"surface":null},"severity":"critical","is_active":false},
        {"kind":"monthly_new","group":"monthly","percent":5,"resets_at":null,"scope":null,"severity":"normal","is_active":false}
        ],"extra_usage":\(extra)}
        """.replacingOccurrences(of: "\n", with: "")
    }

    private func claude(_ rates: String) -> PlanUsage? { PlanUsage(claudeStream: stream(rates), at: now) }

    @Test func readsClaudesReport() throws {
        let usage = try #require(claude(rates(extra: #"{"is_enabled":true,"monthly_limit":50000,"used_credits":7550,"utilization":15,"currency":"USD"}"#)))
        #expect(usage.limits.map(\.name) == ["5-hour limit", "weekly limit", "weekly Fable limit", "monthly limit"])
        #expect(usage.limits.map(\.percent) == [12, 40, 91, 5])
        #expect(usage.limits.map(\.level) == [.normal, .normal, .critical, .normal])
        #expect(usage.limits[1].resetsAt.map { abs($0.timeIntervalSince(now) - 3 * 86_400) < 1 } == true)
        #expect(usage.credits.on && usage.credits.spent?.contains("75.50") == true && usage.credits.cap?.contains("500") == true)
    }

    @Test func noReportSaysNothing() {
        // Signed out, a lapsed plan, a service that didn't answer: never a number read from the tips.
        #expect(claude("null") == nil)
        #expect(claude(#"{"limits":null,"extra_usage":null}"#) == nil)
        #expect(claude(#"{"limits":[]}"#) == nil)
        #expect(claude(#"{"limits":[{"kind":"session","percent":null},{"kind":"weekly_all","percent":true}]}"#) == nil)
        #expect(PlanUsage(claudeStream: "Current week (all models): 40% used", at: now) == nil)
        #expect(PlanUsage(claudeStream: "", at: now) == nil)
    }

    @Test func showsTheWeekUnlessAnotherIsCloser() throws {
        let usage = try #require(claude(rates()))
        #expect(usage.line(model: "claude-opus-5-6", now: now)?.text.hasPrefix("40% used · resets in ") == true)
        #expect(usage.line(model: "claude-opus-5-6", now: now)?.level == .normal)
        // A model's own limit counts only in a chat with that model.
        let fable = usage.line(model: "claude-fable-5-2", now: now)
        #expect(fable?.text.hasPrefix("91% of weekly Fable limit used") == true && fable?.level == .critical)
        let session = try #require(claude(rates(session: 82))).line(model: nil, now: now)
        // The service's own reading, whatever the number.
        #expect(session?.text.hasPrefix("40% used · resets in ") == true)
        let graded = PlanUsage(limits: [.init(.hours(5), percent: 82, resetsAt: now + 7800), .init(.week, percent: 40)], at: now)
        #expect(graded.line(model: nil, now: now)?.text == "82% of 5-hour limit used · resets in 2h 10m")
    }

    @Test func countsDownToTheReset() {
        func text(_ seconds: TimeInterval?) -> String? {
            PlanUsage(limits: [.init(.week, percent: 12.9, resetsAt: seconds.map { now + $0 })], at: now).line(model: nil, now: now)?.text
        }
        let h = 3600.0, m = 60.0
        for (left, words) in [(76 * h, "3 days"), (95 * h, "4 days"), (25 * h, "1 day"), (24 * h, "1 day"), (23.6 * h, "1 day"), (23 * h, "23 hours"),
                              (5 * h + m, "5 hours"), (3 * h, "3 hours"), (3 * h - m, "2h 59m"), (2 * h, "2h"), (61 * m, "1h 1m"), (45 * m, "45m"), (30, "1m")] {
            #expect(text(left) == "12% used · resets in \(words)")
        }
        #expect(text(nil) == "12% used")
    }

    @Test func pastALimitItSaysWhetherYouPay() throws {
        let stops = try #require(claude(rates(week: 100))?.line(model: nil, now: now))
        #expect(stops.text.hasPrefix("Weekly limit reached · resets") && stops.level == .critical)
        let off = #"{"is_enabled":false,"monthly_limit":50000,"used_credits":50000,"currency":"USD"}"#
        #expect(try #require(claude(rates(week: 100, extra: off))?.line(model: nil, now: now)).short == "Limit reached")
        let pays = #"{"is_enabled":true,"monthly_limit":null,"used_credits":1200,"currency":"USD"}"#
        let line = try #require(claude(rates(session: 100, week: 100, extra: pays))?.line(model: nil, now: now))
        #expect(line.text.hasPrefix("Past the weekly limit · now on paid credits (") && line.text.contains("12.00 this month"))
        // Credits on, and nothing reached: not paying.
        #expect(try #require(claude(rates(extra: pays))?.line(model: nil, now: now)).text.hasPrefix("40% used · resets in "))
    }

    @Test func tellsWhetherItLastsTheWeek() {
        func week(_ percent: Double, daysGone: Double) -> PlanUsage {
            PlanUsage(limits: [.init(.week, percent: percent, resetsAt: now + (7 - daysGone) * 86_400)], at: now)
        }
        #expect(week(40, daysGone: 4).limits[0].runsOut(now: now) == nil)
        #expect(week(40, daysGone: 4).outlook(now: now) == "At this pace you’re good for the week.")
        // 60% in three days: two more days, and four to go.
        let out = week(60, daysGone: 3).limits[0].runsOut(now: now)
        #expect(out.map { abs($0.timeIntervalSince(now) - 2 * 86_400) < 1 } == true)
        #expect(week(60, daysGone: 3).line(model: nil, now: now)?.text.hasPrefix("60% used · resets in 4 days · at this pace, runs out ") == true)
        #expect(week(60, daysGone: 3).line(model: nil, now: now)?.medium == "60% used · resets in 4 days")
        // Too early to tell, or used up already.
        #expect(week(15, daysGone: 0.3).outlook(now: now) == nil)
        #expect(week(100, daysGone: 3).outlook(now: now) == nil)
        // One busy first day isn't a pace, until it's a fifth of the week's.
        #expect(week(19, daysGone: 1).limits[0].runsOut(now: now) == nil)
    }

    @Test func aLimitThatStartedOverIsUnknown() {
        let usage = PlanUsage(limits: [.init(.hours(5), percent: 99, resetsAt: now - 60), .init(.week, percent: 40, resetsAt: now + 86_400 * 3)], at: now - 3600)
        #expect(usage.isPast(now: now))
        #expect(usage.line(model: nil, now: now)?.text == "40% used · resets in 3 days")
        #expect(!usage.isPast(now: now - 120))
    }

    @Test func readsChatGPTsFromItsFile() throws {
        let line = #"{"timestamp":"2026-12-02T17:00:00.000Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"codex","limit_name":null,"primary":{"used_percent":16.0,"window_minutes":300,"resets_at":1796241600},"secondary":{"used_percent":100.0,"window_minutes":10080,"resets_at":1796500800},"credits":{"has_credits":true,"unlimited":false,"balance":"12"},"plan_type":"plus"}}}"#
        var mirror = AIMirror(ai: .openai)
        _ = mirror.lines(from: line)
        let plan = try #require(mirror.plan)
        #expect(plan.limits.map(\.name) == ["5-hour limit", "weekly limit"])
        #expect(plan.at == now - 3600)
        #expect(plan.line(model: "gpt-6", now: now)?.text == "Past the weekly limit · now on paid credits")
        // Another limit than the plan's leaves it as it was.
        _ = mirror.lines(from: line.replacingOccurrences(of: #""limit_id":"codex""#, with: #""limit_id":"premium""#).replacingOccurrences(of: "100.0", with: "3.0"))
        #expect(mirror.plan == plan)
    }

    @Test func moneyIsInTheSmallestUnit() {
        #expect(PlanUsage.money(7550, "USD").contains("75.50"))
        #expect(PlanUsage.money(7550, "JPY").contains("7") && !PlanUsage.money(7550, "JPY").contains("75.5"))
    }
}
