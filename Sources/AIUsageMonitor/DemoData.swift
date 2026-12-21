import Foundation
import UsageCore

/// Made-up numbers for `--demo`, so screenshots never show a real account.
enum DemoData {
    static func usages(now: Date = Date()) -> [ProviderUsage] {
        let (hour, day) = (3600.0, 86400.0)
        return [
            ProviderUsage(provider: .codex, plan: "plus", windows: [
                UsageWindow(id: "a", label: "5-hour limit", remainingPercent: 72, resetsAt: now + 2.4 * hour),
                UsageWindow(id: "b", label: "Weekly limit", remainingPercent: 45, resetsAt: now + 3.2 * day),
            ], resetsLeft: 2, resets: [
                BankedReset(label: "Full reset", expiresAt: now + 6.5 * day),
                BankedReset(label: "Full reset", expiresAt: now + 20.1 * day),
            ]),
            ProviderUsage(provider: .claude, plan: "pro", windows: [
                UsageWindow(id: "a", label: "5-hour limit", remainingPercent: 24, resetsAt: now + 0.7 * hour),
                UsageWindow(id: "b", label: "Weekly limit (all models)", remainingPercent: 61, resetsAt: now + 4.6 * day),
            ]),
            ProviderUsage(provider: .gemini, plan: "Antigravity", windows: [
                UsageWindow(id: "a", label: "5-hour limit", remainingPercent: 8, resetsAt: now + 1.3 * hour),
                UsageWindow(id: "b", label: "Weekly limit", remainingPercent: 90, resetsAt: now + 5.9 * day),
            ], resetsLeft: 0),
        ]
    }
}
