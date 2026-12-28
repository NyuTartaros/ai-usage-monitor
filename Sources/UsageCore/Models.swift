import Foundation

public enum ProviderID: String, CaseIterable, Codable, Sendable {
    case codex, claude, gemini, grok, cursor

    public var displayName: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude"
        case .gemini: return "Gemini"
        case .grok: return "Grok"
        case .cursor: return "Cursor"
        }
    }

    /// Left out of the panel when its CLI is not installed.
    public var isOptional: Bool { self == .grok || self == .cursor }
}

/// One quota window, such as a 5-hour or weekly limit.
public struct UsageWindow: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    /// Heading shared by related limits, such as a pool of models. nil when the label says enough.
    public let group: String?
    public let label: String
    /// 0...100
    public let remainingPercent: Double
    /// nil when the service reports no reset time, for example before the window is first used.
    public let resetsAt: Date?
    /// True when the CLI gives only the day. `resetsAt` is then the start of that day in UTC.
    public let resetsOnDay: Bool

    public init(id: String, group: String? = nil, label: String, remainingPercent: Double, resetsAt: Date?, resetsOnDay: Bool = false) {
        self.id = id
        self.group = group
        self.label = label
        self.remainingPercent = min(100, max(0, remainingPercent))
        self.resetsAt = resetsAt
        self.resetsOnDay = resetsOnDay
    }

    public var fullLabel: String { group.map { "\($0), \(label)" } ?? label }
}

/// A reset the user can spend at any time to refill a limit early.
public struct BankedReset: Codable, Equatable, Sendable {
    public let label: String
    public let expiresAt: Date?

    public init(label: String, expiresAt: Date?) {
        self.label = label
        self.expiresAt = expiresAt
    }
}

public struct ProviderUsage: Codable, Equatable, Sendable {
    public let provider: ProviderID
    public let plan: Plan?
    public let windows: [UsageWindow]
    /// How many resets are left to spend. nil when the CLI does not report them, which is not the same as zero.
    public let resetsLeft: Int?
    /// One entry per reset the service gave details for, soonest expiry first. Can be shorter than `resetsLeft`.
    public let resets: [BankedReset]
    public let fetchedAt: Date

    public init(provider: ProviderID, plan: Plan?, windows: [UsageWindow], resetsLeft: Int? = nil, resets: [BankedReset] = [], fetchedAt: Date = Date()) {
        self.provider = provider
        self.plan = plan
        self.windows = windows
        self.resetsLeft = resetsLeft
        self.resets = resets.sorted { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
        self.fetchedAt = fetchedAt
    }

    func with(plan: Plan?) -> ProviderUsage {
        ProviderUsage(provider: provider, plan: plan, windows: windows, resetsLeft: resetsLeft, resets: resets, fetchedAt: fetchedAt)
    }
}

public enum UsageError: LocalizedError, Equatable {
    case notInstalled(String)
    case timedOut
    case service(String)
    case unexpectedResponse(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled(let what): return "\(what)"
        case .timedOut: return "Timed out. Will retry automatically."
        case .service(let message): return message
        case .unexpectedResponse(let message): return "Unexpected response: \(message)"
        }
    }
}
