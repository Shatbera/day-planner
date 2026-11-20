import XCTest
@testable import DayPlanner

final class PlannerTimeFormatTests: XCTestCase {
    func testDurationLabelsUseHoursAndMinutes() {
        for (minutes, expected) in [(15, "15 min"), (60, "1 hr"), (75, "1 hr 15 min"), (240, "4 hr")] {
            XCTAssertEqual(PlannerTimeFormat.duration(minutes), expected)
        }
    }

    func testRemainingTimeUsesWholeMinutesWithoutShowingSeconds() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        for (seconds, expected) in [(1_500.0, "25 min left"), (1_499.0, "25 min left"),
                                    (61.0, "2 min left"), (60.0, "1 min left"),
                                    (59.0, "Less than a minute left"), (0.1, "Less than a minute left")] {
            XCTAssertEqual(PlannerTimeFormat.remaining(until: now.addingTimeInterval(seconds), at: now), expected)
        }
    }

    func testRemainingTimeUsesHoursForLongerBlocks() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        for (seconds, expected) in [(3_600.0, "1 hr left"), (3_601.0, "1 hr 1 min left"),
                                    (4_500.0, "1 hr 15 min left"), (7_200.0, "2 hr left")] {
            XCTAssertEqual(PlannerTimeFormat.remaining(until: now.addingTimeInterval(seconds), at: now), expected)
        }
    }

    func testRemainingTimeDisappearsAtAndAfterTheScheduledEnd() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertNil(PlannerTimeFormat.remaining(until: now, at: now))
        XCTAssertNil(PlannerTimeFormat.remaining(until: now.addingTimeInterval(-60), at: now))
    }

    func testRemainingTimeFollowsTheProvidedClock() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let end = now.addingTimeInterval(25 * 60)
        XCTAssertEqual(PlannerTimeFormat.remaining(until: end, at: now), "25 min left")
        XCTAssertEqual(PlannerTimeFormat.remaining(until: end, at: now.addingTimeInterval(60)), "24 min left")
        XCTAssertEqual(PlannerTimeFormat.remaining(until: end, at: end.addingTimeInterval(-30)), "Less than a minute left")
    }

    func testHourLabelsDistinguishMidnightAndNoon() {
        XCTAssertEqual(PlannerTimeFormat.hour(0), "12 AM")
        XCTAssertEqual(PlannerTimeFormat.hour(7), "7 AM")
        XCTAssertEqual(PlannerTimeFormat.hour(12), "12 PM")
        XCTAssertEqual(PlannerTimeFormat.hour(21), "9 PM")
        XCTAssertEqual(PlannerTimeFormat.hour(24), "12 AM")
    }

    func testTimesUseTwelveHourClockAndPreserveMinutes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_GB")

        for (hour, minute, expected) in [(0, 5, "12:05 AM"), (12, 0, "12:00 PM"), (21, 30, "9:30 PM")] {
            let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: hour, minute: minute))!
            XCTAssertEqual(PlannerTimeFormat.time(date, calendar: calendar), expected)
        }
    }

    func testRangeRespectsTimeZoneAcrossNoon() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 11, minute: 45))!
        let end = start.addingTimeInterval(30 * 60)

        XCTAssertEqual(PlannerTimeFormat.range(from: start, to: end, calendar: calendar), "11:45 AM–12:15 PM")
        var utc = calendar
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(PlannerTimeFormat.time(start, calendar: utc), "10:45 AM")
    }
}
