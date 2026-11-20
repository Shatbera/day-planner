import Foundation

enum ScheduleValidator {
    static let durationOptions = Array(stride(from: 15, through: 240, by: 15))

    static func validate(
        start: Date,
        durationMinutes: Int,
        on day: Date,
        calendar: Calendar = .current
    ) throws {
        guard durationOptions.contains(durationMinutes) else { throw PlannerError.invalidDuration }
        guard let dayInterval = calendar.dateInterval(of: .day, for: day),
              dayInterval.contains(start) else { throw PlannerError.invalidTime }
        guard let end = calendar.date(byAdding: .minute, value: durationMinutes, to: start),
              end <= dayInterval.end else { throw PlannerError.pastMidnight }
    }

    static func conflictingItem(
        itemID: UUID? = nil,
        start: Date,
        durationMinutes: Int,
        among items: [PlannerItem],
        calendar: Calendar = .current
    ) -> PlannerItem? {
        guard durationMinutes > 0,
              let candidateEnd = calendar.date(byAdding: .minute, value: durationMinutes, to: start)
        else {
            return nil
        }

        return items.first { item in
            guard item.id != itemID,
                  let existingStart = item.scheduledStart,
                  let existingEnd = calendar.date(
                    byAdding: .minute, value: item.durationMinutes, to: existingStart
                  )
            else {
                return false
            }

            return existingStart < candidateEnd && existingEnd > start
        }
    }

    static func validatePlacement(
        start: Date,
        durationMinutes: Int,
        on day: Date,
        excluding itemID: UUID? = nil,
        among items: [PlannerItem],
        calendar: Calendar = .current
    ) throws {
        try validate(start: start, durationMinutes: durationMinutes, on: day, calendar: calendar)
        if let conflict = conflictingItem(itemID: itemID, start: start, durationMinutes: durationMinutes,
                                          among: items, calendar: calendar) {
            throw PlannerError.overlap(conflict.title)
        }
    }

    static func currentItem(
        at date: Date,
        among items: [PlannerItem]
    ) -> PlannerItem? {
        items
            .filter { item in
                guard !item.isCompleted,
                      let start = item.scheduledStart,
                      let end = item.scheduledEnd
                else {
                    return false
                }

                return start <= date && date < end
            }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
            .first
    }

    static func roundedUpToQuarterHour(
        _ date: Date,
        calendar: Calendar = .current
    ) -> Date {
        let startOfHour = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        let elapsed = date.timeIntervalSince(startOfHour)
        return startOfHour.addingTimeInterval(ceil(elapsed / 900) * 900)
    }

    static func defaultStart(
        on day: Date,
        durationMinutes: Int,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Date {
        guard calendar.isDate(day, inSameDayAs: now) else {
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }

        let nextSlot = roundedUpToQuarterHour(now, calendar: calendar)
        let endOfDay = calendar.dateInterval(of: .day, for: day)?.end ?? nextSlot
        let latestStart = endOfDay.addingTimeInterval(-Double(durationMinutes) * 60)
        return min(nextSlot, latestStart)
    }
}

