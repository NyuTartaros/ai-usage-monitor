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

    /// https://antigravity.google/pricing and, for the larger Ultra,
    /// https://blog.google/products-and-platforms/products/google-one/google-ai-subscriptions.
    /// Both sizes of Ultra can have the same name. Only the id tells them apart.
    static func antigravity(id: String?, name: String?) -> Plan? {
        switch id {
        case "g1-ultra-lite-tier": return Plan(name: "Google AI Ultra 5x", price: "$99.99/mo")
        case "g1-ultra-tier": return Plan(name: "Google AI Ultra 20x", price: "$200/mo")
        default: break
        }
        switch name {
        case "Google AI Pro": return Plan(name: "Google AI Pro", price: "$19.99/mo")
        case "Google AI Ultra": return Plan(name: "Google AI Ultra", price: "From $99.99/mo")
        default: return name.flatMap { $0.isEmpty ? nil : Plan(name: $0) }
        }
    }

    /// https://grok.com/pricing
    static func grok(_ name: String?) -> Plan? {
        switch name {
        case "Plus": return Plan(name: "Plus", price: "$8/mo")
        case "Premium": return Plan(name: "Premium", price: "$30/mo")
        case "Super": return Plan(name: "Super", price: "$100/mo")
        case "Ultra": return Plan(name: "Ultra", price: "$200/mo")
        default: return named(name)
        }
    }

    /// Cursor plans from before it became Grok Build, from the plan page in the grok.com help center.
    static func cursor(_ name: String?) -> Plan? {
        switch name {
        case "Pro": return Plan(name: "Pro", price: "$20/mo")
        case "Pro+": return Plan(name: "Pro+", price: "$60/mo")
        case "Ultra": return Plan(name: "Ultra", price: "$200/mo")
        default: return named(name)
        }
    }

    private static func named(_ code: String?) -> Plan? {
        guard let code, !code.isEmpty, code != "unknown" else { return nil }
        let words = code.replacingOccurrences(of: "_", with: " ")
        return Plan(name: words.prefix(1).uppercased() + words.dropFirst())
    }
}
