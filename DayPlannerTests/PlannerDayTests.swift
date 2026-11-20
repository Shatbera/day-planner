import XCTest
@testable import DayPlanner

final class PlannerDayTests: XCTestCase {
    func testRelativeDaysAdvanceAcrossMidnight() {
        let calendar = Calendar(identifier: .gregorian)
        let before = calendar.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 23, minute: 59))!
        let after = before.addingTimeInterval(120)

        XCTAssertEqual(
            PlannerDay.tomorrow.date(relativeTo: before, calendar: calendar),
            PlannerDay.today.date(relativeTo: after, calendar: calendar)
        )
        XCTAssertEqual(
            calendar.component(.day, from: PlannerDay.tomorrow.date(relativeTo: after, calendar: calendar)),
            28
        )
    }

    func testTomorrowUsesCalendarDayAcrossDaylightSavingChange() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let before = calendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 0))!
        let tomorrow = PlannerDay.tomorrow.date(relativeTo: before, calendar: calendar)

        XCTAssertEqual(calendar.component(.day, from: tomorrow), 30)
        XCTAssertEqual(calendar.component(.hour, from: tomorrow), 0)
        XCTAssertEqual(tomorrow.timeIntervalSince(before), 23 * 3600)
    }
}
