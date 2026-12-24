import SwiftData
import XCTest
@testable import DayPlanner

@MainActor
final class TimelineMoveTests: XCTestCase {
    private let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23))!

    private func time(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    private func block(_ hour: Int, _ minute: Int = 0, length: Int = 30) -> PlannerItem {
        PlannerItem(title: "Plan", day: day, scheduledStart: time(hour, minute), durationMinutes: length)
    }

    func testInsertInBothDirectionsAcrossSeveralDifferentDurations() throws {
        let a = block(8, length: 60)
        let b = block(9)
        let c = block(9, 30, length: 15)
        let d = block(9, 45, length: 45)
        let items = [c, a, d, b]
        let earlier = try XCTUnwrap(TimelineMove(itemID: d.id, to: .insertion(start: time(9), index: 1),
                                               among: items, on: day))
        XCTAssertEqual(earlier.changes, [d.id: time(9), b.id: time(9, 45), c.id: time(10, 15)])
        XCTAssertEqual(earlier.index, 1)
        let later = try XCTUnwrap(TimelineMove(itemID: a.id, to: .insertion(start: time(8, 45), index: 2),
                                             among: items, on: day))
        XCTAssertEqual(later.changes, [b.id: time(8), c.id: time(8, 30), a.id: time(8, 45)])
        XCTAssertEqual(later.index, 2)
        XCTAssertEqual(a.scheduledStart, time(8))
        XCTAssertEqual(d.scheduledStart, time(9, 45))
    }

    func testGapsAbsorbOnlyTheNecessaryDisplacement() throws {
        let a = block(8)
        let b = block(8, 45)
        let c = block(10)
        let d = block(12)
        let items = [a, b, c, d]
        let earlier = try XCTUnwrap(TimelineMove(itemID: d.id, to: .insertion(start: time(8), index: 0),
                                               among: items, on: day))
        XCTAssertEqual(earlier.changes, [d.id: time(8), a.id: time(8, 30), b.id: time(9)])
        let later = try XCTUnwrap(TimelineMove(itemID: a.id, to: .insertion(start: time(12), index: 3),
                                             among: items, on: day))
        XCTAssertEqual(later.changes, [d.id: time(11, 30), a.id: time(12)])
    }

    func testFixedNeighborsCannotBeDisplacedButCanBePassedWhenThereIsRoom() throws {
        let a = block(8)
        let b = block(8, 30)
        let c = block(9)
        let items = [a, b, c]
        b.calendarImportID = "meeting"
        XCTAssertNil(TimelineMove(itemID: c.id, to: .insertion(start: time(8), index: 0), among: items, on: day))
        XCTAssertNil(TimelineMove(itemID: a.id, to: .insertion(start: time(9), index: 2), among: items, on: day))
        XCTAssertNil(TimelineMove(itemID: b.id, to: .insertion(start: time(9, 15), index: 2), among: items, on: day))
        let free = try XCTUnwrap(TimelineMove(itemID: c.id, to: .time(time(7)), among: items, on: day))
        XCTAssertEqual(free.changes, [c.id: time(7)])
        b.calendarImportID = nil
        b.isCompleted = true
        XCTAssertNil(TimelineMove(itemID: c.id, to: .insertion(start: time(8), index: 0), among: items, on: day))
        b.scheduledStart = time(9)
        c.scheduledStart = time(10)
        let fits = try XCTUnwrap(TimelineMove(itemID: c.id, to: .insertion(start: time(8), index: 0),
                                            among: items, on: day))
        XCTAssertEqual(fits.changes, [c.id: time(8), a.id: time(8, 30)])
    }

    func testEmptySpaceKeepsExistingTimesAndRejectsOverlapsAndMidnightOverflow() throws {
        let a = block(8, 7, length: 45)
        let b = block(9)
        let items = [a, b]
        let free = try XCTUnwrap(TimelineMove(itemID: a.id, to: .time(time(11, 15)), among: items, on: day))
        XCTAssertEqual(free.changes, [a.id: time(11, 15)])
        XCTAssertNil(TimelineMove(itemID: a.id, to: .time(time(8, 30)), among: items, on: day))
        XCTAssertNil(TimelineMove(itemID: a.id, to: .time(time(23, 30)), among: items, on: day))
        XCTAssertNil(TimelineMove(itemID: a.id, to: .insertion(start: time(8), index: 2), among: items, on: day))
        XCTAssertNotNil(TimelineMove(itemID: a.id, to: .time(time(23, 15)), among: items, on: day))
    }

    func testInsertionUsesTouchAndKeepsThePreviousSideNearMidpoint() {
        let a = block(8, length: 60)
        let b = block(9)
        let grid = TimelineGeometry(items: [a, b], hourHeight: 80)
        let start = time(8, 30)
        func insertion(_ translation: CGFloat, previousIndex: Int? = nil) -> TimelineMove.Destination? {
            let drag = TimelineDrag(pickupY: 9, translation: translation)
            return grid.dragDestination(for: drag, from: time(9),
                                        excluding: b.id, among: [a, b], snappedStart: start,
                                        previousIndex: previousIndex)
        }
        XCTAssertEqual(insertion(-75), .insertion(start: start, index: 0))
        XCTAssertEqual(insertion(-25), .insertion(start: start, index: 1))
        XCTAssertEqual(insertion(-49, previousIndex: 0), .insertion(start: start, index: 0))
        XCTAssertEqual(insertion(-51, previousIndex: 1), .insertion(start: start, index: 1))
        XCTAssertEqual(insertion(0), .time(start))
        XCTAssertEqual(insertion(-110), .insertion(start: start, index: 0))
    }

    func testTheDividerBetweenNeighborsIsAnInsertionTarget() throws {
        let a = block(8)
        let b = block(8, 30)
        let c = block(9)
        let items = [a, b, c]
        let grid = TimelineGeometry(items: items, hourHeight: 80)
        let drag = TimelineDrag(pickupY: 9, translation: -50)
        let target = try XCTUnwrap(grid.dragDestination(for: drag, from: time(9),
                                                        excluding: c.id, among: items, snappedStart: time(8, 30),
                                                        previousIndex: nil))
        let move = try XCTUnwrap(TimelineMove(itemID: c.id, to: target, among: items, on: day))
        XCTAssertEqual(move.changes, [c.id: time(8, 30), b.id: time(9)])
    }

    private func preview(_ item: PlannerItem, translation: CGFloat, pickupY: CGFloat = 79, among items: [PlannerItem],
                         previous: TimelineMove? = nil) throws -> TimelineMove {
        let grid = TimelineGeometry(items: items, hourHeight: 80)
        let start = try XCTUnwrap(item.scheduledStart)
        let snapped = grid.movedStart(from: start, by: translation, durationMinutes: item.durationMinutes, on: day)
        let drag = TimelineDrag(pickupY: pickupY, translation: translation)
        let target = try XCTUnwrap(grid.dragDestination(for: drag, from: start,
                                                       excluding: item.id, among: items, snappedStart: snapped,
                                                       previousIndex: previous?.index))
        return try XCTUnwrap(TimelineMove(itemID: item.id, to: target, among: items, on: day))
    }

    func testTheDraggedBlockContinuesInQuarterHoursWhileItsNeighborSwapsSides() throws {
        let long = block(13, 30, length: 120)
        let short = block(15, 30)
        let items = [long, short]
        var last: TimelineMove?
        let distances = Array(0...140) + Array((0..<140).reversed())
        var swaps = 0
        for distance in distances {
            let plan = try preview(short, translation: -CGFloat(distance), pickupY: 29, among: items, previous: last)
            if let last {
                XCTAssertTrue([0, 900].contains(abs(plan.start.timeIntervalSince(last.start))))
                if last.index != plan.index {
                    swaps += 1
                    XCTAssertEqual(plan.start, last.start)
                }
            }
            let neighborStart = plan.changes[long.id] ?? time(13, 30)
            if plan.index == 0 {
                XCTAssertGreaterThanOrEqual(neighborStart, plan.start.addingTimeInterval(1800))
            } else {
                XCTAssertLessThanOrEqual(neighborStart.addingTimeInterval(7200), plan.start)
            }
            last = plan
        }
        XCTAssertEqual(swaps, 2)
    }

    func testAProtectedNeighborRejectsOverlapBeforeTheFingerCrossesItsMidpoint() throws {
        let earlier = block(8, 7)
        let moving = block(9)
        let later = block(10, 7)
        later.calendarImportID = "Appointment"
        let items = [earlier, moving, later]
        let step = try XCTUnwrap(TimelineMove(itemID: moving.id, to: .insertion(start: time(9, 15), index: 1),
                                             among: items, on: day))
        XCTAssertEqual(step.changes, [moving.id: time(9, 15)])
        XCTAssertNil(TimelineMove(itemID: moving.id, to: .insertion(start: time(9, 45), index: 1), among: items, on: day))
    }

    func testTouchSelectsTheSameSlotRegardlessOfWhereTheCardWasPickedUp() throws {
        let neighbor = block(12, length: 60)
        let long = block(13, length: 120)
        let items = [neighbor, long]
        for pickup: CGFloat in [10, 80, 150] {
            let beforeCrossing = try preview(long, translation: -37 - pickup, pickupY: pickup, among: items)
            XCTAssertEqual(beforeCrossing.index, 1)
            let afterCrossing = try preview(long, translation: -44 - pickup, pickupY: pickup, among: items)
            XCTAssertEqual(afterCrossing.index, 0)
        }
    }

    func testPassingTheTopOfAStackGraduallyReleasesTheNeighbors() throws {
        let noon = block(12, length: 60)
        let next = block(13)
        let long = block(13, 30, length: 120)
        let later = block(19, 30)
        let items = [noon, next, long, later]
        let partial = try preview(long, translation: -220, among: items)
        XCTAssertEqual(partial.changes, [long.id: time(10, 45), noon.id: time(12, 45), next.id: time(13, 45)])
        let clear = try preview(long, translation: -280, among: items)
        XCTAssertEqual(clear.changes, [long.id: time(10)])
        var last: TimelineMove?
        for distance in 0...285 {
            last = try preview(long, translation: -CGFloat(distance), among: items, previous: last)
            XCTAssertNil(last?.changes[later.id])
        }
    }

    func testPassingTheBottomOfAStackPullsOnlyOverlappingNeighborsEarlier() throws {
        let long = block(10, length: 120)
        let noon = block(12, length: 60)
        let next = block(13)
        let items = [long, noon, next]
        var last: TimelineMove?
        for distance in 0...285 {
            last = try preview(long, translation: CGFloat(distance), among: items, previous: last)
        }
        let partial = try preview(long, translation: 220, among: items)
        XCTAssertEqual(partial.changes, [long.id: time(12, 45), noon.id: time(11, 15), next.id: time(12, 15)])
        noon.calendarImportID = "Meeting"
        XCTAssertNil(TimelineMove(itemID: long.id, to: .insertion(start: time(12, 45), index: 2), among: items, on: day))
        XCTAssertNil(TimelineMove(itemID: long.id, to: .insertion(start: time(13), index: 3), among: items, on: day))
    }

    private func addPair(to store: PlannerStore) throws -> (PlannerItem, PlannerItem) {
        var draft = PlannerItemDraft(day: day, scheduledStart: time(8))
        draft.title = "Work"
        draft.durationMinutes = 60
        let work = try store.add(from: draft, on: day, now: day)
        draft.title = "Gym"
        draft.durationMinutes = 30
        draft.startTime = time(9)
        return (work, try store.add(from: draft, on: day, now: day))
    }

    func testStoreSavesBothStartsAndLeavesOtherItemsAndNoOpTimestampsAlone() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let (work, gym) = try addPair(to: store)
        let waiting = try store.add(title: "Later", on: day, now: day)
        var draft = PlannerItemDraft(day: day, scheduledStart: time(9, 30))
        draft.title = "Read"
        let reading = try store.add(from: draft, on: day, now: day)
        let move = try XCTUnwrap(TimelineMove(itemID: gym.id, to: .insertion(start: time(8), index: 0),
                                              among: [work, gym, reading], on: day))
        XCTAssertFalse(container.mainContext.hasChanges)
        try store.reschedule(move, now: time(7))
        let refreshed = try store.items(on: day)
        let noOp = try XCTUnwrap(TimelineMove(itemID: gym.id, to: .insertion(start: time(8), index: 0),
                                              among: refreshed, on: day))
        XCTAssertTrue(noOp.changes.isEmpty)
        try store.reschedule(noOp, now: time(7, 30))
        let saved = try PlannerStore(context: ModelContext(container)).items(on: day)
        XCTAssertEqual(saved.count, 4)
        XCTAssertEqual(saved.first { $0.id == gym.id }?.scheduledStart, time(8))
        XCTAssertEqual(saved.first { $0.id == work.id }?.scheduledStart, time(8, 30))
        XCTAssertEqual(saved.first { $0.id == reading.id }?.scheduledStart, time(9, 30))
        for item in saved {
            XCTAssertEqual(item.createdAt, day)
            XCTAssertEqual(item.updatedAt, [work.id, gym.id].contains(item.id) ? time(7) : day)
        }
        XCTAssertNil(waiting.scheduledStart)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testStalePreviewCannotOverwriteNewerSchedule() throws {
        let container = try PlannerPersistence.makeContainer(inMemory: true)
        let store = PlannerStore(context: container.mainContext)
        let (work, gym) = try addPair(to: store)
        let move = try XCTUnwrap(TimelineMove(itemID: gym.id, to: .insertion(start: time(8), index: 0),
                                            among: [work, gym], on: day))
        try store.reschedule(work, to: time(7))
        XCTAssertThrowsError(try store.reschedule(move))
        XCTAssertEqual(work.scheduledStart, time(7))
        XCTAssertEqual(gym.scheduledStart, time(9))
        XCTAssertEqual(gym.updatedAt, day)
        XCTAssertFalse(container.mainContext.hasChanges)
    }

    func testFailedSaveRollsBackAllDisplacedBlocks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("reorder.store")
        let writable = try PlannerPersistence.makeContainer(url: url)
        let (work, gym) = try addPair(to: PlannerStore(context: writable.mainContext))
        let configuration = ModelConfiguration(schema: writable.schema, url: url, allowsSave: false,
                                               cloudKitDatabase: .none)
        let container = try ModelContainer(for: writable.schema, configurations: [configuration])
        container.mainContext.autosaveEnabled = false
        let store = PlannerStore(context: container.mainContext)
        let items = try store.items(on: day)
        let move = try XCTUnwrap(TimelineMove(itemID: gym.id, to: .insertion(start: time(8), index: 0),
                                            among: items, on: day))
        XCTAssertThrowsError(try store.reschedule(move, now: time(7))) { error in
            guard case PlannerError.saveFailed = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertFalse(container.mainContext.hasChanges)
        let current = try store.items(on: day)
        let reopened = try PlannerStore(context: ModelContext(writable)).items(on: day)
        for (source, pair) in [("Preview", items), ("Current", current), ("Reopened", reopened)] {
            XCTAssertEqual(pair.first { $0.id == work.id }?.scheduledStart, time(8), source)
            XCTAssertEqual(pair.first { $0.id == gym.id }?.scheduledStart, time(9), source)
            XCTAssertTrue(pair.allSatisfy { $0.updatedAt == day }, source)
        }
    }
}
