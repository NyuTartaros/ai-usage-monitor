import Foundation

private typealias JSON = [String: Any]

private func isoDate(_ value: Any?) -> Date? {
    guard let text = value as? String else { return nil }
    let formatter = ISO8601DateFormatter()
    if let date = formatter.date(from: text) { return date }
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: text)
}

private func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }

private func object(_ data: Data) throws -> JSON {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? JSON else {
        throw UsageError.unexpectedResponse(String(decoding: data.prefix(120), as: UTF8.self))
    }
    return json
}

public enum CodexParser {
    /// Parses the JSON-RPC reply to `account/rateLimits/read`.
    public static func parse(_ data: Data, now: Date = Date()) throws -> ProviderUsage {
        let reply = try object(data)
        if let error = reply["error"] as? JSON {
            throw UsageError.service(error["message"] as? String ?? "Codex returned an error")
        }
        guard let result = reply["result"] as? JSON else { throw UsageError.unexpectedResponse("no result") }

        let main = result["rateLimits"] as? JSON
        let mainID = main?["limitId"] as? String ?? "codex"
        var limits: [(id: String, value: JSON)] = main.map { [(mainID, $0)] } ?? []
        let others = (result["rateLimitsByLimitId"] as? [String: JSON] ?? [:]).filter { $0.key != mainID }
        limits += others.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }

        var windows: [UsageWindow] = []
        for limit in limits {
            for key in ["primary", "secondary"] {
                guard let window = limit.value[key] as? JSON, let used = number(window["usedPercent"]) else { continue }
                let label = UsageFormat.windowLabel(minutes: number(window["windowDurationMins"]).map(Int.init))
                let group = limit.id == mainID ? nil : limit.value["limitName"] as? String ?? limit.id
                windows.append(UsageWindow(
                    id: "\(limit.id).\(key)", group: group, label: label, remainingPercent: 100 - used,
                    resetsAt: number(window["resetsAt"]).map(Date.init(timeIntervalSince1970:))
                ))
            }
        }
        guard !windows.isEmpty else { throw UsageError.service("Codex returned no usage limits") }

        let credits = result["rateLimitResetCredits"] as? JSON
        let resetsLeft = credits.flatMap { number($0["availableCount"]) }.map { Int($0) }
        let resets = (credits?["credits"] as? [JSON] ?? [])
            .filter { $0["status"] as? String == "available" }
            .map { BankedReset(label: $0["title"] as? String ?? "Reset", expiresAt: number($0["expiresAt"]).map(Date.init(timeIntervalSince1970:))) }
        return ProviderUsage(provider: .codex, plan: PlanCatalog.codex(main?["planType"] as? String), windows: windows, resetsLeft: resetsLeft, resets: resets, fetchedAt: now)
    }
}

public enum ClaudeParser {
    /// Parses the `control_response` to a `get_usage` control request.
    /// `account` is the output of `claude auth status --json` and `profile` is Claude Code's `.claude.json`.
    /// Only the plan and the organization id are read from them. Leave `account` out if the profile was just fetched.
    public static func parse(_ data: Data, account: Data? = nil, profile: Data? = nil, now: Date = Date()) throws -> ProviderUsage {
        guard let response = try object(data)["response"] as? JSON else { throw UsageError.unexpectedResponse("no response") }
        if response["subtype"] as? String == "error" {
            throw UsageError.service(response["error"] as? String ?? "Claude returned an error")
        }
        guard let body = response["response"] as? JSON else { throw UsageError.unexpectedResponse("no response") }
        guard let rates = body["rate_limits"] as? JSON else {
            throw UsageError.service("No plan limits returned. Sign in to Claude Code with a Claude subscription.")
        }

        var windows: [UsageWindow] = []
        let limits = rates["limits"] as? [JSON] ?? []
        let hasModelLimits = limits.contains { $0["kind"] as? String == "weekly_scoped" }
        for limit in limits {
            // The whole number is the one `/usage` shows. `percent_precise` can round the other way once subtracted from 100.
            guard let used = number(limit["percent"]) ?? number(limit["percent_precise"]) else { continue }
            let kind = limit["kind"] as? String ?? "limit"
            let group = limit["group"] as? String ?? ""
            let model = ((limit["scope"] as? JSON)?["model"] as? JSON)?["display_name"] as? String
            let period = group == "weekly" ? "Weekly" : (group == "session" ? "5-hour" : kind)
            let scope = model ?? (kind == "weekly_all" && hasModelLimits ? "All models" : nil)
            windows.append(UsageWindow(
                id: "\(windows.count).\(kind)", group: scope == nil ? nil : period, label: scope ?? period,
                remainingPercent: 100 - used, resetsAt: isoDate(limit["resets_at"])
            ))
        }
        if windows.isEmpty {
            for (key, group, label) in [
                ("five_hour", nil, "5-hour"), ("seven_day", nil, "Weekly"),
                ("seven_day_opus", "Weekly", "Opus"), ("seven_day_sonnet", "Weekly", "Sonnet"),
            ] as [(String, String?, String)] {
                guard let window = rates[key] as? JSON,
                      let used = number(window["utilization"]) else { continue }
                windows.append(UsageWindow(id: key, group: group, label: label, remainingPercent: 100 - used, resetsAt: isoDate(window["resets_at"])))
            }
        }
        guard !windows.isEmpty else { throw UsageError.service("Claude returned no limits right now. Will retry automatically.") }
        let plan = plan(account: account, profile: profile, subscription: body["subscription_type"] as? String)
        return ProviderUsage(provider: .claude, plan: plan, windows: windows, fetchedAt: now)
    }
}

