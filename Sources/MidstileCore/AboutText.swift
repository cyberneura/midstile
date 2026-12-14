import Foundation

/// The two lines under the app name in the About window: the version, and
/// when this build was made, in the time zone of the Mac showing it.
public enum AboutText {
    public struct LocalTime: Equatable, Sendable {
        public var year: Int
        public var month: Int
        public var day: Int
        public var hour: Int
        public var minute: Int
        /// The zone's abbreviation at that time, "JST" or "PDT". Empty when
        /// the system has none.
        public var zone: String

        public init(year: Int, month: Int, day: Int, hour: Int, minute: Int, zone: String) {
            self.year = year
            self.month = month
            self.day = day
            self.hour = hour
            self.minute = minute
            self.zone = zone
        }
    }

    /// - Parameter version: nil for a build without a version (`swift run`).
    public static func versionLine(_ version: String?) -> String {
        guard let version, !version.isEmpty else { return "Development build" }
        return "Version \(version)"
    }

    /// For example "(2026-12-14 10:00 JST)".
    public static func buildLine(_ time: LocalTime) -> String {
        let date = String(
            format: "%04d-%02d-%02d %02d:%02d",
            time.year, time.month, time.day, time.hour, time.minute
        )
        return time.zone.isEmpty ? "(\(date))" : "(\(date) \(time.zone))"
    }

    /// The build time in an Info.plist value: Unix seconds as a string.
    /// - Returns: nil for anything else, such as the placeholder of a bundle
    ///   that was not assembled by make-app.sh.
    public static func builtAt(infoValue: Any?) -> Int? {
        guard let text = infoValue as? String, let seconds = Int(text), seconds >= 0 else { return nil }
        return seconds
    }

    /// The system's local time at `unixSeconds`.
    ///
    /// The abbreviation comes from the C library's time zone data. Foundation's
    /// depends on the display language: measured on an English-language Mac in
    /// Asia/Tokyo, `DateFormatter` ("zzz") gives "GMT+9", and
    /// `TimeZone.abbreviation(for:)` gives "GMT-8" for America/Los_Angeles.
    public static func localTime(unixSeconds: Int) -> LocalTime? {
        var time = time_t(unixSeconds)
        var parts = tm()
        // localtime_r is not required to notice a time zone change by itself.
        tzset()
        guard localtime_r(&time, &parts) != nil else { return nil }
        let zone = parts.tm_zone.map { String(cString: $0) }?.trimmingCharacters(in: .whitespaces) ?? ""
        return LocalTime(
            year: Int(parts.tm_year) + 1900,
            month: Int(parts.tm_mon) + 1,
            day: Int(parts.tm_mday),
            hour: Int(parts.tm_hour),
            minute: Int(parts.tm_min),
            zone: zone
        )
    }
}
