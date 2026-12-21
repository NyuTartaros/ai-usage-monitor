import Foundation

public enum UsageFormat {
    /// Rounds down, so the app never shows more quota than is left.
    public static func percent(_ value: Double) -> String {
        "\(Int((value + 1e-9).rounded(.down)))%"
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
        case 0: formatter.dateFormat = "'today' h:mm a"
        case 1: formatter.dateFormat = "'tomorrow' h:mm a"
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

    public static func windowLabel(minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "Limit" }
        if minutes == 10080 { return "Weekly limit" }
        if minutes % 1440 == 0 { return "\(minutes / 1440)-day limit" }
        if minutes % 60 == 0 { return "\(minutes / 60)-hour limit" }
        return "\(minutes)-minute limit"
    }

    public static func resetsLeft(_ usage: ProviderUsage) -> String {
        guard let count = usage.resetsLeft else { return "not reported by CLI" }
        return "\(count)"
    }
}
