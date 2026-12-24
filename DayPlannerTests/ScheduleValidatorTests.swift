import XCTest
@testable import DayPlanner

final class ScheduleValidatorTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testOverlappingItemsConflict() {
        let existing = PlannerItem(
            title: "Deep work",
            day: date(hour: 9),
            scheduledStart: date(hour: 9),
            durationMinutes: 60
        )

        let conflict = ScheduleValidator.conflictingItem(
            start: date(hour: 9, minute: 30),
            durationMinutes: 30,
            among: [existing],
            calendar: calendar
        )

        XCTAssertEqual(conflict?.id, existing.id)
    }

    func testBackToBackItemsDoNotConflict() {
        let existing = PlannerItem(
            title: "Deep work",
            day: date(hour: 9),
            scheduledStart: date(hour: 9),
            durationMinutes: 60
        )

        let conflict = ScheduleValidator.conflictingItem(
            start: date(hour: 10),
            durationMinutes: 30,
            among: [existing],
            calendar: calendar
        )

        XCTAssertNil(conflict)
    }

    func testEditingItemDoesNotConflictWithItself() {
        let existing = PlannerItem(
            title: "Deep work",
            day: date(hour: 9),
            scheduledStart: date(hour: 9),
            durationMinutes: 60
        )

        let conflict = ScheduleValidator.conflictingItem(
            itemID: existing.id,
            start: date(hour: 9),
            durationMinutes: 90,
            among: [existing],
            calendar: calendar
        )

        XCTAssertNil(conflict)
    }

    func testCurrentItemIgnoresCompletedItems() {
        let completed = PlannerItem(
            title: "Completed",
            day: date(hour: 9),
            scheduledStart: date(hour: 9),
            durationMinutes: 60,
            isCompleted: true
        )
        let active = PlannerItem(
            title: "Active",
            day: date(hour: 9),
            scheduledStart: date(hour: 9),
            durationMinutes: 60
        )

        let current = ScheduleValidator.currentItem(
            at: date(hour: 9, minute: 30),
            among: [completed, active]
        )

        XCTAssertEqual(current?.id, active.id)
    }

    func testQuarterHourRounding() {
        XCTAssertEqual(
            ScheduleValidator.roundedUpToQuarterHour(
                date(hour: 9, minute: 7),
                calendar: calendar
            ),
            date(hour: 9, minute: 15)
        )
    }

    func testRoundingNeverReturnsTimeBeforeNow() {
        let justAfterQuarterHour = date(hour: 9, minute: 15).addingTimeInterval(1)
        XCTAssertEqual(
            ScheduleValidator.roundedUpToQuarterHour(justAfterQuarterHour, calendar: calendar),
            date(hour: 9, minute: 30)
        )
    }

    func testTomorrowDefaultsToNineInTheMorning() {
        let now = date(hour: 21, minute: 30)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        let start = ScheduleValidator.defaultStart(on: tomorrow, durationMinutes: 30, now: now, calendar: calendar)
        XCTAssertTrue(calendar.isDate(start, inSameDayAs: tomorrow))
        XCTAssertEqual(calendar.component(.hour, from: start), 9)
        XCTAssertEqual(calendar.component(.minute, from: start), 0)
    }

    func testNextOpeningFitsTheEntireDurationBetweenSavedBlocks() {
        let now = date(hour: 9, minute: 7)
        let call = PlannerItem(title: "Call", day: now, scheduledStart: date(hour: 9, minute: 30),
                               durationMinutes: 25)
        call.calendarImportID = "call"
        let completed = PlannerItem(title: "Walk", day: now, scheduledStart: date(hour: 10, minute: 25),
                                    durationMinutes: 30, isCompleted: true)
        let items = [completed, PlannerItem(title: "Untimed", day: now), call]
        func opening(_ minutes: Int) -> Date? {
            ScheduleValidator.nextOpening(on: now, durationMinutes: minutes, among: items,
                                          now: now, calendar: calendar)
        }

        XCTAssertEqual(opening(15), date(hour: 9, minute: 15))
        XCTAssertEqual(opening(30), date(hour: 9, minute: 55))
        XCTAssertEqual(opening(45), date(hour: 10, minute: 55))
    }

    func testTomorrowSkipsBlocksCoveringTheDefaultStart() throws {
        let now = date(hour: 21)
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: date(hour: 9)))
        let first = PlannerItem(title: "Commute", day: tomorrow, scheduledStart: tomorrow.addingTimeInterval(-1800),
                                durationMinutes: 60)
        let second = PlannerItem(title: "Meeting", day: tomorrow, scheduledStart: tomorrow.addingTimeInterval(1800))
        let opening = ScheduleValidator.nextOpening(on: tomorrow, durationMinutes: 30, among: [second, first],
                                                    now: now, calendar: calendar)
        XCTAssertEqual(opening, tomorrow.addingTimeInterval(3600))
    }

    func testNextOpeningStaysBetweenNowAndMidnight() {
        let now = date(hour: 23, minute: 44)
        let last = date(hour: 23, minute: 45)
        XCTAssertNil(ScheduleValidator.nextOpening(on: now, durationMinutes: 30, among: [],
                                                     now: now, calendar: calendar))
        XCTAssertEqual(ScheduleValidator.nextOpening(on: now, durationMinutes: 15, among: [],
                                                     now: now, calendar: calendar), last)
        let busy = PlannerItem(title: "Read", day: now, scheduledStart: last, durationMinutes: 15)
        XCTAssertNil(ScheduleValidator.nextOpening(on: now, durationMinutes: 15, among: [busy],
                                                     now: now, calendar: calendar))
    }

    func testLateNightDefaultStillFitsSelectedDay() throws {
        let now = date(hour: 23, minute: 59)
        let start = ScheduleValidator.defaultStart(on: now, durationMinutes: 30, now: now, calendar: calendar)
        XCTAssertEqual(start, date(hour: 23, minute: 30))
        XCTAssertNoThrow(try ScheduleValidator.validate(start: start, durationMinutes: 30, on: now, calendar: calendar))
    }

    func testMidnightFinishIsAllowedButCrossingItIsRejected() {
        let start = date(hour: 23, minute: 30)
        XCTAssertNoThrow(try ScheduleValidator.validate(start: start, durationMinutes: 30, on: start, calendar: calendar))
        XCTAssertThrowsError(try ScheduleValidator.validate(start: start, durationMinutes: 45, on: start, calendar: calendar))
    }

    private func date(hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: hour, minute: minute))!
    }
}

