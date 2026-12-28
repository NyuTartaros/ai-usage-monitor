import Foundation
import UsageCore

/// Made-up numbers for `--demo`, so screenshots never show a real account.
enum DemoData {
    static func usages(now: Date = Date()) -> [ProviderUsage] {
        let (hour, day) = (3600.0, 86400.0)
        let startOfDay = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / day).rounded(.down) * day)
        return [
            ProviderUsage(provider: .codex, plan: Plan(name: "Plus", price: "$20/mo"), windows: [
                UsageWindow(id: "a", label: "5-hour", remainingPercent: 72, resetsAt: now + 2.4 * hour),
                UsageWindow(id: "b", label: "Weekly", remainingPercent: 45, resetsAt: now + 3.2 * day),
            ], resetsLeft: 2, resets: [
                BankedReset(label: "Full reset", expiresAt: now + 6.5 * day),
                BankedReset(label: "Full reset", expiresAt: now + 20.1 * day),
            ]),
            ProviderUsage(provider: .claude, plan: Plan(name: "Pro", price: "$20/mo"), windows: [
                UsageWindow(id: "a", label: "5-hour", remainingPercent: 24, resetsAt: now + 0.7 * hour),
                UsageWindow(id: "b", label: "Weekly", remainingPercent: 61, resetsAt: now + 4.6 * day),
            ]),
            ProviderUsage(provider: .gemini, plan: Plan(name: "Google AI Pro", price: "$19.99/mo"), windows: [
                UsageWindow(id: "a", group: "Gemini models", label: "5-hour", remainingPercent: 8, resetsAt: now + 1.3 * hour),
                UsageWindow(id: "b", group: "Gemini models", label: "Weekly", remainingPercent: 90, resetsAt: now + 5.9 * day),
                UsageWindow(id: "c", group: "Claude and GPT models", label: "5-hour", remainingPercent: 83, resetsAt: now + 3.6 * hour),
                UsageWindow(id: "d", group: "Claude and GPT models", label: "Weekly", remainingPercent: 100, resetsAt: nil),
            ], resetsLeft: 0),
            ProviderUsage(provider: .grok, plan: Plan(name: "Super", price: "$100/mo"), windows: [
                UsageWindow(id: "a", label: "Weekly", remainingPercent: 68, resetsAt: now + 2.7 * day),
            ]),
            ProviderUsage(provider: .cursor, plan: Plan(name: "Pro", price: "$20/mo"), windows: [
                UsageWindow(id: "a", group: "Monthly", label: "Included", remainingPercent: 57, resetsAt: startOfDay + 12 * day, resetsOnDay: true),
                UsageWindow(id: "b", group: "Monthly", label: "Auto", remainingPercent: 74, resetsAt: startOfDay + 12 * day, resetsOnDay: true),
                UsageWindow(id: "c", group: "Monthly", label: "API", remainingPercent: 19, resetsAt: startOfDay + 12 * day, resetsOnDay: true),
            ]),
        ]
    }
}
