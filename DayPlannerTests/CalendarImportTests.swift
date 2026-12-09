import SwiftData
import XCTest
@testable import DayPlanner

@MainActor
final class CalendarImportTests: XCTestCase {
    func testImportKeepsExactTimesAndReportsSavedAndIncomingConflicts() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let day = Calendar.current.startOfDay(for: .now)
        var draft = PlannerItemDraft(day: day, scheduledStart: time(9, 0, on: day))
        draft.title = "Focus"
        draft.durationMinutes = 60
        let focus = try store.add(from: draft, on: day)
        let events = [
            event("Lunch", from: (12, 0), to: (12, 25), on: day),
            event("Appointment", from: (9, 40), to: (10, 5), on: day),
            event("Coffee", from: (12, 10), to: (12, 20), on: day),
            event("Call", from: (12, 25), to: (12, 50), on: day),
            event("Overnight", from: (23, 55), to: (24, 10), on: day)
        ]

        let result = try store.importCalendarEvents(events, on: day)

        XCTAssertEqual(result.importedCount, 2)
        XCTAssertEqual(result.conflicts.map(\.event.title), ["Appointment", "Coffee"])
        XCTAssertEqual(result.conflicts.map { $0.overlaps.map(\.title) }, [["Focus"], ["Lunch"]])
        XCTAssertEqual(result.conflicts.first?.overlaps.first?.end, time(10, 0, on: day))
        let saved = try PlannerStore(context: ModelContext(container)).items(on: day)
        XCTAssertEqual(Set(saved.map(\.title)), Set(["Focus", "Lunch", "Call"]))
        XCTAssertEqual(saved.first { $0.id == focus.id }?.scheduledStart, time(9, 0, on: day))
        let call = try XCTUnwrap(saved.first { $0.title == "Call" })
        XCTAssertEqual(call.scheduledStart, time(12, 25, on: day))
        XCTAssertEqual(call.scheduledEnd, time(12, 50, on: day))
        XCTAssertEqual(call.durationMinutes, 25)
        XCTAssertEqual(call.createdAt, call.updatedAt)
    }

    func testEditsStayIndependentAndReimportSkipsExistingCopy() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let today = Date.now
        let day = PlannerDay.tomorrow.date(relativeTo: today)
        let meeting = event("Meeting", from: (10, 0), to: (10, 25), on: day)
        let first = try store.importCalendarEvents([meeting, meeting], on: day)
        XCTAssertEqual(first.importedCount, 1)
        XCTAssertTrue(try store.items(on: today).isEmpty)

        let saved = try XCTUnwrap(store.items(on: day).first)
        var draft = PlannerItemDraft(item: saved)
        draft.title = "My copy"
        try store.update(saved, from: draft)
        try store.reschedule(saved, to: time(10, 30, on: day))

        let freshStore = PlannerStore(context: ModelContext(container))
        let second = try freshStore.importCalendarEvents([meeting], on: day)
        XCTAssertEqual(second.importedCount, 0)
        XCTAssertEqual(second.alreadyImportedCount, 1)
        let savedAgain = try XCTUnwrap(freshStore.items(on: day).first)
        XCTAssertEqual(savedAgain.id, saved.id)
        XCTAssertEqual(savedAgain.title, "My copy")
        XCTAssertEqual(savedAgain.scheduledStart, time(10, 30, on: day))
        XCTAssertEqual(savedAgain.scheduledEnd, time(10, 55, on: day))

        try freshStore.delete(savedAgain)
        XCTAssertTrue(try freshStore.items(on: day).isEmpty)
        XCTAssertEqual(try freshStore.importCalendarEvents([meeting], on: day).importedCount, 1)
    }

    func testReplanEditsOnlyAuthorizedImportedBlocksAndPreservesTheLocalIdentity() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let now = Date.now
        let day = PlannerDay.tomorrow.date(relativeTo: now)
        let meeting = event("Meeting", from: (10, 0), to: (10, 25), on: day)
        try store.importCalendarEvents([meeting], on: day)
        let saved = try XCTUnwrap(store.items(on: day).first)
        let originals = [AIPlanOriginal(saved)]
        let update = AIPlanUpdate(id: saved.id, startMinute: 600, durationMinutes: 55)
        let protectedDraft = AIPlanDraft(summary: "", items: [], updates: [update])
        XCTAssertThrowsError(try store.validateProposal(protectedDraft, on: day, originals: originals,
                                                         now: now, replanningFrom: now))
        let requested = AIPlanDraft(summary: "", items: [], updates: [update], calendarEditItemIDs: [saved.id])
        let preview = try store.validateProposal(requested, on: day, originals: originals, now: now, replanningFrom: now)
        XCTAssertEqual(preview.first?.id, saved.id)
        XCTAssertEqual(preview.first?.durationMinutes, 55)
        XCTAssertEqual(saved.durationMinutes, 25)
        try store.applyProposal(requested, on: day, originals: originals, now: now, replanningFrom: now)
        XCTAssertEqual(saved.scheduledEnd, time(10, 55, on: day))
        XCTAssertEqual(try store.importCalendarEvents([meeting], on: day).alreadyImportedCount, 1)
        XCTAssertEqual(try store.items(on: day).map(\.id), [saved.id])
    }

    func testBlockedEventCanBeImportedAfterMakingRoom() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let day = Calendar.current.startOfDay(for: .now)
        var draft = PlannerItemDraft(day: day, scheduledStart: time(9, 0, on: day))
        draft.title = "Existing block"
        let existing = try store.add(from: draft, on: day)
        let meeting = event("Meeting", from: (9, 0), to: (9, 25), on: day)

        XCTAssertFalse(store.hasImportableCalendarEvents([meeting], among: [existing], on: day))
        let blocked = try store.importCalendarEvents([meeting], on: day)
        XCTAssertEqual(blocked.importedCount, 0)
        XCTAssertEqual(blocked.conflicts.count, 1)
        try store.delete(existing)
        XCTAssertTrue(store.hasImportableCalendarEvents([meeting], among: try store.items(on: day), on: day))
        XCTAssertTrue(try store.items(on: day).isEmpty)
        let retry = try store.importCalendarEvents([meeting], on: day)
        XCTAssertEqual(retry.importedCount, 1)
        XCTAssertTrue(retry.conflicts.isEmpty)
        XCTAssertFalse(store.hasImportableCalendarEvents([meeting], among: try store.items(on: day), on: day))
    }

    func testFailedImportLeavesNoCopiesInTheStore() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("day-planner-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("default.store")
        let container = try PlannerPersistence.makeContainer(url: url)
        let day = Calendar.current.startOfDay(for: .now)
        let original = try PlannerStore(context: container.mainContext).add(title: "Original", on: day)
        let schema = container.schema
        let configuration = ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)
        let readOnlyContainer = try ModelContainer(for: schema, configurations: [configuration])
        readOnlyContainer.mainContext.autosaveEnabled = false
        let store = PlannerStore(context: readOnlyContainer.mainContext)
        let events = [
            event("First", from: (9, 0), to: (9, 25), on: day),
            event("Second", from: (10, 0), to: (10, 25), on: day)
        ]

        XCTAssertThrowsError(try store.importCalendarEvents(events, on: day))
        XCTAssertEqual(try store.items(on: day).map(\.id), [original.id])
        let reopened = try PlannerPersistence.makeContainer(url: url)
        XCTAssertEqual(try PlannerStore(context: reopened.mainContext).items(on: day).map(\.id), [original.id])
    }

    private func event(
        _ title: String, from start: (Int, Int), to end: (Int, Int), on day: Date
    ) -> CalendarImportEvent {
        CalendarImportEvent(id: title, slot: CalendarImportSlot(
            title: title, start: time(start.0, start.1, on: day), end: time(end.0, end.1, on: day)
        ))
    }

    private func time(_ hour: Int, _ minute: Int, on day: Date) -> Date {
        Calendar.current.date(byAdding: .minute, value: hour * 60 + minute, to: day)!
    }
}
