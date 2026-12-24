import SwiftData
import XCTest
@testable import DayPlanner

@MainActor
final class PlannerStoreTests: XCTestCase {
    func testCaptureTrimsTitleAndPersistsOnlyOnSelectedDay() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let today = Date.now
        let tomorrow = PlannerDay.tomorrow.date(relativeTo: today)

        let item = try store.add(title: "  Pack lunch \n", on: tomorrow)
        let verification = PlannerStore(context: ModelContext(container))

        XCTAssertTrue(try verification.items(on: today).isEmpty)
        let saved = try XCTUnwrap(verification.items(on: tomorrow).first)
        XCTAssertEqual(saved.id, item.id)
        XCTAssertEqual(saved.title, "Pack lunch")
        XCTAssertNil(saved.scheduledStart)
        XCTAssertEqual(saved.createdAt, saved.updatedAt)
    }

    func testDiscardingDraftDoesNotChangePersistedItem() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let item = try store.add(title: "Original", on: .now)
        var draft = PlannerItemDraft(item: item)
        draft.title = "Uncommitted edit"
        draft.isCompleted = true

        let verification = PlannerStore(context: ModelContext(container))
        let saved = try XCTUnwrap(verification.items(on: item.day).first)
        XCTAssertEqual(saved.title, "Original")
        XCTAssertFalse(saved.isCompleted)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testRejectedOverlapDoesNotPartiallySaveOtherEdits() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let day = Calendar.current.startOfDay(for: .now)
        let occupied = try store.add(title: "Occupied", on: day)
        var occupiedDraft = PlannerItemDraft(item: occupied)
        occupiedDraft.isScheduled = true
        occupiedDraft.startTime = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: day)!
        occupiedDraft.durationMinutes = 60
        try store.update(occupied, from: occupiedDraft)

        let item = try store.add(title: "Original", on: day)
        let originalTimestamp = item.updatedAt
        var draft = PlannerItemDraft(item: item)
        draft.title = "Should not save"
        draft.isScheduled = true
        draft.startTime = occupiedDraft.startTime
        draft.isCompleted = true

        XCTAssertThrowsError(try store.update(item, from: draft))
        XCTAssertEqual(item.title, "Original")
        XCTAssertNil(item.scheduledStart)
        XCTAssertFalse(item.isCompleted)
        XCTAssertEqual(item.updatedAt, originalTimestamp)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testSchedulingUnschedulingAndCompletionPreserveIdentityAndCreationDate() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let createdAt = Date.now.addingTimeInterval(-600)
        let item = try store.add(title: "Walk", on: .now, now: createdAt)
        let id = item.id
        var draft = PlannerItemDraft(item: item)
        draft.isScheduled = true
        draft.startTime = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: item.day)!
        try store.update(item, from: draft, now: createdAt.addingTimeInterval(60))
        XCTAssertNotNil(item.scheduledStart)

        draft.isScheduled = false
        try store.update(item, from: draft, now: createdAt.addingTimeInterval(120))
        XCTAssertNil(item.scheduledStart)
        let completionDate = createdAt.addingTimeInterval(180)
        try store.toggleCompletion(item, now: completionDate)
        XCTAssertEqual(item.completedAt, completionDate)
        XCTAssertEqual(item.updatedAt, completionDate)

        try store.toggleCompletion(item, now: createdAt.addingTimeInterval(240))
        XCTAssertNil(item.completedAt)
        XCTAssertEqual(item.id, id)
        XCTAssertEqual(item.createdAt, createdAt)
        XCTAssertEqual(item.updatedAt, createdAt.addingTimeInterval(240))
    }

    func testDeleteIsPersisted() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let item = try store.add(title: "Remove me", on: .now)
        let day = item.day
        try store.delete(item)
        let verification = PlannerStore(context: ModelContext(container))
        XCTAssertTrue(try verification.items(on: day).isEmpty)
    }

    func testUndoDeletionRestoresIdentityAndExactCalendarDetails() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        let start = try XCTUnwrap(calendar.date(bySettingHour: 9, minute: 7, second: 0, of: day))
        let createdAt = day.addingTimeInterval(-900)
        let completedAt = day.addingTimeInterval(-600)
        let restoredAt = day.addingTimeInterval(-300)
        let event = CalendarImportEvent(id: "calendar-occurrence",
                                        slot: CalendarImportSlot(title: "Meeting", start: start,
                                                                 end: start.addingTimeInterval(25 * 60)))
        _ = try store.importCalendarEvents([event], on: day, now: createdAt)
        let item = try XCTUnwrap(store.items(on: day).first)
        let originalID = item.id
        try store.toggleCompletion(item, now: completedAt)

        let deleted = try store.delete(item)
        XCTAssertTrue(try PlannerStore(context: ModelContext(container)).items(on: day).isEmpty)
        try store.restoreDeletedItem(deleted, now: restoredAt)

        let verification = PlannerStore(context: ModelContext(container))
        let restored = try XCTUnwrap(verification.items(on: day).first)
        XCTAssertEqual(restored.id, originalID)
        XCTAssertEqual(restored.title, "Meeting")
        XCTAssertEqual(restored.day, day)
        XCTAssertEqual(restored.scheduledStart, start)
        XCTAssertEqual(restored.durationMinutes, 25)
        XCTAssertEqual(restored.calendarImportID, "calendar-occurrence")
        XCTAssertTrue(restored.isCompleted)
        XCTAssertEqual(restored.createdAt, createdAt)
        XCTAssertEqual(restored.completedAt, completedAt)
        XCTAssertEqual(restored.updatedAt, restoredAt)
        XCTAssertThrowsError(try store.restoreDeletedItem(deleted))
        XCTAssertEqual(try verification.items(on: day).map(\.id), [originalID])
    }

    func testUndoDeletionRejectsANewBlockInTheOriginalSlot() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let day = Calendar.current.startOfDay(for: .now)
        let start = try XCTUnwrap(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day))
        var draft = PlannerItemDraft(day: day, scheduledStart: start)
        draft.title = "Original"
        let original = try store.add(from: draft, on: day)
        let deleted = try store.delete(original)
        draft.title = "New plan"
        let replacement = try store.add(from: draft, on: day)

        XCTAssertThrowsError(try store.restoreDeletedItem(deleted)) { error in
            guard case PlannerError.restoreOverlap("New plan") = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
        let verification = PlannerStore(context: ModelContext(container))
        XCTAssertEqual(try verification.items(on: day).map(\.id), [replacement.id])
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testUndoDeletionDoesNotDuplicateAReimportedCalendarEvent() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        let start = try XCTUnwrap(calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day))
        func event(at start: Date) -> CalendarImportEvent {
            CalendarImportEvent(id: "calendar-occurrence",
                                slot: CalendarImportSlot(title: "Meeting", start: start,
                                                         end: start.addingTimeInterval(30 * 60)))
        }
        _ = try store.importCalendarEvents([event(at: start)], on: day)
        let original = try XCTUnwrap(store.items(on: day).first)
        let deleted = try store.delete(original)
        let updatedStart = start.addingTimeInterval(3600)
        _ = try store.importCalendarEvents([event(at: updatedStart)], on: day)

        XCTAssertThrowsError(try store.restoreDeletedItem(deleted)) { error in
            guard case PlannerError.itemAlreadyRestored = error else { return XCTFail("Unexpected error: \(error)") }
        }
        let verification = PlannerStore(context: ModelContext(container))
        XCTAssertEqual(try verification.items(on: day).map(\.scheduledStart), [updatedStart])
    }

    func testRejectedScheduledCaptureDoesNotLeaveAnUnscheduledCopy() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let day = Calendar.current.startOfDay(for: .now)
        var draft = PlannerItemDraft(day: day)
        draft.title = "Existing"
        draft.isScheduled = true
        draft.startTime = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: day)!
        try store.add(from: draft, on: day)

        draft.title = "Conflicting new item"
        XCTAssertThrowsError(try store.add(from: draft, on: day))
        let saved = try store.items(on: day)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.title, "Existing")
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testReschedulingPersistsOnlyStartAndUpdatedTimestamp() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let day = Calendar.current.startOfDay(for: .now)
        let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
        let created = day.addingTimeInterval(-600)
        var draft = PlannerItemDraft(day: day, scheduledStart: start)
        draft.title = "Completed plan"
        draft.durationMinutes = 45
        draft.isCompleted = true
        let item = try store.add(from: draft, on: day, now: created)
        let other = try store.add(title: "Leave alone", on: day, now: created)
        let newStart = start.addingTimeInterval(90 * 60)
        let updated = created.addingTimeInterval(120)

        try store.reschedule(item, to: newStart, now: updated)
        let verification = PlannerStore(context: ModelContext(container))
        let saved = try XCTUnwrap(verification.items(on: day).first { $0.id == item.id })
        XCTAssertEqual(saved.scheduledStart, newStart)
        XCTAssertEqual(saved.day, day)
        XCTAssertEqual(saved.title, "Completed plan")
        XCTAssertEqual(saved.durationMinutes, 45)
        XCTAssertTrue(saved.isCompleted)
        XCTAssertEqual(saved.completedAt, created)
        XCTAssertEqual(saved.createdAt, created)
        XCTAssertEqual(saved.updatedAt, updated)
        XCTAssertEqual(other.updatedAt, created)
        XCTAssertNil(other.scheduledStart)

        try store.reschedule(item, to: newStart, now: updated.addingTimeInterval(120))
        XCTAssertEqual(item.updatedAt, updated)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testRejectedMoveLeavesBothBlocksUnchanged() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let day = Calendar.current.startOfDay(for: .now)
        let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
        var draft = PlannerItemDraft(day: day, scheduledStart: start)
        draft.title = "First"
        let first = try store.add(from: draft, on: day)
        draft.title = "Second"
        draft.startTime = start.addingTimeInterval(60 * 60)
        let second = try store.add(from: draft, on: day)
        let originalUpdated = first.updatedAt

        XCTAssertThrowsError(try store.reschedule(first, to: start.addingTimeInterval(45 * 60)))
        XCTAssertEqual(first.scheduledStart, start)
        XCTAssertEqual(first.updatedAt, originalUpdated)
        XCTAssertEqual(second.scheduledStart, draft.startTime)
        XCTAssertFalse(container.mainContext.hasChanges)
        let verification = PlannerStore(context: ModelContext(container))
        XCTAssertEqual(try verification.items(on: day).first { $0.id == first.id }?.scheduledStart, start)
    }

    func testMoveCannotChangeDayOrScheduleAnUnscheduledItem() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let day = Calendar.current.startOfDay(for: .now)
        let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
        var draft = PlannerItemDraft(day: day, scheduledStart: start)
        draft.title = "Scheduled"
        let scheduled = try store.add(from: draft, on: day)
        let unscheduled = try store.add(title: "Unscheduled", on: day)
        let tomorrowStart = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        XCTAssertThrowsError(try store.reschedule(scheduled, to: tomorrowStart))
        XCTAssertThrowsError(try store.reschedule(unscheduled, to: start))
        XCTAssertEqual(scheduled.scheduledStart, start)
        XCTAssertNil(unscheduled.scheduledStart)
        XCTAssertFalse(container.mainContext.hasChanges)
    }
}
