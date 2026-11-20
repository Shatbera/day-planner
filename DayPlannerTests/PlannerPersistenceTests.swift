import SwiftData
import XCTest
@testable import DayPlanner

@MainActor
final class PlannerPersistenceTests: XCTestCase {
    func testOpeningMilestoneOneStorePreservesExistingPlan() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("day-planner-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("default.store")
        let id = UUID()
        let day = Calendar.current.startOfDay(for: .now)
        let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day)!

        try writeMilestoneOneStore(url: url, id: id, day: day, start: start)

        let container = try PlannerPersistence.makeContainer(url: url)
        let store = PlannerStore(context: container.mainContext)
        let item = try XCTUnwrap(store.items(on: day).first)
        XCTAssertEqual(item.id, id)
        XCTAssertEqual(item.title, "Existing plan")
        XCTAssertEqual(item.day, day)
        XCTAssertEqual(item.scheduledStart, start)
        XCTAssertEqual(item.durationMinutes, 45)
        XCTAssertTrue(item.isCompleted)
        XCTAssertEqual(item.createdAt, day)
        XCTAssertEqual(item.completedAt, start)

        try store.toggleCompletion(item)
        let verification = PlannerStore(context: ModelContext(container))
        let saved = try XCTUnwrap(verification.items(on: day).first)
        XCTAssertFalse(saved.isCompleted)
        XCTAssertEqual(saved.createdAt, day)
        XCTAssertGreaterThan(saved.updatedAt, saved.createdAt)
    }

    private func writeMilestoneOneStore(url: URL, id: UUID, day: Date, start: Date) throws {
        let schema = Schema([MilestoneOneFixture.PlannerItem.self])
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let item = MilestoneOneFixture.PlannerItem()
        item.id = id
        item.title = "Existing plan"
        item.day = day
        item.scheduledStart = start
        item.durationMinutes = 45
        item.isCompleted = true
        item.createdAt = day
        item.completedAt = start
        container.mainContext.insert(item)
        try container.mainContext.save()
    }
}

// Matches the unshipped milestone-one store; this is a migration fixture, not a released schema.
private enum MilestoneOneFixture {
    @Model
    final class PlannerItem {
        var id: UUID = UUID()
        var title: String = ""
        var day: Date = Date.now
        var scheduledStart: Date?
        var durationMinutes: Int = 30
        var isCompleted: Bool = false
        var createdAt: Date = Date.now
        var completedAt: Date?

        init() {}
    }
}
