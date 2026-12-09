import Foundation

struct PlannerItemDraft {
    var title: String
    var isScheduled: Bool
    var startTime: Date
    var durationMinutes: Int
    var isCompleted: Bool

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    init(day: Date, scheduledStart: Date? = nil, now: Date = .now, calendar: Calendar = .current) {
        title = ""
        isScheduled = scheduledStart != nil
        durationMinutes = 30
        isCompleted = false
        startTime = scheduledStart ?? ScheduleValidator.defaultStart(
            on: day, durationMinutes: 30, now: now, calendar: calendar
        )
        if let scheduledStart,
           let end = calendar.date(byAdding: .minute, value: 30, to: scheduledStart),
           let endOfDay = calendar.dateInterval(of: .day, for: day)?.end,
           end > endOfDay {
            durationMinutes = 15
        }
    }

    init(item: PlannerItem, now: Date = .now, calendar: Calendar = .current) {
        title = item.title
        isScheduled = item.scheduledStart != nil
        durationMinutes = item.durationMinutes
        isCompleted = item.isCompleted
        startTime = item.scheduledStart ?? ScheduleValidator.defaultStart(
            on: item.day,
            durationMinutes: item.durationMinutes,
            now: now,
            calendar: calendar
        )
    }

    func scheduledStart(on day: Date, calendar: Calendar = .current) throws -> Date? {
        guard isScheduled else { return nil }
        if calendar.isDate(startTime, inSameDayAs: day),
           calendar.dateInterval(of: .minute, for: startTime)?.start == startTime {
            return startTime
        }

        let components = calendar.dateComponents([.hour, .minute], from: startTime)
        guard let start = calendar.date(
            bySettingHour: components.hour ?? 9,
            minute: components.minute ?? 0,
            second: 0,
            of: day,
            matchingPolicy: .strict,
            repeatedTimePolicy: .first
        ), calendar.isDate(start, inSameDayAs: day) else {
            throw PlannerError.invalidTime
        }
        return start
    }
}
