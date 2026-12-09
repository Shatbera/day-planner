import XCTest
@testable import DayPlanner

final class TimelineGeometryTests: XCTestCase {
    func testPressSnapsToNearestQuarterHour() {
        let calendar = testCalendar
        let geometry = TimelineGeometry(items: [], hourHeight: 80, calendar: calendar)
        let day = calendar.date(from: DateComponents(year: 2026, month: 10, day: 27))!

        for (minute, expectedMinute) in [(7, 0), (8, 15), (22, 15), (23, 30), (38, 45)] {
            let y = CGFloat(60 + minute) / 60 * 80
            let start = geometry.snappedStart(at: y, on: day)!
            XCTAssertEqual(calendar.component(.hour, from: start), 8)
            XCTAssertEqual(calendar.component(.minute, from: start), expectedMinute)
            XCTAssertTrue(calendar.isDate(start, inSameDayAs: day))
        }
    }

    func testPressUsesScaledHourHeight() {
        let geometry = TimelineGeometry(items: [], hourHeight: 120, calendar: testCalendar)
        let day = testCalendar.date(from: DateComponents(year: 2026, month: 10, day: 27))!
        let start = geometry.snappedStart(at: 90, on: day)!

        XCTAssertEqual(testCalendar.component(.hour, from: start), 7)
        XCTAssertEqual(testCalendar.component(.minute, from: start), 45)
    }

    func testPressOutsideTimelineIsIgnored() {
        let geometry = TimelineGeometry(items: [], calendar: testCalendar)
        XCTAssertNil(geometry.snappedStart(at: -1, on: .now))
        XCTAssertNil(geometry.snappedStart(at: geometry.totalHeight, on: .now))
        XCTAssertNil(geometry.snappedStart(at: .nan, on: .now))
    }

    func testPressAtBottomStaysInLastVisibleQuarterHour() {
        let geometry = TimelineGeometry(items: [], calendar: testCalendar)
        let start = geometry.snappedStart(at: geometry.totalHeight - 1, on: .now)!
        XCTAssertEqual(testCalendar.component(.hour, from: start), 20)
        XCTAssertEqual(testCalendar.component(.minute, from: start), 45)
    }

    func testLateNightPressStaysOnSelectedDay() {
        let day = testCalendar.date(from: DateComponents(year: 2026, month: 10, day: 27, hour: 23, minute: 59))!
        let geometry = TimelineGeometry(items: [], referenceDate: day, calendar: testCalendar)
        let start = geometry.snappedStart(at: geometry.totalHeight - 1, on: day)!

        XCTAssertTrue(testCalendar.isDate(start, inSameDayAs: day))
        XCTAssertEqual(testCalendar.component(.hour, from: start), 23)
        XCTAssertEqual(testCalendar.component(.minute, from: start), 45)
    }

    func testPressInMissingDaylightSavingHourIsIgnored() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let day = calendar.date(from: DateComponents(year: 2026, month: 3, day: 29))!
        let earlyItem = PlannerItem(title: "Midnight", day: day, scheduledStart: day, durationMinutes: 15)
        let geometry = TimelineGeometry(items: [earlyItem], hourHeight: 80, calendar: calendar)

