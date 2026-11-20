import SwiftData
import XCTest
@testable import DayPlanner

@MainActor
final class AIPlanTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Paris")!
        return value
    }

    private func date(_ day: Int = 15, hour: Int = 0, minute: Int = 0, second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute, second: second))!
    }

    private func item(_ title: String, minute: Int?, duration: Int = 30) -> AIPlanItem {
        AIPlanItem(title: title, startMinute: minute, durationMinutes: duration, durationIsEstimate: true, note: "")
    }

    func testContextRoundsRemainingTimeAndKeepsDestinationAndTimeZone() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let today = date(14, hour: 9, minute: 15).addingTimeInterval(0.5)
        let context = try AIPlanningContext(day: today, prompt: "Study", existing: [], now: today, calendar: calendar)
        XCTAssertEqual(context.day, "2026-11-14")
        XCTAssertEqual(context.timeZone, "Europe/Paris")
        XCTAssertEqual(context.earliestStartMinute, 570)
        let tomorrow = try AIPlanningContext(day: date(), prompt: "Study", existing: [], now: today, calendar: calendar)
        XCTAssertEqual(tomorrow.earliestStartMinute, 0)
        let late = date(14, hour: 23, minute: 59)
        XCTAssertEqual(try AIPlanningContext(day: late, prompt: "Study", existing: [], now: late,
                                             calendar: calendar).earliestStartMinute, 1440)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testApplyPersistsWholeProposalOnCapturedDayAndPreservesExistingItems() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let now = date(14, hour: 10)
        let original = try store.add(title: "Existing", on: date(), now: now)
        let id = original.id
        let proposal = AIPlanDraft(summary: "A balanced day", items: [
            item("  Python  ", minute: 9 * 60, duration: 60), item("Groceries", minute: nil),
        ])
        try store.validateProposal(proposal, on: date(), now: now, calendar: calendar)
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).count, 1)
        XCTAssertFalse(container.mainContext.hasChanges)
        try store.applyProposal(proposal, on: date(), now: now, calendar: calendar)
        let verification = PlannerStore(context: ModelContext(container))
        let saved = try verification.items(on: date(), calendar: calendar)
        XCTAssertEqual(saved.count, 3)
        XCTAssertTrue(try verification.items(on: date(14), calendar: calendar).isEmpty)
        XCTAssertEqual(saved.first(where: { $0.id == id })?.updatedAt, now)
        let python = try XCTUnwrap(saved.first(where: { $0.title == "Python" }))
        XCTAssertEqual(python.scheduledStart, date(hour: 9))
        XCTAssertEqual(python.createdAt, now)
        XCTAssertEqual(python.updatedAt, now)
        XCTAssertFalse(python.isCompleted)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testMutualOverlapRejectsAllAdditionsBeforeAnyInsertion() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let proposal = AIPlanDraft(summary: "", items: [item("One", minute: 540, duration: 60), item("Two", minute: 570)])
        XCTAssertThrowsError(try store.applyProposal(proposal, on: date(), now: date(14), calendar: calendar))
        XCTAssertTrue(try store.items(on: date(), calendar: calendar).isEmpty)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testFreshConflictAfterPreviewLeavesExistingCompletionAndTimestampsUntouched() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let proposal = AIPlanDraft(summary: "", items: [item("First", minute: 540), item("Second", minute: 600)])
        try store.validateProposal(proposal, on: date(), now: date(14), calendar: calendar)
        var existingDraft = PlannerItemDraft(day: date(), scheduledStart: date(hour: 10), calendar: calendar)
        existingDraft.title = "Fixed commitment"
        existingDraft.isCompleted = true
        let existing = try store.add(from: existingDraft, on: date(), now: date(14), calendar: calendar)
        XCTAssertThrowsError(try store.applyProposal(proposal, on: date(), now: date(14), calendar: calendar))
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).map(\.id), [existing.id])
        XCTAssertTrue(existing.isCompleted)
        XCTAssertEqual(existing.completedAt, date(14))
        XCTAssertEqual(existing.updatedAt, date(14))
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testExpiredStartKeepsSessionProposalForEditing() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let session = AIPlanSession(day: date())
        session.proposal = AIPlanDraft(summary: "Keep this", items: [item("Study", minute: 540)])
        XCTAssertFalse(session.apply(store: store, now: date(hour: 9, minute: 1)))
        XCTAssertEqual(session.proposal?.items.first?.title, "Study")
        XCTAssertNotNil(session.errorMessage)
        XCTAssertTrue(try store.items(on: date()).isEmpty)
    }

    func testMissingDSTTimeIsRejectedAndCapturedTomorrowBecomesToday() throws {
        let missingDay = calendar.date(from: DateComponents(year: 2027, month: 3, day: 28))!
        XCTAssertThrowsError(try AIPlanRules.startDate(minute: 150, on: missingDay, calendar: calendar))
        XCTAssertNoThrow(try AIPlanRules.validateDay(date(), now: date(hour: 8), calendar: calendar))
        XCTAssertThrowsError(try AIPlanRules.validateDay(date(14), now: date(), calendar: calendar))
        XCTAssertThrowsError(try AIPlanRules.validateDay(date(17), now: date(), calendar: calendar))
    }

    func testMidnightFinishIsValidButCrossingBoundaryIsRejected() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let late = AIPlanDraft(summary: "", items: [item("Read", minute: 1425, duration: 15)])
        try store.applyProposal(late, on: date(), now: date(14), calendar: calendar)
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).first?.scheduledEnd, date(16))
        let invalid = AIPlanDraft(summary: "", items: [item("Too long", minute: 1425, duration: 30)])
        XCTAssertThrowsError(try store.applyProposal(invalid, on: date(), now: date(14), calendar: calendar))
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).count, 1)
    }

    func testInvalidAndEmptyProposalsNeverInsertAnything() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        for items in [[], [item("", minute: nil)], [item("Study", minute: 1440)],
                      [item("Study", minute: nil, duration: 1)], Array(repeating: item("Extra", minute: nil), count: 25)] {
            XCTAssertThrowsError(try store.applyProposal(AIPlanDraft(summary: "", items: items), on: date(),
                                                        now: date(14), calendar: calendar))
        }
        XCTAssertTrue(try store.items(on: date(), calendar: calendar).isEmpty)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testAppliedPlanSurvivesDiskReopenWithoutSchemaChanges() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "plan.store")
        do {
            let container = try PlannerPersistence.makeContainer(url: url)
            try PlannerStore(context: container.mainContext).applyProposal(
                AIPlanDraft(summary: "", items: [item("Persist me", minute: 600)]),
                on: date(), now: date(14), calendar: calendar)
        }
        let reopened = try PlannerPersistence.makeContainer(url: url)
        XCTAssertEqual(try PlannerStore(context: reopened.mainContext).items(on: date(), calendar: calendar).first?.title,
                       "Persist me")
    }

    func testFailedReadOnlySaveRollsBackWholeProposalAndRetainsDraft() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "read-only.store")
        do {
            let writable = try PlannerPersistence.makeContainer(url: url)
            _ = try PlannerStore(context: writable.mainContext).add(title: "Original", on: date(), now: date(14))
        }
        let schema = Schema([PlannerItem.self])
        let config = ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        container.mainContext.autosaveEnabled = false
        let session = AIPlanSession(day: date())
        session.proposal = AIPlanDraft(summary: "Keep for retry", items: [item("New one", minute: nil), item("New two", minute: nil)])
        let store = PlannerStore(context: container.mainContext)
        XCTAssertFalse(session.apply(store: store, now: date(14)))
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(session.proposal?.items.count, 2)
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).map(\.title), ["Original"])
        XCTAssertEqual(try PlannerStore(context: ModelContext(container)).items(on: date(), calendar: calendar).count, 1)
        XCTAssertFalse(container.mainContext.hasChanges)
    }
}
