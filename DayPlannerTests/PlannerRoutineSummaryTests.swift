import XCTest
@testable import DayPlanner

@MainActor
final class PlannerRoutineSummaryTests: XCTestCase {
    func testUsesLastFourteenPlannedDaysAndCountsAnActivityOncePerDay() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let calendar = Calendar.current
        let today = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23))!
        let suite = "PlannerRoutineSummaryTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        func add(_ title: String, weeksAgo: Int, startHour: Int = 9, duration: Int = 60) throws -> PlannerItem {
            let day = try XCTUnwrap(calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: today))
            var draft = PlannerItemDraft(day: day, now: today, calendar: calendar)
            draft.title = title
            draft.isScheduled = true
            draft.startTime = try XCTUnwrap(calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: day))
            draft.durationMinutes = duration
            return try store.add(from: draft, on: day, calendar: calendar)
        }

        for week in 3...16 {
            _ = try add("One-off \(week)", weeksAgo: week, startHour: 8)
        }
        let study = try add("Study Python", weeksAgo: 3, startHour: 10, duration: 90)
        _ = try add(" study   python ", weeksAgo: 4)
        _ = try add("Study Python", weeksAgo: 3, startHour: 14)
        _ = try add("Study Python", weeksAgo: 17)
        _ = try add("Study Python", weeksAgo: 0)
        _ = try add("Study Python", weeksAgo: -1)

        let summary = try XCTUnwrap(PlannerRoutineSummary.current(in: store, now: today, defaults: defaults))
        XCTAssertEqual(summary.patterns, [
            .init(title: "Study Python", dayType: .weekday, plannedDays: 2, sampledDays: 14,
                  daysSinceLastPlanned: 21, typicalStartMinute: 570, typicalDurationMinutes: 75),
        ])

        try store.toggleCompletion(study)
        XCTAssertEqual(try PlannerRoutineSummary.current(in: store, now: today, defaults: defaults), summary)

        var edit = PlannerItemDraft(item: study, calendar: calendar)
        edit.durationMinutes = 120
        try store.update(study, from: edit, calendar: calendar)
        let updated = try PlannerRoutineSummary.current(in: store, now: today, defaults: defaults)
        XCTAssertEqual(updated?.patterns.first?.typicalDurationMinutes, 90)
    }
}