        XCTAssertNil(geometry.snappedStart(at: 2.25 * 80, on: day))
    }

    func testHoldingAnExactTimeBlockDoesNotRoundItsStart() {
        let day = testCalendar.date(from: DateComponents(year: 2026, month: 10, day: 28, hour: 8, minute: 7))!
        let geometry = TimelineGeometry(items: [], calendar: testCalendar)
        for translation: CGFloat in [0, 2, -3] {
            XCTAssertEqual(geometry.movedStart(from: day, by: translation, durationMinutes: 30, on: day), day)
        }
    }

    func testMoveSnapsRelativeToOriginalBlockNotFingerPickupPoint() {
        let start = testCalendar.date(from: DateComponents(year: 2026, month: 10, day: 28, hour: 8))!
        let geometry = TimelineGeometry(items: [], hourHeight: 120, calendar: testCalendar)
        let moved = geometry.movedStart(from: start, by: 85, durationMinutes: 45, on: start)!
        XCTAssertEqual(testCalendar.component(.hour, from: moved), 8)
        XCTAssertEqual(testCalendar.component(.minute, from: moved), 45)
    }

    func testMoveKeepsEntireDurationInsideVisibleTimeline() {
        let start = testCalendar.date(from: DateComponents(year: 2026, month: 10, day: 28, hour: 8))!
        let geometry = TimelineGeometry(items: [], calendar: testCalendar)
        let early = geometry.movedStart(from: start, by: -10_000, durationMinutes: 180, on: start)!
        let late = geometry.movedStart(from: start, by: 10_000, durationMinutes: 180, on: start)!
        XCTAssertEqual(testCalendar.component(.hour, from: early), 7)
        XCTAssertEqual(testCalendar.component(.hour, from: late), 18)
        XCTAssertEqual(testCalendar.component(.minute, from: late), 0)
    }

    func testLateMoveCanFinishAtMidnightWithoutChangingDay() {
        let start = testCalendar.date(from: DateComponents(year: 2026, month: 10, day: 28, hour: 23))!
        let geometry = TimelineGeometry(items: [], referenceDate: start, calendar: testCalendar)
        let moved = geometry.movedStart(from: start, by: 10_000, durationMinutes: 45, on: start)!
        XCTAssertEqual(testCalendar.component(.hour, from: moved), 23)
        XCTAssertEqual(testCalendar.component(.minute, from: moved), 15)
        XCTAssertTrue(testCalendar.isDate(start, inSameDayAs: moved))
    }

    func testMoveRejectsMissingDaylightSavingTimeAndInvalidCoordinates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 1, minute: 30))!
        let geometry = TimelineGeometry(items: [], referenceDate: start, hourHeight: 80, calendar: calendar)
        XCTAssertNil(geometry.movedStart(from: start, by: 60, durationMinutes: 30, on: start))
        XCTAssertNil(geometry.movedStart(from: start, by: .nan, durationMinutes: 30, on: start))
        XCTAssertNil(geometry.movedStart(from: start, by: .infinity, durationMinutes: 30, on: start))
    }

    private var testCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testPositionAndHeightUseMinutePrecision() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let geometry = TimelineGeometry(items: [], hourHeight: 80, calendar: calendar)
        let date = calendar.date(
            from: DateComponents(year: 2026, month: 10, day: 26, hour: 8, minute: 30)
        )!

        XCTAssertEqual(geometry.yPosition(for: date), 120, accuracy: 0.001)
        XCTAssertEqual(geometry.height(for: 45), 60, accuracy: 0.001)
    }

    func testTimelineExpandsToIncludeLateItem() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(
            from: DateComponents(year: 2026, month: 10, day: 26, hour: 21, minute: 30)
        )!
        let item = PlannerItem(
            title: "Late task",
            day: start,
            scheduledStart: start,
            durationMinutes: 60
        )

        let geometry = TimelineGeometry(items: [item], calendar: calendar)

        XCTAssertEqual(geometry.startHour, 7)
        XCTAssertEqual(geometry.endHour, 23)
    }

    func testTimelineIncludesLateCurrentTimeWithoutItems() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let referenceDate = calendar.date(
            from: DateComponents(year: 2026, month: 10, day: 26, hour: 22, minute: 15)
        )!
        let geometry = TimelineGeometry(
            items: [],
            referenceDate: referenceDate,
            calendar: calendar
        )

        XCTAssertEqual(geometry.startHour, 7)
        XCTAssertEqual(geometry.endHour, 23)
        XCTAssertTrue(geometry.contains(referenceDate))
    }

    func testDraftIntervalsExpandTheTimelineWithoutPersistentItems() {
        let early = testCalendar.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 5))!
        let late = testCalendar.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 23, minute: 30))!
        let geometry = TimelineGeometry(items: [], additionalIntervals: [
            DateInterval(start: early, duration: 1800), DateInterval(start: late, duration: 1800)
        ], calendar: testCalendar)
        XCTAssertEqual(geometry.startHour, 5)
        XCTAssertEqual(geometry.endHour, 24)
        XCTAssertTrue(geometry.contains(early))
        XCTAssertTrue(geometry.contains(late))
    }
}

