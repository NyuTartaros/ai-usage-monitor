import Foundation

/// The subscription a CLI is signed in with.
public struct Plan: Codable, Equatable, Sendable {
    public let name: String
    /// US list price for monthly billing, such as "$20/mo". nil when unknown. The CLIs do not report prices.
    public let price: String?

    public init(name: String, price: String? = nil) {
        self.name = name
        self.price = price
    }
}

/// Turns the plan codes in CLI replies into the names and prices on each vendor's pricing page.
/// Prices were read on 2026-12-21. A code that fits several prices gets a range, and an unknown one gets no price.
enum PlanCatalog {
    /// https://chatgpt.com/pricing
    static func codex(_ code: String?) -> Plan? {
        switch code {
        case "go": return Plan(name: "Go", price: "$8/mo")
        case "plus": return Plan(name: "Plus", price: "$20/mo")
        case "prolite": return Plan(name: "Pro 100", price: "$100/mo")
        case "pro": return Plan(name: "Pro 200", price: "$200/mo")
        case "promax": return Plan(name: "Pro 500", price: "$500/mo")
        default: return named(code)
        }
    }

    /// https://claude.com/pricing. `tier` is more exact than `subscription`, but older versions leave it out.
    static func claude(tier: String?, subscription: String?) -> Plan? {
        switch tier {
        case "max_5x": return Plan(name: "Max", price: "$100/mo")
        case "max_20x": return Plan(name: "Ultra", price: "$200/mo") // Called Max 20x before.
        default: break
        }
        switch subscription {
        case "pro": return Plan(name: "Pro", price: "$20/mo")
        case "max": return Plan(name: "Max", price: "$100 or $200/mo")
        default: return named(subscription)
        }
    }

    /// https://one.google.com/about/google-ai-plans. Antigravity does not say which size of Ultra it is.
    static func antigravity(_ name: String?) -> Plan? {
        switch name {
        case "Google AI Pro": return Plan(name: "Google AI Pro", price: "$19.99/mo")
        case "Google AI Ultra": return Plan(name: "Google AI Ultra", price: "From $99.99/mo")
        default: return name.flatMap { $0.isEmpty ? nil : Plan(name: $0) }
        }
    }

    private static func named(_ code: String?) -> Plan? {
        guard let code, !code.isEmpty, code != "unknown" else { return nil }
        let words = code.replacingOccurrences(of: "_", with: " ")
        return Plan(name: words.prefix(1).uppercased() + words.dropFirst())
    }
}
