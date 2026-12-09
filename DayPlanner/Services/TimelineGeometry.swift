import CoreGraphics
import Foundation

struct TimelineGeometry {
    let startHour: Int
    let endHour: Int
    let hourHeight: CGFloat
    let calendar: Calendar

    init(
        items: [PlannerItem],
        additionalIntervals: [DateInterval] = [],
        referenceDate: Date? = nil,
        hourHeight: CGFloat = 82,
        calendar: Calendar = .current
    ) {
        self.calendar = calendar
        self.hourHeight = hourHeight

        let starts = items.compactMap(\.scheduledStart) + additionalIntervals.map(\.start)
        let ends = items.compactMap(\.scheduledEnd) + additionalIntervals.map(\.end)
        let referenceHour = referenceDate.map { calendar.component(.hour, from: $0) }
        let earliestItemHour = starts.map { calendar.component(.hour, from: $0) }.min()
        let earliest = [earliestItemHour, referenceHour].compactMap { $0 }.min() ?? 7
        let latest = ends.map { date -> Int in
            if calendar.isDate(date, inSameDayAs: starts.first ?? date) {
                let hour = calendar.component(.hour, from: date)
                let minute = calendar.component(.minute, from: date)
                return hour + (minute > 0 ? 1 : 0)
            }
            return 24
        }.max() ?? 21
        let latestVisibleHour = referenceHour.map { $0 + 1 } ?? 21

        startHour = max(0, min(7, earliest))
        endHour = min(24, max(21, latest, latestVisibleHour, startHour + 1))
    }

    var totalHeight: CGFloat {
        CGFloat(endHour - startHour) * hourHeight
    }

    var hours: Range<Int> {
        startHour..<endHour
    }

    func yPosition(for date: Date) -> CGFloat {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let minutesFromStart = ((hour - startHour) * 60) + minute
        return CGFloat(minutesFromStart) / 60 * hourHeight
    }

    func height(for durationMinutes: Int) -> CGFloat {
        CGFloat(durationMinutes) / 60 * hourHeight
    }

    func snappedStart(at yPosition: CGFloat, on day: Date) -> Date? {
        guard hourHeight > 0, (0..<totalHeight).contains(yPosition) else { return nil }
        let minutes = Double(startHour * 60) + Double(yPosition / hourHeight) * 60
        let snappedMinutes = Int((minutes / 15).rounded()) * 15
        let lastStart = min(endHour * 60 - 15, 23 * 60 + 45)
        let startMinutes = max(startHour * 60, min(snappedMinutes, lastStart))

        guard let start = calendar.date(
            bySettingHour: startMinutes / 60,
            minute: startMinutes % 60,
            second: 0,
            of: day,
            matchingPolicy: .strict,
            repeatedTimePolicy: .first
        ), calendar.isDate(start, inSameDayAs: day) else { return nil }
        return start
    }

    func contains(_ date: Date) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= startHour && hour < endHour
    }

    func movedStart(from start: Date, by translation: CGFloat, durationMinutes: Int, on day: Date) -> Date? {
        guard translation.isFinite, hourHeight > 0, durationMinutes > 0 else { return nil }
        // Picking up an exact-time block without moving must not round or save it.
        guard abs(translation) >= 4 else { return start }
        let availableMinutes = (endHour - startHour) * 60 - durationMinutes
        guard availableMinutes >= 0 else { return nil }
        let lastY = height(for: availableMinutes / 15 * 15)
        let y = min(lastY, max(0, yPosition(for: start) + translation))
        guard let candidate = snappedStart(at: y, on: day),
              (try? ScheduleValidator.validate(start: candidate, durationMinutes: durationMinutes,
                                              on: day, calendar: calendar)) != nil else { return nil }
        return candidate
    }

    static func hourAnchor(_ hour: Int) -> String {
        "timeline-hour-\(hour)"
    }
}

