import Foundation
import SwiftData

@MainActor
enum PlannerPersistence {
    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: PlannerSchemaV2.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: inMemory,
                cloudKitDatabase: .none
            )
        }
        let container = try ModelContainer(
            for: schema, migrationPlan: PlannerMigrationPlan.self, configurations: [configuration]
        )
        // PlannerStore owns writes and saves; an unfinished edit must never autosave.
        container.mainContext.autosaveEnabled = false
        return container
    }
}

enum PlannerSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static let models: [any PersistentModel.Type] = [PlannerItem.self]

    @Model
    final class PlannerItem {
        var id: UUID = UUID()
        var title: String = ""
        var day: Date = Date.now
        var scheduledStart: Date?
        var durationMinutes: Int = 30
        var isCompleted: Bool = false
        var createdAt: Date = Date.now
        var updatedAt: Date = Date.now
        var completedAt: Date?

        init() {}
    }
}

private enum PlannerSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static let models: [any PersistentModel.Type] = [PlannerItem.self]
}

// Keep opening stores from the original development build, which predated updatedAt.
private enum PlannerDevelopmentSchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(0, 1, 0)
    static let models: [any PersistentModel.Type] = [PlannerItem.self]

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

private enum PlannerMigrationPlan: SchemaMigrationPlan {
    static let schemas: [any VersionedSchema.Type] = [
        PlannerDevelopmentSchema.self, PlannerSchemaV1.self, PlannerSchemaV2.self
    ]
    static let stages = [
        MigrationStage.lightweight(fromVersion: PlannerDevelopmentSchema.self, toVersion: PlannerSchemaV1.self),
        MigrationStage.lightweight(fromVersion: PlannerSchemaV1.self, toVersion: PlannerSchemaV2.self)
    ]
}
