import Foundation
import UsageCore

var failures = 0
func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok    \(name)" : "FAIL  \(name)")
    if !condition { failures += 1 }
}
func throwsService(_ body: () throws -> Void) -> Bool {
    do { try body(); return false } catch UsageError.service { return true } catch { return false }
}

let now = Date(timeIntervalSince1970: 1_767_306_600) // 2026-01-01 22:30 UTC
let utc = TimeZone(identifier: "UTC")!

// Codex
let codex = try CodexParser.parse(Data("""
{"id":2,"result":{"rateLimits":{"limitId":"codex","planType":"plus",
"primary":{"usedPercent":25,"windowDurationMins":300,"resetsAt":1767310000},
"secondary":{"usedPercent":40,"windowDurationMins":10080,"resetsAt":1767700000}},
"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":25}},
"extra":{"limitName":"Spark","primary":{"usedPercent":100,"windowDurationMins":1440,"resetsAt":null}}},
"rateLimitResetCredits":{"availableCount":2,"credits":[{"status":"available","title":"B","expiresAt":1767900000},{"status":"used","expiresAt":1767400000},{"status":"available","title":"A","expiresAt":1767800000}]}}}
""".utf8), now: now)
check(codex.windows.map(\.label) == ["5-hour limit", "Weekly limit", "1-day limit (Spark)"], "codex: labels, main limit not repeated")
check(codex.windows.map(\.remainingPercent) == [75, 60, 0], "codex: used becomes remaining")
check(codex.windows[1].resetsAt == Date(timeIntervalSince1970: 1_767_700_000), "codex: reset time")
check(codex.resetsLeft == 2 && codex.resets.map(\.label) == ["A", "B"], "codex: unspent resets, soonest expiry first")
check(throwsService { _ = try CodexParser.parse(Data(#"{"id":2,"error":{"message":"not signed in"}}"#.utf8)) }, "codex: error reply")

// Claude
let claude = try ClaudeParser.parse(Data("""
{"type":"control_response","response":{"subtype":"success","response":{"subscription_type":"max","rate_limits":{"limits":[
{"kind":"session","group":"session","percent":20,"resets_at":"2026-01-02T01:00:00+00:00"},
{"kind":"weekly_all","group":"weekly","percent":31,"percent_precise":30.5,"resets_at":"2026-01-06T12:00:00.123456+00:00"},
{"kind":"weekly_scoped","group":"weekly","percent":0,"resets_at":null,"scope":{"model":{"display_name":"Fable"}}}]}}}}
""".utf8), now: now)
check(claude.windows.map(\.label) == ["5-hour limit", "Weekly limit (all models)", "Weekly limit (Fable)"], "claude: labels")
check(claude.windows.map(\.remainingPercent) == [80, 69.5, 100], "claude: remaining")
check(claude.windows[1].resetsAt != nil && claude.windows[2].resetsAt == nil, "claude: fractional seconds and null reset")
let older = try ClaudeParser.parse(Data("""
{"response":{"subtype":"success","response":{"rate_limits":{"five_hour":null,"seven_day":{"utilization":31,"resets_at":"2026-01-06T12:00:00+00:00"}}}}}
""".utf8), now: now)
check(older.windows.count == 1 && older.windows[0].remainingPercent == 69, "claude: older reply without limits[]")
check(throwsService { _ = try ClaudeParser.parse(Data(#"{"response":{"subtype":"success","response":{"rate_limits":null}}}"#.utf8)) }, "claude: no subscription")

// Antigravity
let gemini = try AntigravityParser.parse(Data("""
{"command":{"data":{"banked_resets":[{"display_label":"Weekly","expire_time":"2026-01-09T12:00:00Z","remaining_count":2}],"groups":[{"buckets":[
{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.55,"reset_time":"2026-01-06T12:00:00Z"},
{"id":"gemini-5h","window":"5h","remaining_fraction":0.3049,"reset_time":"2026-01-02T01:00:00Z"}]},
{"buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":1}]}]}}}
""".utf8), now: now)
check(gemini.windows.map(\.id) == ["gemini-5h", "gemini-weekly"], "gemini: only the Gemini pool, short window first")
check(UsageFormat.percent(gemini.windows[0].remainingPercent) == "30%", "gemini: percent")
check(gemini.resetsLeft == 2 && gemini.resets.allSatisfy { $0.expiresAt != nil }, "gemini: banked resets")
check(claude.resetsLeft == nil, "claude: resets are unknown, not zero")
check(throwsService { _ = try AntigravityParser.parse(Data(#"{"status":"ERROR","error":"login"}"#.utf8)) }, "gemini: error reply")

// Formatting
check(UsageFormat.percent(94.9) == "94%" && UsageFormat.percent(100) == "100%", "percent rounds down")
check(UsageFormat.timeLeft(until: now + 5 * 86400 + 3 * 3600 + 59, now: now) == "5d 3h", "time left: days")
check(UsageFormat.timeLeft(until: now + 3660, now: now) == "1h 1m", "time left: hours")
check(UsageFormat.timeLeft(until: now + 61, now: now) == "1m 1s", "time left: minutes")
check(UsageFormat.timeLeft(until: now - 1, now: now) == nil, "time left: past")
check(UsageFormat.moment(now + 3600, now: now, timeZone: utc) == "today 11:30 PM", "moment: today")
check(UsageFormat.moment(now + 7200, now: now, timeZone: utc) == "tomorrow 12:30 AM", "moment: tomorrow")
check(UsageFormat.moment(now + 6 * 86400, now: now, timeZone: utc) == "Wed, Jan 7, 10:30 PM", "moment: later")

print(failures == 0 ? "All checks passed" : "\(failures) checks failed")
exit(failures == 0 ? 0 : 1)