extension ClaudeParser {
    /// `planTier` and `subscription_type` keep the plan from the last sign-in, even after the plan changes. The
    /// profile in `.claude.json` is newer, so it wins, unless `account` shows that it belongs to another account.
    private static func plan(account: Data?, profile: Data?, subscription: String?) -> Plan? {
        let isFresh = account == nil
        let account = account.flatMap { try? object($0) }
        if let saved = profile.flatMap({ try? object($0) })?["oauthAccount"] as? JSON,
           let organization = saved["organizationUuid"] as? String, isFresh || organization == account?["orgId"] as? String,
           let type = saved["organizationType"] as? String, type.hasPrefix("claude_") {
            let tier = saved["userRateLimitTier"] as? String ?? saved["organizationRateLimitTier"] as? String
            return PlanCatalog.claude(
                tier: type == "claude_max" ? tier?.replacingOccurrences(of: "default_claude_", with: "") : nil,
                subscription: String(type.dropFirst("claude_".count))
            )
        }
        return PlanCatalog.claude(tier: account?["planTier"] as? String, subscription: subscription)
    }
}

public enum AntigravityParser {
    private static func sentenceCase(_ name: String?) -> String? {
        name?.hasSuffix(" Models") == true ? name!.dropLast(6) + "models" : name
    }

    /// Reads the plan from the reply to `session/new` in `agy acp`. `agy usage --json` does not include it.
    public static func plan(_ data: Data) -> Plan? {
        let result = (try? object(data))?["result"] as? JSON
        let details = (result?["_meta"] as? JSON)?["antigravity"] as? JSON
        let tier = details?["tier"] as? JSON
        return PlanCatalog.antigravity(id: tier?["id"] as? String, name: tier?["name"] as? String)
    }

    /// Parses the output of `agy usage --json`.
    public static func parse(_ data: Data, now: Date = Date()) throws -> ProviderUsage {
        let reply = try object(data)
        guard let command = reply["command"] as? JSON, let body = command["data"] as? JSON,
              let groups = body["groups"] as? [JSON] else {
            let message = reply["error"] as? String ?? reply["response"] as? String
            throw UsageError.service(message.map { String($0.prefix(160)) } ?? "Antigravity returned no usage limits")
        }
        // Gemini models share one pool. Claude and GPT models share another, which Antigravity does not split further.
        let order = ["5h": 0, "weekly": 1]
        let windows = groups.flatMap { group in (group["buckets"] as? [JSON] ?? []).compactMap { bucket -> (Int, UsageWindow)? in
            guard let fraction = number(bucket["remaining_fraction"]) else { return nil }
            let kind = bucket["window"] as? String ?? ""
            let label = kind == "5h" ? "5-hour" : (kind == "weekly" ? "Weekly" : (bucket["name"] as? String ?? "Limit"))
            return (order[kind] ?? 2, UsageWindow(
                id: bucket["id"] as? String ?? label, group: sentenceCase(group["name"] as? String), label: label,
                remainingPercent: fraction * 100, resetsAt: isoDate(bucket["reset_time"])
            ))
        }.sorted { $0.0 < $1.0 }.map(\.1) }
        guard !windows.isEmpty else { throw UsageError.service("Antigravity returned no usage limits") }
        // `banked_resets` is left out of the reply when there are none.
        let resets = (body["banked_resets"] as? [JSON] ?? []).flatMap { item in
            Array(
                repeating: BankedReset(label: item["display_label"] as? String ?? "Reset", expiresAt: isoDate(item["expire_time"])),
                count: min(50, max(0, number(item["remaining_count"]).map { Int($0) } ?? 1))
            )
        }
        return ProviderUsage(provider: .gemini, plan: nil, windows: windows, resetsLeft: resets.count, resets: resets, fetchedAt: now)
    }
}

public enum CursorParser {
    /// Reads the `/usage` screen of the Cursor CLI, which has no other way to show it. `screen` can hold terminal codes.
    public static func parse(_ screen: String, now: Date = Date()) throws -> ProviderUsage {
        let text = TerminalText.plain(screen)
        guard let start = text.range(of: "Usage • ", options: .backwards) else {
            throw UsageError.unexpectedResponse("no usage screen from Cursor")
        }
        let lines = text[start.upperBound...].split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let title = lines[0].components(separatedBy: "Resets ")
        let plan = title[0].components(separatedBy: "Current period")[0].trimmingCharacters(in: .whitespaces)
        let reset = title.count > 1 ? day(title[1].trimmingCharacters(in: .whitespaces), now: now) : nil

        var windows: [UsageWindow] = []
        for label in ["Included", "Auto", "API"] {
            let row = "^\\s*\(label)\\s+([0-9]+)% used"
            guard let line = lines.first(where: { $0.range(of: row, options: .regularExpression) != nil }),
                  let used = line.range(of: "[0-9]+(?=% used)", options: .regularExpression).flatMap({ Double(line[$0]) }) else { continue }
            windows.append(UsageWindow(id: label, group: "Monthly", label: label, remainingPercent: 100 - used, resetsAt: reset, resetsOnDay: true))
        }
        guard windows.count == 3 else { throw UsageError.service("Cursor shows no usage percentages for this plan") }
        return ProviderUsage(provider: .cursor, plan: PlanCatalog.cursor(plan), windows: windows, fetchedAt: now)
    }

    /// "Dec 31" has no year, so take the one that is not long past.
    private static func day(_ text: String, now: Date) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = UsageFormat.utc.timeZone
        formatter.dateFormat = "MMM d yyyy"
        let year = UsageFormat.utc.component(.year, from: now)
        return [year, year + 1].compactMap { formatter.date(from: "\(text) \($0)") }.first { $0 > now.addingTimeInterval(-7 * 86400) }
    }
}
