import Foundation
import OSLog
import SwiftData

@MainActor
struct PlannerStore {
    private let context: ModelContext
    private let logger = Logger(subsystem: "com.shatbera.dayplanner", category: "Persistence")

    init(context: ModelContext) {
        self.context = context
    }

    @discardableResult
    func add(title: String, on day: Date, now: Date = .now) throws -> PlannerItem {
        var draft = PlannerItemDraft(day: day, now: now)
        draft.title = title
        return try add(from: draft, on: day, now: now)
    }

    @discardableResult
    func add(
        from draft: PlannerItemDraft,
        on day: Date,
        now: Date = .now,
        calendar: Calendar = .current
    ) throws -> PlannerItem {
        let start = try validatedStart(for: draft, on: day, calendar: calendar)
        let item = PlannerItem(
            title: draft.trimmedTitle,
            day: day,
            scheduledStart: start,
            durationMinutes: draft.durationMinutes,
            isCompleted: draft.isCompleted,
            createdAt: now
        )
        try commit { context.insert(item) }
        return item
    }

    func update(
        _ item: PlannerItem,
        from draft: PlannerItemDraft,
        now: Date = .now,
        calendar: Calendar = .current
    ) throws {
        let start = try validatedStart(for: draft, on: item.day, excluding: item.id, calendar: calendar)

        guard item.title != draft.trimmedTitle || item.scheduledStart != start
            || item.durationMinutes != draft.durationMinutes
            || item.isCompleted != draft.isCompleted else { return }

        try commit {
            item.title = draft.trimmedTitle
            item.scheduledStart = start
            item.durationMinutes = draft.durationMinutes
            if item.isCompleted != draft.isCompleted {
                item.isCompleted = draft.isCompleted
                item.completedAt = draft.isCompleted ? now : nil
            }
            item.updatedAt = max(now, item.updatedAt)
        }
    }

    func toggleCompletion(_ item: PlannerItem, now: Date = .now) throws {
        try commit {
            item.isCompleted.toggle()
            item.completedAt = item.isCompleted ? now : nil
            item.updatedAt = max(now, item.updatedAt)
        }
    }

    func reschedule(
        _ item: PlannerItem,
        to start: Date,
        now: Date = .now,
        calendar: Calendar = .current
    ) throws {
        guard item.scheduledStart != nil, calendar.isDate(start, inSameDayAs: item.day) else {
            throw PlannerError.invalidTime
        }
        var draft = PlannerItemDraft(item: item, calendar: calendar)
        draft.startTime = start
        try update(item, from: draft, now: now, calendar: calendar)
    }

    func delete(_ item: PlannerItem) throws {
        try commit { context.delete(item) }
    }

    func items(on day: Date, calendar: Calendar = .current) throws -> [PlannerItem] {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        var descriptor = FetchDescriptor<PlannerItem>(
            predicate: #Predicate { $0.day >= start && $0.day < end },
            sortBy: [SortDescriptor(\PlannerItem.createdAt)]
        )
        // All writes are explicitly saved. Pending previews belong outside this context.
        // A committed fetch also avoids cached failed inserts surviving a SwiftData rollback.
        descriptor.includePendingChanges = false
        return try context.fetch(descriptor)
    }

    func validateProposal(_ proposal: AIPlanDraft, on day: Date, now: Date = .now,
                          calendar: Calendar = .current) throws {
        _ = try proposedItems(proposal, on: day, now: now, calendar: calendar)
    }

    // Validate every addition against a fresh fetch before inserting anything, then save once.
    func applyProposal(_ proposal: AIPlanDraft, on day: Date, now: Date = .now,
                       calendar: Calendar = .current) throws {
        let additions = try proposedItems(proposal, on: day, now: now, calendar: calendar)
        try commit { additions.forEach { context.insert($0) } }
    }

    private func proposedItems(_ proposal: AIPlanDraft, on day: Date, now: Date,
                               calendar: Calendar) throws -> [PlannerItem] {
        try AIPlanRules.validateDay(day, now: now, calendar: calendar)
        guard !proposal.items.isEmpty else { throw AIPlanningError.emptyProposal }
        guard proposal.items.count <= AIPlanRules.maximumItems else { throw AIPlanningError.invalidProposal }
        let existing = try items(on: day, calendar: calendar)
        var additions: [PlannerItem] = []
        for proposed in proposal.items {
            let draft = try proposed.editorDraft(on: day, now: now, calendar: calendar)
            guard !draft.trimmedTitle.isEmpty, draft.trimmedTitle.count <= 200,
                  proposed.note.count <= 500 else { throw AIPlanningError.invalidProposal }
            guard ScheduleValidator.durationOptions.contains(draft.durationMinutes) else {
                throw PlannerError.invalidDuration
            }
            let start = try draft.scheduledStart(on: day, calendar: calendar)
            if let start {
                guard start >= now else { throw AIPlanningError.pastTime }
                try ScheduleValidator.validatePlacement(start: start, durationMinutes: draft.durationMinutes,
                    on: day, among: existing + additions, calendar: calendar)
            }
            additions.append(PlannerItem(title: draft.trimmedTitle, day: day, scheduledStart: start,
                                         durationMinutes: draft.durationMinutes, createdAt: now))
        }
        return additions
    }

    private func commit(_ changes: () -> Void) throws {
        changes()
        do {
            try context.save()
        } catch {
            context.rollback()
            logger.error("Could not save planner changes: \(error.localizedDescription)")
            throw PlannerError.saveFailed
        }
    }

    private func validatedStart(
        for draft: PlannerItemDraft,
        on day: Date,
        excluding itemID: UUID? = nil,
        calendar: Calendar
    ) throws -> Date? {
        guard !draft.trimmedTitle.isEmpty else { throw PlannerError.emptyTitle }
        guard ScheduleValidator.durationOptions.contains(draft.durationMinutes) else {
            throw PlannerError.invalidDuration
        }
        guard let start = try draft.scheduledStart(on: day, calendar: calendar) else { return nil }
        try ScheduleValidator.validatePlacement(
            start: start,
            durationMinutes: draft.durationMinutes,
            on: day,
            excluding: itemID,
            among: try items(on: day, calendar: calendar),
            calendar: calendar
        )
        return start
    }
}

enum PlannerError: LocalizedError {
    case emptyTitle
    case invalidDuration
    case invalidTime
    case pastMidnight
    case overlap(String)
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .emptyTitle: "Give this item a title."
        case .invalidDuration: "Choose a duration between 15 minutes and 4 hours."
        case .invalidTime: "Choose a time on this day."
        case .pastMidnight: "Choose a time that finishes by midnight."
        case .overlap(let title): "This overlaps with “\(title)”. Choose another time."
        case .saveFailed: "Your changes couldn’t be saved. Please try again."
        }
    }
}
