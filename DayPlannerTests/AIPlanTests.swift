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

    func testContextEncodesUnscheduledItemAndOptsInToIntentChecks() throws {
        let day = date()
        let existing = PlannerItem(title: "Errand", day: day, scheduledStart: nil, durationMinutes: 30, createdAt: day)
        let context = try AIPlanningContext(day: day, prompt: "Plan my day", existing: [existing],
                                            now: date(14), calendar: calendar)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(context)) as? [String: Any])
        let items = try XCTUnwrap(payload["existingItems"] as? [[String: Any]])
        XCTAssertTrue(items.first?["startMinute"] is NSNull)
        XCTAssertEqual(payload["checksIntent"] as? Bool, true)
    }

    func testContextSharesTheOtherDayWithoutItsSavedItemIDs() throws {
        let today = date(14, hour: 10)
        let source = PlannerItem(title: "Gym", day: today, scheduledStart: date(14, hour: 9),
                                 durationMinutes: 45, isCompleted: true, createdAt: date(14))
        let reference = AIPlanningContext.ReferenceDay(day: today, items: [source], calendar: calendar)
        let context = try AIPlanningContext(day: date(), prompt: "Copy everything from today to tomorrow.",
                                            existing: [], now: today, calendar: calendar, referenceDay: reference)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(context)) as? [String: Any])
        XCTAssertEqual(payload["day"] as? String, "2026-11-15")
        XCTAssertTrue((payload["existingItems"] as? [[String: Any]])?.isEmpty == true)
        let day = try XCTUnwrap(payload["referenceDay"] as? [String: Any])
        XCTAssertEqual(day["day"] as? String, "2026-11-14")
        let blocks = try XCTUnwrap(day["items"] as? [[String: Any]])
        let block = try XCTUnwrap(blocks.first)
        XCTAssertEqual(block["startMinute"] as? Int, 540)
        XCTAssertEqual(block["durationMinutes"] as? Int, 45)
        XCTAssertEqual(block["isCompleted"] as? Bool, true)
        XCTAssertNil(block["id"])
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

    func testReplanMovesAndResizesInPlaceAndReusesSpaceFreedByRemoval() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let createdAt = date(14, hour: 9)
        let now = date(14, hour: 10)
        let study = try addScheduled("Study", hour: 9, store: store, createdAt: createdAt)
        let groceries = try addScheduled("Groceries", hour: 10, store: store, createdAt: createdAt)
        let meeting = try addScheduled("Meeting", hour: 11, store: store, createdAt: createdAt)
        let originals = [AIPlanOriginal(study), AIPlanOriginal(groceries)]
        let proposal = AIPlanDraft(summary: "", items: [item("Read", minute: 540)],
            updates: [AIPlanUpdate(id: study.id, startMinute: 600, durationMinutes: 45)],
            removals: [groceries.id])

        let preview = try store.validateProposal(proposal, on: date(), originals: originals, now: now, calendar: calendar)
        XCTAssertEqual(preview.first(where: { $0.id == study.id })?.start, date(hour: 10))
        XCTAssertEqual(preview.first(where: { $0.id == groceries.id })?.isRemoval, true)
        XCTAssertEqual(study.scheduledStart, date(hour: 9))
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).count, 3)
        XCTAssertFalse(container.mainContext.hasChanges)

        try store.applyProposal(proposal, on: date(), originals: originals, now: now, calendar: calendar)
        let saved = try PlannerStore(context: ModelContext(container)).items(on: date(), calendar: calendar)
        let moved = try XCTUnwrap(saved.first { $0.id == study.id })
        XCTAssertEqual(moved.scheduledStart, date(hour: 10))
        XCTAssertEqual(moved.durationMinutes, 45)
        XCTAssertEqual(moved.createdAt, createdAt)
        XCTAssertEqual(moved.updatedAt, now)
        XCTAssertEqual(saved.first(where: { $0.id == meeting.id })?.updatedAt, createdAt)
        XCTAssertEqual(saved.first(where: { $0.title == "Read" })?.scheduledStart, date(hour: 9))
        XCTAssertFalse(saved.contains { $0.id == groceries.id })
    }

    func testReplanRejectsStaleAndStartedTargetsBeforeSavingOtherChanges() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let createdAt = date(14)
        let study = try addScheduled("Study", hour: 9, store: store, createdAt: createdAt)
        let errands = try addScheduled("Errands", hour: 10, store: store, createdAt: createdAt)
        let originals = [AIPlanOriginal(study), AIPlanOriginal(errands)]
        let proposal = AIPlanDraft(summary: "", items: [item("Read", minute: nil)],
            updates: [AIPlanUpdate(id: errands.id, startMinute: 660, durationMinutes: 30)],
            removals: [study.id])

        XCTAssertThrowsError(try store.applyProposal(proposal, on: date(), originals: originals,
                                                     now: date(hour: 9), calendar: calendar))
        try store.toggleCompletion(study, now: date(14, hour: 21))
        XCTAssertThrowsError(try store.applyProposal(proposal, on: date(), originals: originals,
                                                     now: date(hour: 8), calendar: calendar))
        XCTAssertEqual(errands.scheduledStart, date(hour: 10))
        XCTAssertEqual(errands.updatedAt, createdAt)
        XCTAssertTrue(study.isCompleted)
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).count, 2)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testCarryForwardMovesTheOriginalMissedAndCurrentBlocksWithoutDuplicates() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let createdAt = date(14)
        let now = date(hour: 10, minute: 15)
        let missed = try addScheduled("Study", hour: 8, store: store, createdAt: createdAt)
        let current = try addScheduled("Errand", hour: 10, store: store, createdAt: createdAt)
        let completed = try addScheduled("Read", hour: 9, store: store, createdAt: createdAt)
        try store.toggleCompletion(completed, now: date(hour: 9, minute: 30))
        let originals = [missed, current, completed].map { AIPlanOriginal($0) }
        let moves = [
            AIPlanUpdate(id: missed.id, startMinute: 660, durationMinutes: 30),
            AIPlanUpdate(id: current.id, startMinute: 690, durationMinutes: 30),
        ]
        let ids = Set(moves.map(\.id))
        let ordinary = AIPlanDraft(summary: "", items: [], updates: moves)
        XCTAssertThrowsError(try store.applyProposal(ordinary, on: date(), originals: originals,
                                                     now: now, calendar: calendar))
        let invalid = AIPlanDraft(summary: "", items: [],
                                  updates: moves + [AIPlanUpdate(id: completed.id, startMinute: 720, durationMinutes: 30)],
                                  carryForwardItemIDs: ids.union([completed.id]))
        XCTAssertThrowsError(try store.applyProposal(invalid, on: date(), originals: originals,
                                                     now: now, calendar: calendar))
        let proposal = AIPlanDraft(summary: "", items: [], updates: moves, carryForwardItemIDs: ids)
        let preview = try store.validateProposal(proposal, on: date(), originals: originals, now: now, calendar: calendar)
        XCTAssertEqual(Set(preview.map(\.id)), ids)
        XCTAssertEqual(missed.scheduledStart, date(hour: 8))
        try store.applyProposal(proposal, on: date(), originals: originals, now: now, calendar: calendar)
        let saved = try PlannerStore(context: ModelContext(container)).items(on: date(), calendar: calendar)
        XCTAssertEqual(Set(saved.map(\.id)), ids.union([completed.id]))
        XCTAssertEqual(saved.first { $0.id == missed.id }?.scheduledStart, date(hour: 11))
        XCTAssertEqual(saved.first { $0.id == current.id }?.scheduledStart, date(hour: 11, minute: 30))
        for block in saved where ids.contains(block.id) {
            XCTAssertEqual(block.createdAt, createdAt)
            XCTAssertEqual(block.updatedAt, now)
        }
    }

    func testReplanExtendsTheActiveBlockInPlaceUsingTheCommandTime() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let study = try addScheduled("Study", hour: 9, store: store, createdAt: date(14))
        let originals = [AIPlanOriginal(study)]
        let draft = AIPlanDraft(summary: "", items: [],
                                updates: [AIPlanUpdate(id: study.id, startMinute: 540, durationMinutes: 90)])
        let submittedAt = date(hour: 9, minute: 15)
        let reviewTime = date(hour: 9, minute: 35)
        XCTAssertThrowsError(try store.validateProposal(draft, on: date(), originals: originals,
                                                        now: reviewTime, calendar: calendar))
        let preview = try store.validateProposal(draft, on: date(), originals: originals, now: reviewTime,
                                                 calendar: calendar, replanningFrom: submittedAt)
        XCTAssertEqual(preview.first?.id, study.id)
        XCTAssertEqual(preview.first?.start, date(hour: 9))
        XCTAssertEqual(study.durationMinutes, 30)
        try store.applyProposal(draft, on: date(), originals: originals, now: reviewTime,
                                calendar: calendar, replanningFrom: submittedAt)
        XCTAssertEqual(study.durationMinutes, 90)
        XCTAssertEqual(study.scheduledStart, date(hour: 9))
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).count, 1)
    }

    private func addScheduled(_ title: String, hour: Int, store: PlannerStore, createdAt: Date) throws -> PlannerItem {
        var draft = PlannerItemDraft(day: date(), scheduledStart: date(hour: hour), calendar: calendar)
        draft.title = title
        draft.durationMinutes = 30
        return try store.add(from: draft, on: date(), now: createdAt, calendar: calendar)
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

    func testSuggestionMovesRejectConflictsAndNeverSaveDraftChanges() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        var fixed = PlannerItemDraft(day: date(), scheduledStart: date(hour: 9), calendar: calendar)
        fixed.title = "Existing"
        fixed.durationMinutes = 30
        let saved = try store.add(from: fixed, on: date(), now: date(14), calendar: calendar)
        let study = item("Study", minute: 600)
        let walk = item("Walk", minute: 660)
        let session = AIPlanSession(day: date())
        session.proposal = AIPlanDraft(summary: "", items: [study, walk])

        try session.editSuggestion(study.id, title: "Python", start: date(hour: 12), durationMinutes: 45,
                                   store: store, now: date(14), calendar: calendar)
        XCTAssertEqual(session.proposal?.items.first?.id, study.id)
        XCTAssertEqual(session.proposal?.items.first?.startMinute, 720)
        XCTAssertEqual(session.proposal?.items.last?.startMinute, 660)
        XCTAssertEqual(session.previewBlocks.first(where: { $0.id == study.id })?.title, "Python")
        XCTAssertEqual(session.previewBlocks.first(where: { $0.id == study.id })?.durationMinutes, 45)

        for hour in [9, 11] {
            XCTAssertThrowsError(try session.editSuggestion(study.id, title: "Python", start: date(hour: hour),
                                                            durationMinutes: 45, store: store, now: date(14),
                                                            calendar: calendar))
            XCTAssertEqual(session.proposal?.items.first?.startMinute, 720)
        }
        try session.removeSuggestion(walk.id, store: store, now: date(14), calendar: calendar)
        XCTAssertEqual(session.proposal?.items.count, 1)
        XCTAssertEqual(session.previewBlocks.map(\.id), [study.id])
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).map(\.id), [saved.id])
        XCTAssertEqual(saved.updatedAt, date(14))
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testExpiredDraftItemsCanBeFixedOneAtATime() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let session = AIPlanSession(day: date())
        let first = item("First", minute: 540)
        let second = item("Second", minute: 600)
        session.proposal = AIPlanDraft(summary: "", items: [first, second])
        try session.editSuggestion(first.id, title: first.title, start: date(hour: 12),
                                   durationMinutes: first.durationMinutes, store: store, now: date(hour: 11), calendar: calendar)
        try session.editSuggestion(second.id, title: second.title, start: date(hour: 13),
                                   durationMinutes: second.durationMinutes, store: store, now: date(hour: 11), calendar: calendar)
        XCTAssertEqual(session.proposal?.items.map(\.startMinute), [720, 780])
        XCTAssertTrue(try store.items(on: date(), calendar: calendar).isEmpty)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testUndoingMoveChecksTheRestoredSlotAndAnEditedTitleSavesInPlace() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let saved = try addScheduled("Study", hour: 9, store: store, createdAt: date(14))
        let original = AIPlanOriginal(saved)
        let occupyingOldSlot = item("Read", minute: 540)
        let renamedMove = AIPlanUpdate(id: saved.id, startMinute: 600, durationMinutes: 45, title: "Python")
        let draft = AIPlanDraft(summary: "", items: [occupyingOldSlot], updates: [renamedMove])
        let invalidUndo = AIPlanDraft(summary: "", items: [occupyingOldSlot])

        XCTAssertThrowsError(try store.validateProposalEdit(invalidUndo, id: saved.id, on: date(),
                                                             originals: [original], now: date(14), calendar: calendar))
        let preview = try store.validateProposalEdit(draft, id: saved.id, on: date(),
                                                     originals: [original], now: date(14), calendar: calendar)
        XCTAssertEqual(preview.first(where: { $0.id == saved.id })?.title, "Python")
        XCTAssertEqual(saved.title, "Study")
        XCTAssertEqual(saved.scheduledStart, date(hour: 9))
        XCTAssertFalse(container.mainContext.hasChanges)
        try store.applyProposal(draft, on: date(), originals: [original], now: date(14, hour: 1), calendar: calendar)
        XCTAssertEqual(saved.id, original.id)
        XCTAssertEqual(saved.title, "Python")
        XCTAssertEqual(saved.scheduledStart, date(hour: 10))
        XCTAssertEqual(saved.createdAt, date(14))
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
            let store = PlannerStore(context: writable.mainContext)
            _ = try addScheduled("Original", hour: 9, store: store, createdAt: date(14))
            _ = try store.add(title: "Keep me", on: date(), now: date(14, hour: 1))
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
        let existing = try store.items(on: date(), calendar: calendar)
        XCTAssertEqual(existing.map(\.title), ["Original", "Keep me"])
        let original = try XCTUnwrap(existing.first)
        let removal = try XCTUnwrap(existing.last)
        let revisions = AIPlanDraft(summary: "", items: [item("New", minute: 540)], updates: [
            AIPlanUpdate(id: original.id, startMinute: 600, durationMinutes: 45)
        ], removals: [removal.id])
        let snapshots = existing.map { AIPlanOriginal($0) }
        XCTAssertThrowsError(try store.applyProposal(revisions, on: date(), originals: snapshots,
                                                     now: date(14, hour: 2), calendar: calendar))
        XCTAssertEqual(try store.items(on: date(), calendar: calendar).map { AIPlanOriginal($0) }, snapshots)
        let persisted = try PlannerStore(context: ModelContext(container)).items(on: date(), calendar: calendar)
        XCTAssertEqual(persisted.map { AIPlanOriginal($0) }, snapshots)
        XCTAssertFalse(container.mainContext.hasChanges)
    }
}
