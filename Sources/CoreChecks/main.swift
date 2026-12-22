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
check(codex.windows.map(\.fullLabel) == ["5-hour", "Weekly", "Spark, 1-day"], "codex: labels, main limit not repeated")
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
check(claude.windows.map(\.fullLabel) == ["5-hour", "Weekly, All models", "Weekly, Fable"], "claude: labels")
check(claude.windows.map(\.remainingPercent) == [80, 69, 100], "claude: same whole number as /usage")
check(claude.windows[1].resetsAt != nil && claude.windows[2].resetsAt == nil, "claude: fractional seconds and null reset")
let older = try ClaudeParser.parse(Data("""
{"response":{"subtype":"success","response":{"rate_limits":{"five_hour":null,"seven_day":{"utilization":31,"resets_at":"2026-01-06T12:00:00+00:00"}}}}}
""".utf8), now: now)
check(older.windows.count == 1 && older.windows[0].remainingPercent == 69, "claude: older reply without limits[]")
check(throwsService { _ = try ClaudeParser.parse(Data(#"{"response":{"subtype":"success","response":{"rate_limits":null}}}"#.utf8)) }, "claude: no subscription")

// Antigravity
let gemini = try AntigravityParser.parse(Data("""
{"command":{"data":{"banked_resets":[{"display_label":"Weekly","expire_time":"2026-01-09T12:00:00Z","remaining_count":2}],"groups":[{"name":"Gemini Models","buckets":[
{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.8972021,"reset_time":"2026-01-06T12:00:00Z"},
{"id":"gemini-5h","window":"5h","remaining_fraction":0.7693125,"reset_time":"2026-01-02T01:00:00Z"}]},
{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":1}]}]}}}
""".utf8), now: now)
check(gemini.windows.map(\.id) == ["gemini-5h", "gemini-weekly", "3p-weekly"], "gemini: both pools, short window first")
check(gemini.windows.map(\.group) == ["Gemini models", "Gemini models", "Claude and GPT models"], "gemini: pool names")
check(gemini.windows.map { UsageFormat.percent($0.remainingPercent) } == ["77%", "90%", "100%"], "gemini: rounds like agy")
check(gemini.windows[2].resetsAt == nil, "gemini: unused limit has no reset time")
check(gemini.resetsLeft == 2 && gemini.resets.allSatisfy { $0.expiresAt != nil }, "gemini: banked resets")
check(claude.resetsLeft == nil, "claude: resets are unknown, not zero")
check(throwsService { _ = try AntigravityParser.parse(Data(#"{"status":"ERROR","error":"login"}"#.utf8)) }, "gemini: error reply")

// Formatting
check(UsageFormat.percent(76.93) == "77%" && UsageFormat.percent(89.72) == "90%" && UsageFormat.percent(76.4) == "76%", "percent rounds to nearest")
func shownByGemini(_ fraction: String) throws -> String {
    let reply = #"{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"x","window":"5h","remaining_fraction":\#(fraction)}]}]}}}"#
    return UsageFormat.percent(try AntigravityParser.parse(Data(reply.utf8)).windows[0].remainingPercent)
}
// These fractions have no binary rounding error, so they land exactly on half a point.
check(try ["0.125", "0.375", "0.625", "0.875"].map(shownByGemini) == ["13%", "38%", "63%", "88%"], "percent: exact halves round up")
check(try ["0.12499", "0.12501"].map(shownByGemini) == ["12%", "13%"], "percent: just below and above a half")
check(try ["0.004", "0.005", "0.995", "1"].map(shownByGemini) == ["0%", "1%", "100%", "100%"], "percent: ends of the range")
check(UsageFormat.resetsLeft(gemini) == "2 resets left" && UsageFormat.resetsLeft(claude) == "Resets left", "resets: count or unknown")
check(UsageFormat.timeLeft(until: now + 5 * 86400 + 3 * 3600 + 59, now: now) == "5d 3h", "time left: days")
check(UsageFormat.timeLeft(until: now + 3660, now: now) == "1h 1m", "time left: hours")
check(UsageFormat.timeLeft(until: now + 61, now: now) == "1m 1s", "time left: minutes")
check(UsageFormat.timeLeft(until: now - 1, now: now) == nil, "time left: past")
check(UsageFormat.moment(now + 3600, now: now, timeZone: utc) == "Today, 11:30 PM", "moment: today")
check(UsageFormat.moment(now + 7200, now: now, timeZone: utc) == "Tomorrow, 12:30 AM", "moment: tomorrow")
check(UsageFormat.moment(now + 6 * 86400, now: now, timeZone: utc) == "Wed, Jan 7, 10:30 PM", "moment: later")

print(failures == 0 ? "All checks passed" : "\(failures) checks failed")
exit(failures == 0 ? 0 : 1)
