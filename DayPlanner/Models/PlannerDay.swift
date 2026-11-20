import Foundation

enum PlannerDay: String, CaseIterable, Identifiable {
    case today
    case tomorrow

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        }
    }

    var unscheduledTitle: String {
        switch self {
        case .today: "Later Today"
        case .tomorrow: "Later Tomorrow"
        }
    }

    func date(relativeTo now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .today: return today
        case .tomorrow: return calendar.date(byAdding: .day, value: 1, to: today) ?? today
        }
    }
}
