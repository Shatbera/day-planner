import Foundation

enum PlannerTimeFormat {
    // The planner deliberately uses AM/PM, including when the device uses a 24-hour clock.
    static let locale = Locale(identifier: "en_US_POSIX")

    static func hour(_ hour: Int) -> String {
        let hour = hour % 24
        return "\(hour % 12 == 0 ? 12 : hour % 12) \(hour < 12 ? "AM" : "PM")"
    }

    static func time(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)):\(minute: .twoDigits) \(dayPeriod: .standard(.abbreviated))",
            locale: locale,
            timeZone: calendar.timeZone,
            calendar: calendar
        ))
    }

    static func range(from start: Date, to end: Date, calendar: Calendar = .current) -> String {
        "\(time(start, calendar: calendar))–\(time(end, calendar: calendar))"
    }

    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60

        switch (hours, remainder) {
        case (0, let minutes): return "\(minutes) min"
        case (let hours, 0): return "\(hours) hr"
        default: return "\(hours) hr \(remainder) min"
        }
    }

    static func remaining(until end: Date, at now: Date) -> String? {
        let seconds = end.timeIntervalSince(now)
        guard seconds.isFinite, seconds > 0 else { return nil }
        guard seconds >= 60 else { return "Less than a minute left" }
        return "\(duration(Int((seconds / 60).rounded(.up)))) left"
    }
}
