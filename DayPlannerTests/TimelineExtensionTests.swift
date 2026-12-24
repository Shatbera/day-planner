import SwiftData
import XCTest
@testable import DayPlanner

@MainActor
final class TimelineExtensionTests: XCTestCase {
    private let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24))!

    private func time(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    private func block(_ title: String, _ hour: Int, _ minute: Int = 0,
                       duration: Int = 60) -> PlannerItem {
        PlannerItem(title: title, day: day, scheduledStart: time(hour, minute), durationMinutes: duration)
    }

    func testPushesOnlyOverlappingNeighborsAndStopsAtAGap() throws {
        let work = block("Work", 15)
        let gym = block("Gym", 16)
        let reading = block("Reading", 18)
        let items = [reading, gym, work]
        let oneHour = try TimelineExtension(itemID: work.id, to: 120, among: items, on: day)
        XCTAssertEqual(oneHour.end, time(17))
        XCTAssertEqual(oneHour.shifts.map(\.itemID), [gym.id])
        XCTAssertEqual(oneHour.shifts.map(\.start), [time(17)])

        let ninetyMinutes = try TimelineExtension(itemID: work.id, to: 150, among: items, on: day)
        XCTAssertEqual(ninetyMinutes.shifts.map(\.itemID), [gym.id, reading.id])
        XCTAssertEqual(ninetyMinutes.shifts.map(\.start), [time(17, 30), time(18, 30)])
        XCTAssertEqual(work.durationMinutes, 60)
        XCTAssertEqual(gym.scheduledStart, time(16))
    }

    func testCalendarAndCompletedBlocksSetALimit() throws {
        let work = block("Work", 15)
        let gym = block("Gym", 16)
        let meeting = block("Meeting", 18)
        meeting.calendarImportID = "meeting"
        let items = [work, gym, meeting]
        XCTAssertEqual(try TimelineExtension(itemID: work.id, to: 120, among: items, on: day).shifts.count, 1)
        for protected in [meeting, gym] {
            protected.isCompleted = true
            XCTAssertThrowsError(try TimelineExtension(itemID: work.id, to: 150, among: items, on: day)) { error in
                guard case PlannerError.extensionBlocked(let title, let start) = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
                XCTAssertEqual(title, protected.title)
                XCTAssertEqual(start, protected.scheduledStart)
            }
        }
        XCTAssertThrowsError(try TimelineExtension(itemID: meeting.id, to: 90, among: items, on: day))
    }

    func testExactMidnightFinishIsAllowedAndOverflowIsRejected() throws {
        let work = block("Work", 23, duration: 15)
        let reading = block("Reading", 23, 15, duration: 30)
        let items = [work, reading]
        let plan = try TimelineExtension(itemID: work.id, to: 30, among: items, on: day)
        XCTAssertEqual(plan.shifts.map(\.start), [time(23, 30)])
        XCTAssertThrowsError(try TimelineExtension(itemID: work.id, to: 45, among: items, on: day)) { error in
            guard case PlannerError.pastMidnight = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertThrowsError(try TimelineExtension(itemID: work.id, to: 255, among: items, on: day))
    }

    private func addPair(to store: PlannerStore) throws -> (PlannerItem, PlannerItem) {
        var draft = PlannerItemDraft(day: day, scheduledStart: time(9))
        draft.title = "Work"
        let work = try store.add(from: draft, on: day, now: day)
        draft.title = "Gym"
        draft.startTime = time(9, 30)
        return (work, try store.add(from: draft, on: day, now: day))
    }

    func testOnlyExplicitExtensionMovesTheNextBlockAndUndoRestoresBoth() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let (work, gym) = try addPair(to: store)
        let plan = try TimelineExtension(itemID: work.id, to: 45, among: [work, gym], on: day)
        var draft = PlannerItemDraft(item: work)
        draft.title = "Focus"
        draft.durationMinutes = plan.duration

        XCTAssertThrowsError(try store.update(work, from: draft))
        XCTAssertEqual(work.title, "Work")
        XCTAssertEqual(gym.scheduledStart, time(9, 30))
        XCTAssertFalse(container.mainContext.hasChanges)

        let undo = try store.applyExtension(plan, draft: draft, now: time(8))
        let applied = try PlannerStore(context: ModelContext(container)).items(on: day)
        XCTAssertEqual(applied.first { $0.id == work.id }?.durationMinutes, 45)
        XCTAssertEqual(applied.first { $0.id == work.id }?.title, "Focus")
        XCTAssertEqual(applied.first { $0.id == gym.id }?.scheduledStart, time(9, 45))
        XCTAssertTrue(applied.allSatisfy { $0.createdAt == day && $0.updatedAt == time(8) })

        try store.undoExtension(undo, now: time(8, 15))
        let restored = try PlannerStore(context: ModelContext(container)).items(on: day)
        XCTAssertEqual(restored.first { $0.id == work.id }?.durationMinutes, 30)
        XCTAssertEqual(restored.first { $0.id == gym.id }?.scheduledStart, time(9, 30))
        XCTAssertTrue(restored.allSatisfy { $0.createdAt == day && $0.updatedAt == time(8, 15) })
    }

    func testPreviewAndUndoRejectChangesMadeAfterTheirSnapshots() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let (work, gym) = try addPair(to: store)
        let preview = try TimelineExtension(itemID: work.id, to: 45, among: [work, gym], on: day)
        try store.reschedule(gym, to: time(9, 45))
        XCTAssertThrowsError(try store.applyExtension(preview))

        let fresh = try TimelineExtension(itemID: work.id, to: 60, among: try store.items(on: day), on: day)
        let undo = try store.applyExtension(fresh)
        let latest = try store.items(on: day)
        let moved = try XCTUnwrap(latest.first { $0.id == gym.id })
        try store.toggleCompletion(moved)
        XCTAssertThrowsError(try store.undoExtension(undo))
        let saved = try PlannerStore(context: ModelContext(container)).items(on: day)
        XCTAssertEqual(saved.first { $0.id == work.id }?.durationMinutes, 60)
        XCTAssertEqual(saved.first { $0.id == gym.id }?.scheduledStart, time(10))
    }
}
