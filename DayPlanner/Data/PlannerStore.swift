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
        let start = try validatedStart(for: draft, on: item.day, editing: item, calendar: calendar)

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

    func importCalendarEvents(
        _ events: [CalendarImportEvent], on day: Date, now: Date = .now, calendar: Calendar = .current
    ) throws -> CalendarImportResult {
        let existing = try items(on: day, calendar: calendar)
        let plan = planCalendarImport(events, among: existing, on: day, calendar: calendar)
        if !plan.additions.isEmpty {
            try commit {
                for (event, minutes) in plan.additions {
                    let item = PlannerItem(title: event.slot.title, day: day, scheduledStart: event.slot.start,
                                           durationMinutes: minutes, createdAt: now)
                    item.day = calendar.startOfDay(for: day)
                    item.calendarImportID = event.id
                    context.insert(item)
                }
            }
        }
        return plan.result
    }

    func hasImportableCalendarEvents(
        _ events: [CalendarImportEvent], among items: [PlannerItem], on day: Date, calendar: Calendar = .current
    ) -> Bool {
        !planCalendarImport(events, among: items, on: day, calendar: calendar).additions.isEmpty
    }

    private func planCalendarImport(
        _ events: [CalendarImportEvent], among existing: [PlannerItem], on day: Date, calendar: Calendar
    ) -> (additions: [(CalendarImportEvent, Int)], result: CalendarImportResult) {
        let importedIDs = Set(existing.compactMap(\.calendarImportID))
        var occupied = existing.compactMap { item -> CalendarImportSlot? in
            guard let start = item.scheduledStart, let end = item.scheduledEnd else { return nil }
            return CalendarImportSlot(title: item.title, start: start, end: end)
        }
        var additions: [(CalendarImportEvent, Int)] = []
        var seen: Set<String> = []
        var result = CalendarImportResult()

        let sortedEvents = events.sorted {
            if $0.slot.start != $1.slot.start { return $0.slot.start < $1.slot.start }
            return $0.id < $1.id
        }
        for event in sortedEvents {
            let slot = event.slot
            guard seen.insert(event.id).inserted else { continue }
            if importedIDs.contains(event.id) {
                result.alreadyImportedCount += 1
                continue
            }
            guard let minutes = Int(exactly: slot.end.timeIntervalSince(slot.start) / 60),
                  (try? ScheduleValidator.validate(start: slot.start, durationMinutes: minutes,
                                                   on: day, calendar: calendar)) != nil else { continue }
            let overlaps = occupied.filter { slot.overlaps(start: $0.start, end: $0.end) }
            if !overlaps.isEmpty {
                result.conflicts.append(.init(id: event.id, event: slot, overlaps: overlaps))
                continue
            }
            additions.append((event, minutes))
            occupied.append(slot)
        }

        result.importedCount = additions.count
        return (additions, result)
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

    func recentPlannedDays(before day: Date, limit: Int, calendar: Calendar) throws -> [[PlannerItem]] {
        let cutoff = calendar.startOfDay(for: day)
        var descriptor = FetchDescriptor<PlannerItem>(
            predicate: #Predicate { $0.day < cutoff },
            sortBy: [SortDescriptor(\PlannerItem.day, order: .reverse)]
        )
        descriptor.includePendingChanges = false
        let history = try context.fetch(descriptor, batchSize: 64)
        var days: [[PlannerItem]] = []
        var lastDay: Date?
        for item in history {
            let day = calendar.startOfDay(for: item.day)
            if day != lastDay {
                if days.count == limit { break }
                days.append([])
                lastDay = day
            }
            days[days.count - 1].append(item)
        }
        return days
    }

    @discardableResult
    func validateProposal(_ proposal: AIPlanDraft, on day: Date, originals: [AIPlanOriginal] = [],
                          now: Date = .now, calendar: Calendar = .current,
                          replanningFrom: Date? = nil) throws -> [AIPlanPreviewBlock] {
        try prepareProposal(proposal, on: day, originals: originals, now: now, calendar: calendar,
                            replanningFrom: replanningFrom).preview
    }

    func validateProposalEdit(_ proposal: AIPlanDraft, id: UUID, on day: Date, originals: [AIPlanOriginal],
                              now: Date, calendar: Calendar, replanningFrom: Date? = nil) throws -> [AIPlanPreviewBlock] {
        try prepareProposal(proposal, on: day, originals: originals, now: now, calendar: calendar,
                            editedID: id, replanningFrom: replanningFrom).preview
    }

    func applyProposal(_ proposal: AIPlanDraft, on day: Date, originals: [AIPlanOriginal] = [], now: Date = .now,
                       calendar: Calendar = .current, replanningFrom: Date? = nil) throws {
        let plan = try prepareProposal(proposal, on: day, originals: originals, now: now, calendar: calendar,
                                       replanningFrom: replanningFrom)
        try commit {
            for item in plan.removals { context.delete(item) }
            for update in plan.updates {
                update.item.title = update.block.title
                update.item.scheduledStart = update.block.start
                update.item.durationMinutes = update.block.durationMinutes
                update.item.updatedAt = max(now, update.item.updatedAt)
            }
            for addition in plan.additions {
                context.insert(PlannerItem(title: addition.title, day: day, scheduledStart: addition.start,
                                           durationMinutes: addition.durationMinutes, createdAt: now))
            }
        }
    }

    private struct PreparedProposal {
        var updates: [(item: PlannerItem, block: AIPlanPreviewBlock)] = []
        var removals: [PlannerItem] = []
        var additions: [AIPlanPreviewBlock] = []
        var preview: [AIPlanPreviewBlock] = []
    }

    private func prepareProposal(_ proposal: AIPlanDraft, on day: Date, originals: [AIPlanOriginal],
                                 now: Date, calendar: Calendar, editedID: UUID? = nil,
                                 replanningFrom: Date? = nil) throws -> PreparedProposal {
        try AIPlanRules.validateDay(day, now: now, calendar: calendar)
        guard proposal.changeCount > 0 || editedID != nil else { throw AIPlanningError.emptyProposal }
        let revisedIDs = proposal.revisedIDs
        let updateIDs = Set(proposal.updates.map(\.id))
        guard proposal.changeCount <= AIPlanRules.maximumItems,
              revisedIDs.count == proposal.updates.count + proposal.removals.count,
              proposal.carryForwardItemIDs.isSubset(of: updateIDs),
              proposal.calendarEditItemIDs.isSubset(of: updateIDs),
              replanningFrom != nil || proposal.calendarEditItemIDs.isEmpty else {
            throw AIPlanningError.invalidProposal
        }
        let existing = try items(on: day, calendar: calendar)
        var plan = PreparedProposal()
        var activeResizes = Set<UUID>()

        func target(for id: UUID) throws -> (PlannerItem, AIPlanOriginal) {
            let matches = existing.filter { $0.id == id }
            guard matches.count == 1, let item = matches.first,
                  let original = originals.first(where: { $0.id == id }),
                  AIPlanOriginal(item) == original else { throw AIPlanningError.staleProposal }
            guard !item.isCompleted, replanningFrom == nil || item.calendarImportID == nil ||
                    proposal.calendarEditItemIDs.contains(id) else {
                throw AIPlanningError.protectedItem
            }
            return (item, original)
        }

        for update in proposal.updates {
            let carryingForward = proposal.carryForwardItemIDs.contains(update.id)
            let (item, original) = try target(for: update.id)
            let start = try update.start(on: day, originalStart: original.start, calendar: calendar)
            if proposal.calendarEditItemIDs.contains(update.id), item.calendarImportID == nil || start == nil {
                throw AIPlanningError.protectedItem
            }
            if carryingForward {
                guard calendar.isDate(day, inSameDayAs: now), let previousStart = original.start,
                      let start, start > previousStart else { throw AIPlanningError.protectedItem }
            }
            let title = update.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? original.title
            if update.title != nil, title.isEmpty || title.count > 200 {
                throw AIPlanningError.invalidProposal
            }
            if let replanningFrom, let start, start == original.start, start <= replanningFrom,
               let oldEnd = calendar.date(byAdding: .minute, value: original.durationMinutes, to: start),
               replanningFrom < oldEnd, update.durationMinutes != original.durationMinutes, title == original.title {
                activeResizes.insert(update.id)
            }
            let started = original.start.map { $0 <= now } ?? false
            guard !started || carryingForward || activeResizes.contains(update.id)
                    || (editedID != nil && editedID != update.id) else {
                throw AIPlanningError.protectedItem
            }
            guard start != original.start || update.durationMinutes != original.durationMinutes || title != original.title else {
                throw AIPlanningError.invalidProposal
            }
            let block = AIPlanPreviewBlock(id: item.id, title: title, start: start,
                                           durationMinutes: update.durationMinutes, change: .update(original))
            plan.updates.append((item, block))
            plan.preview.append(block)
        }
        for id in proposal.removals {
            let (item, original) = try target(for: id)
            if let start = original.start, start <= now, editedID == nil || editedID == id {
                throw AIPlanningError.protectedItem
            }
            plan.removals.append(item)
            plan.preview.append(AIPlanPreviewBlock(id: id, title: original.title, start: original.start,
                                                   durationMinutes: original.durationMinutes, change: .removal))
        }
        for proposed in proposal.items {
            let title = proposed.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count <= 200,
                  proposed.note.count <= 500 else { throw AIPlanningError.invalidProposal }
            let start = try proposed.startMinute.map {
                try AIPlanRules.startDate(minute: $0, on: day, calendar: calendar)
            }
            let addition = AIPlanPreviewBlock(id: proposed.id, title: title, start: start,
                                              durationMinutes: proposed.durationMinutes, change: .addition)
            plan.additions.append(addition)
            plan.preview.append(addition)
        }

        // Remove old positions before checking the final schedule, so swaps and freed slots work.
        var occupied: [(id: UUID, title: String, start: Date, end: Date)] = existing.compactMap { item in
            guard !revisedIDs.contains(item.id), let start = item.scheduledStart,
                  let end = calendar.date(byAdding: .minute, value: item.durationMinutes, to: start) else { return nil }
            return (item.id, item.title, start, end)
        }
        for block in plan.preview where !block.isRemoval {
            let exactCalendarDuration = proposal.calendarEditItemIDs.contains(block.id) &&
                (1...1500).contains(block.durationMinutes)
            guard exactCalendarDuration || ScheduleValidator.durationOptions.contains(block.durationMinutes) else {
                throw PlannerError.invalidDuration
            }
            guard let start = block.start else { continue }
            try ScheduleValidator.validate(start: start, durationMinutes: block.durationMinutes, on: day, calendar: calendar)
            guard let end = calendar.date(byAdding: .minute, value: block.durationMinutes, to: start) else {
                throw PlannerError.invalidTime
            }
            // Allow one expired draft block to be fixed while other blocks still need attention.
            if editedID == nil || editedID == block.id {
                guard activeResizes.contains(block.id) ? end > now : start >= now else { throw AIPlanningError.pastTime }
            }
            if let conflict = occupied.first(where: {
                (editedID == nil || editedID == block.id || editedID == $0.id) && $0.start < end && start < $0.end
            }) {
                throw PlannerError.overlap(conflict.title)
            }
            occupied.append((block.id, block.title, start, end))
        }
        return plan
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
        editing item: PlannerItem? = nil,
        calendar: Calendar
    ) throws -> Date? {
        guard !draft.trimmedTitle.isEmpty else { throw PlannerError.emptyTitle }
        guard ScheduleValidator.durationOptions.contains(draft.durationMinutes)
                || draft.durationMinutes == item?.durationMinutes else {
            throw PlannerError.invalidDuration
        }
        guard let start = try draft.scheduledStart(on: day, calendar: calendar) else { return nil }
        try ScheduleValidator.validatePlacement(
            start: start,
            durationMinutes: draft.durationMinutes,
            on: day,
            excluding: item?.id,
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
