import Foundation

/// How long "Prevent Screen Saver" stays on, and the text that tells so.
public enum ScreenSaverPrevention {
    public enum Session: Equatable, Sendable {
        case indefinite
        case until(Date)
    }

    public enum TimeUnit: Int, CaseIterable, Sendable {
        case minutes
        case hours
        case days

        public var title: String {
            switch self {
            case .minutes: return "Minutes"
            case .hours: return "Hours"
            case .days: return "Days"
            }
        }

        var seconds: TimeInterval {
            switch self {
            case .minutes: return 60
            case .hours: return 3600
            case .days: return 86400
            }
        }
    }

    /// The menu shows the end without its year, so it has to be less than a
    /// year away to be unambiguous.
    public static let maximumDuration: TimeInterval = 364 * 86400

    /// - Returns: nil unless `text` is a whole number that leads to a valid end.
    ///   Full-width digits count, since a Japanese input method types them.
    public static func end(afterAmount text: String, unit: TimeUnit, from now: Date) -> Date? {
        let digits = text
            .trimmingCharacters(in: .whitespaces)
            .precomposedStringWithCompatibilityMapping
        guard let amount = Int(digits) else { return nil }
        return validEnd(now.addingTimeInterval(Double(amount) * unit.seconds), now: now)
    }

    /// The end for a date picked to the minute. A date picker keeps the
    /// seconds of the date it started from, so they are dropped here.
    public static func end(atMinuteOf date: Date, now: Date) -> Date? {
        let minute = (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
        return validEnd(Date(timeIntervalSinceReferenceDate: minute), now: now)
    }

    private static func validEnd(_ end: Date, now: Date) -> Date? {
        let duration = end.timeIntervalSince(now)
        return duration > 0 && duration <= maximumDuration ? end : nil
    }

    /// For example "Until 12-31 18:30 (02:59)": the end, and the hours and
    /// minutes left. A started minute counts as a whole one, so the time left
    /// only reads 00:00 once it is over.
    public static func untilText(_ end: Date, now: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: end)
        let minutesLeft = max(0, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
        return String(
            format: "Until %02d-%02d %02d:%02d (%02d:%02d)",
            parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0,
            minutesLeft / 60, minutesLeft % 60
        )
    }
}
