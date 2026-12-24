import Foundation

struct TimelineExtension: Equatable {
    static let increments = [15, 30, 60]

    struct Shift: Equatable {
        let itemID: UUID
        let originalStart: Date
        let start: Date
        let duration: Int
    }

    struct Undo: Equatable {
        let plan: TimelineExtension
        let savedTimestamps: [UUID: Date]
    }

    let day: Date
    let itemID: UUID
    let start: Date
    let originalDuration: Int
    let duration: Int
    let end: Date
    let shifts: [Shift]

    static func canExtend(_ item: PlannerItem) -> Bool {
        item.scheduledStart != nil && !item.isCompleted && item.calendarImportID == nil
    }

    init(itemID: UUID, to duration: Int, among items: [PlannerItem], on day: Date,
         calendar: Calendar = .current) throws {
        guard let item = items.first(where: { $0.id == itemID }),
              let start = item.scheduledStart, Self.canExtend(item) else {
            throw PlannerError.extensionUnavailable
        }
        guard duration > item.durationMinutes else { throw PlannerError.extensionMustAddTime }
        guard duration <= ScheduleValidator.maximumDuration else { throw PlannerError.extensionTooLong }
        try ScheduleValidator.validate(start: start, durationMinutes: duration, on: day, calendar: calendar)

        self.day = day
        self.itemID = itemID
        self.start = start
        originalDuration = item.durationMinutes
        self.duration = duration
        end = start.addingTimeInterval(TimeInterval(duration) * 60)
        let originalEnd = start.addingTimeInterval(TimeInterval(originalDuration) * 60)
        let scheduled = items.compactMap { other -> (item: PlannerItem, start: Date)? in
            guard other.id != itemID, let start = other.scheduledStart else { return nil }
            return (other, start)
        }.sorted { $0.start < $1.start }

        var cursor = end
        var shifts: [Shift] = []
        for block in scheduled {
            let length = TimeInterval(block.item.durationMinutes) * 60
            if block.start.addingTimeInterval(length) <= start { continue }
            if block.start >= cursor { break }
            guard block.start >= originalEnd else { throw PlannerError.overlap(block.item.title) }
            guard !block.item.isCompleted, block.item.calendarImportID == nil else {
                throw PlannerError.extensionBlocked(block.item.title, block.start)
            }
            try ScheduleValidator.validate(start: cursor, durationMinutes: block.item.durationMinutes,
                                           on: day, calendar: calendar)
            shifts.append(Shift(itemID: block.item.id, originalStart: block.start, start: cursor,
                                duration: block.item.durationMinutes))
            cursor = cursor.addingTimeInterval(length)
        }
        self.shifts = shifts
    }
}
