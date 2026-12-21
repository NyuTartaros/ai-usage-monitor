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
                var label = UsageFormat.windowLabel(minutes: number(window["windowDurationMins"]).map(Int.init))
                if limit.id != mainID { label += " (\(limit.value["limitName"] as? String ?? limit.id))" }
                windows.append(UsageWindow(
                    id: "\(limit.id).\(key)", label: label, remainingPercent: 100 - used,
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
        return ProviderUsage(provider: .codex, plan: main?["planType"] as? String, windows: windows, resetsLeft: resetsLeft, resets: resets, fetchedAt: now)
    }
}

public enum ClaudeParser {
    /// Parses the `control_response` to a `get_usage` control request.
    public static func parse(_ data: Data, now: Date = Date()) throws -> ProviderUsage {
        guard let response = try object(data)["response"] as? JSON else { throw UsageError.unexpectedResponse("no response") }
        if response["subtype"] as? String == "error" {
            throw UsageError.service(response["error"] as? String ?? "Claude returned an error")
        }
        guard let body = response["response"] as? JSON else { throw UsageError.unexpectedResponse("no response") }
        guard let rates = body["rate_limits"] as? JSON else {
            throw UsageError.service("No plan limits returned. Sign in to Claude Code with a Claude subscription.")
        }

        var windows: [UsageWindow] = []
        for limit in rates["limits"] as? [JSON] ?? [] {
            guard let used = number(limit["percent_precise"]) ?? number(limit["percent"]) else { continue }
            let kind = limit["kind"] as? String ?? "limit"
            let group = limit["group"] as? String ?? ""
            let model = ((limit["scope"] as? JSON)?["model"] as? JSON)?["display_name"] as? String
            var label = group == "weekly" ? "Weekly limit" : (group == "session" ? "5-hour limit" : kind)
            if let model {
                label += " (\(model))"
            } else if kind == "weekly_all" {
                label += " (all models)"
            }
            windows.append(UsageWindow(
                id: "\(windows.count).\(kind)", label: label,
                remainingPercent: 100 - used, resetsAt: isoDate(limit["resets_at"])
            ))
        }
        if windows.isEmpty {
            for (key, label) in [
                ("five_hour", "5-hour limit"), ("seven_day", "Weekly limit (all models)"),
                ("seven_day_opus", "Weekly limit (Opus)"), ("seven_day_sonnet", "Weekly limit (Sonnet)"),
            ] {
                guard let window = rates[key] as? JSON,
                      let used = number(window["utilization_precise"]) ?? number(window["utilization"]) else { continue }
                windows.append(UsageWindow(id: key, label: label, remainingPercent: 100 - used, resetsAt: isoDate(window["resets_at"])))
            }
        }
        guard !windows.isEmpty else { throw UsageError.service("Claude returned no limits right now. Will retry automatically.") }
        return ProviderUsage(provider: .claude, plan: body["subscription_type"] as? String, windows: windows, fetchedAt: now)
    }
}

public enum AntigravityParser {
    /// Parses the output of `agy usage --json`.
    public static func parse(_ data: Data, now: Date = Date()) throws -> ProviderUsage {
        let reply = try object(data)
        guard let command = reply["command"] as? JSON, let body = command["data"] as? JSON,
              let groups = body["groups"] as? [JSON] else {
            let message = reply["error"] as? String ?? reply["response"] as? String
            throw UsageError.service(message.map { String($0.prefix(160)) } ?? "Antigravity returned no usage limits")
        }
        // Antigravity also sells Claude and GPT models from a separate pool; only the Gemini pool belongs here.
        let buckets = groups.flatMap { $0["buckets"] as? [JSON] ?? [] }
            .filter { ($0["id"] as? String ?? "").hasPrefix("gemini") }
        let order = ["5h": 0, "weekly": 1]
        let windows = buckets.compactMap { bucket -> (Int, UsageWindow)? in
            guard let fraction = number(bucket["remaining_fraction"]) else { return nil }
            let kind = bucket["window"] as? String ?? ""
            let label = kind == "5h" ? "5-hour limit" : (kind == "weekly" ? "Weekly limit" : (bucket["name"] as? String ?? "Limit"))
            return (order[kind] ?? 2, UsageWindow(
                id: bucket["id"] as? String ?? label, label: label,
                remainingPercent: fraction * 100, resetsAt: isoDate(bucket["reset_time"])
            ))
        }.sorted { $0.0 < $1.0 }.map(\.1)
        guard !windows.isEmpty else { throw UsageError.service("Antigravity returned no Gemini limits") }
        // `banked_resets` is left out of the reply when there are none.
        let resets = (body["banked_resets"] as? [JSON] ?? []).flatMap { item in
            Array(
                repeating: BankedReset(label: item["display_label"] as? String ?? "Reset", expiresAt: isoDate(item["expire_time"])),
                count: min(50, max(0, number(item["remaining_count"]).map { Int($0) } ?? 1))
            )
        }
        return ProviderUsage(provider: .gemini, plan: "Antigravity", windows: windows, resetsLeft: resets.count, resets: resets, fetchedAt: now)
    }
}
