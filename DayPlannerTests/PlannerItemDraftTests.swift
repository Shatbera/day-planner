import XCTest
@testable import DayPlanner

final class PlannerItemDraftTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testScheduledDraftUsesRequestedTimeAndDefaultDuration() throws {
        let start = date(hour: 8, minute: 15)
        let draft = PlannerItemDraft(day: start, scheduledStart: start, calendar: calendar)

        XCTAssertTrue(draft.isScheduled)
        XCTAssertTrue(draft.title.isEmpty)
        XCTAssertFalse(draft.isCompleted)
        XCTAssertEqual(draft.startTime, start)
        XCTAssertEqual(draft.durationMinutes, 30)
        XCTAssertEqual(try draft.scheduledStart(on: start, calendar: calendar), start)
    }

    func testLastQuarterHourUsesFifteenMinutesWithoutMovingStart() throws {
        let start = date(hour: 23, minute: 45)
        let draft = PlannerItemDraft(day: start, scheduledStart: start, calendar: calendar)

        XCTAssertEqual(draft.startTime, start)
        XCTAssertEqual(draft.durationMinutes, 15)
        XCTAssertNoThrow(try ScheduleValidator.validate(
            start: start, durationMinutes: draft.durationMinutes, on: start, calendar: calendar
        ))
    }

    func testNormalCaptureStillStartsUnscheduled() {
        let day = date(hour: 8, minute: 0)
        let draft = PlannerItemDraft(day: day, now: day, calendar: calendar)

        XCTAssertFalse(draft.isScheduled)
        XCTAssertEqual(draft.durationMinutes, 30)
    }

    private func date(hour: Int, minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 27, hour: hour, minute: minute))!
    }
}
