import Foundation
import SwiftData

@Model
final class PlannerItem {
    var id: UUID = UUID()
    var title: String = ""
    var day: Date = Date.now
    var scheduledStart: Date?
    var durationMinutes: Int = 30
    var isCompleted: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var completedAt: Date?
    var calendarImportID: String?

    init(
        title: String,
        day: Date = .now,
        scheduledStart: Date? = nil,
        durationMinutes: Int = 30,
        isCompleted: Bool = false,
        createdAt: Date = .now
    ) {
        self.title = title
        self.day = Calendar.current.startOfDay(for: day)
        self.scheduledStart = scheduledStart
        self.durationMinutes = durationMinutes
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.completedAt = isCompleted ? createdAt : nil
    }

    var scheduledEnd: Date? {
        guard let scheduledStart else { return nil }
        return Calendar.current.date(byAdding: .minute, value: durationMinutes, to: scheduledStart)
    }
}

extension PlannerItem: Identifiable {}

