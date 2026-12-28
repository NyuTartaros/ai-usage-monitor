import Foundation

public enum UsageFormat {
    /// Rounds to the nearest whole number, as the CLIs do, so both show the same figure.
    public static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    public static func moment(_ date: Date, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        switch days {
        case 0: formatter.dateFormat = "'Today', h:mm a"
        case 1: formatter.dateFormat = "'Tomorrow', h:mm a"
        default: formatter.dateFormat = "EEE, MMM d, h:mm a"
        }
        return formatter.string(from: date)
    }

    /// The two largest units left, such as "5d 3h". nil once the time has passed.
    public static func timeLeft(until date: Date, now: Date = Date()) -> String? {
        let seconds = Int(date.timeIntervalSince(now).rounded(.up))
        if seconds <= 0 { return nil }
        let (d, h, m, s) = (seconds / 86400, seconds % 86400 / 3600, seconds % 3600 / 60, seconds % 60)
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(s)s" }
        return "\(s)s"
    }

    /// When a limit resets, such as "Today, 5:30 PM", or only the day when that is all the CLI gives.
    public static func resetMoment(_ window: UsageWindow, now: Date = Date()) -> String? {
        guard let reset = window.resetsAt else { return nil }
        guard window.resetsOnDay else { return moment(reset, now: now) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = utc.timeZone
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: reset)
    }

    /// Such as "Resets in 5d 3h".
    public static func countdown(_ window: UsageWindow, now: Date = Date()) -> String {
        guard let reset = window.resetsAt else { return window.remainingPercent == 100 ? "Not used yet" : "No reset time" }
        guard window.resetsOnDay else { return timeLeft(until: reset, now: now).map { "Resets in \($0)" } ?? "Resetting…" }
        let days = utc.dateComponents([.day], from: utc.startOfDay(for: now), to: reset).day ?? 0
        switch days {
        case ..<0: return "Resetting…"
        case 0: return "Resets today"
        case 1: return "Resets in 1 day"
        default: return "Resets in \(days) days"
        }
    }

    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    public static func windowLabel(minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "Limit" }
        if minutes == 10080 { return "Weekly" }
        if minutes % 1440 == 0 { return "\(minutes / 1440)-day" }
        if minutes % 60 == 0 { return "\(minutes / 60)-hour" }
        return "\(minutes)-minute"
    }

    /// Tells "none left" apart from "the CLI does not say".
    public static func resetsLeft(_ usage: ProviderUsage) -> String {
        switch usage.resetsLeft {
        case nil: return "Resets left"
        case 0: return "No resets left"
        case 1: return "1 reset left"
        case let count?: return "\(count) resets left"
        }
    }

    public static func clock(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }
}
