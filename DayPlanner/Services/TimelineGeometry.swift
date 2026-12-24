import CoreGraphics
import Foundation

struct TimelineDrag {
    let pickupY: CGFloat
    let translation: CGFloat

    var fingerY: CGFloat { pickupY + translation }
}

struct TimelineGeometry {
    // Count the current hour as the first slot, even when earlier plans are visible.
    private static let minimumHoursFromCurrentHour = 3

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
        let defaultStartHour = referenceHour ?? 7
        let latestItemEndHour = ends.map { date -> Int in
            if calendar.isDate(date, inSameDayAs: starts.first ?? date) {
                let hour = calendar.component(.hour, from: date)
                let minute = calendar.component(.minute, from: date)
                return hour + (minute > 0 ? 1 : 0)
            }
            return 24
        }.max() ?? 0
        let minimumEndHour = referenceHour.map { $0 + Self.minimumHoursFromCurrentHour } ?? 0

        startHour = min(defaultStartHour, earliestItemHour ?? defaultStartHour)
        endHour = min(24, max(21, latestItemEndHour, minimumEndHour))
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

    func draggedY(from start: Date, by translation: CGFloat, durationMinutes: Int) -> CGFloat {
        let lastY = max(0, totalHeight - height(for: durationMinutes))
        return min(lastY, max(0, yPosition(for: start) + translation))
    }

    func landingY(for start: Date, near draggedY: CGFloat) -> CGFloat? {
        let y = yPosition(for: start)
        return abs(y - draggedY) <= height(for: 15) ? y : nil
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

    // Use the saved frames so animating neighbors cannot retarget the drag.
    func dragDestination(for drag: TimelineDrag, from start: Date, excluding id: UUID,
                         among items: [PlannerItem], snappedStart: Date?,
                         previousIndex: Int?) -> TimelineMove.Destination? {
        guard let snappedStart else { return nil }
        guard abs(drag.translation) >= 4 else { return .time(snappedStart) }
        let finger = yPosition(for: start) + 1 + drag.fingerY
        let neighbors = items.compactMap { item -> (start: Date, midpoint: CGFloat)? in
            guard item.id != id, let time = item.scheduledStart else { return nil }
            return (time, yPosition(for: time) + height(for: item.durationMinutes) / 2)
        }.sorted { $0.start < $1.start }

        var index = 0
        for neighbor in neighbors {
            let distance = finger - neighbor.midpoint
            // Let the finger settle around each midpoint without changing the order back and forth.
            let wasAfter = previousIndex.map { $0 > index } ?? (start > neighbor.start)
            let threshold: CGFloat = wasAfter ? -2 : 2
            guard distance >= threshold else { break }
            index += 1
        }
        return .insertion(start: snappedStart, index: index)
    }

    static func hourAnchor(_ hour: Int) -> String {
        "timeline-hour-\(hour)"
    }
}

