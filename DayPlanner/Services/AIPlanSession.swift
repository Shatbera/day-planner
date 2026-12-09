import Foundation
import Observation

@MainActor @Observable
final class AIPlanSession: Identifiable {
    let day: Date
    var prompt = ""
    var clarificationAnswer = ""
    var proposal: AIPlanDraft?
    private(set) var previewBlocks: [AIPlanPreviewBlock] = []
    private(set) var clarificationMessage: String?
    private(set) var noticeMessage: String?
    var errorMessage: String?
    var isGenerating = false
    private(set) var generationID: UUID?
    private var proposedPrompt: String?
    private var originals: [AIPlanOriginal] = []
    private var clarifications: [AIPlanningContext.Clarification] = []
    private var initialRequest: (prompt: String, clarifications: [AIPlanningContext.Clarification])?
    private var adjustmentDraft: AIPlanDraft?
    private var adjustmentHistory: [AIPlanningContext.Adjustment.Turn] = []
    private let calendar = Calendar.current
    private let replanningFrom: Date?

    var isCommandReview: Bool { replanningFrom != nil }
    var requestChanged: Bool { proposedPrompt.map { $0 != prompt } ?? false }
    var isAdjusting: Bool { adjustmentDraft != nil }
    var requestLimit: Int { isAdjusting ? 2000 : 4000 }
    var isReadyForReview: Bool {
        if isAdjusting { return proposal?.outcome == .draft }
        return !previewBlocks.isEmpty
    }

    var requestLength: Int {
        clarifications.reduce(prompt.utf16.count + clarificationAnswer.utf16.count) { $0 + $1.answer.utf16.count }
    }

    var canGenerate: Bool {
        guard !isGenerating, requestLength <= requestLimit,
              !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if clarificationMessage != nil {
            return !clarificationAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    init(day: Date) {
        self.day = day
        replanningFrom = nil
    }

    init(day: Date, commandDraft: AIPlanDraft, originals: [AIPlanOriginal], store: PlannerStore,
         replanningFrom: Date, now: Date) throws {
        self.day = day
        self.replanningFrom = replanningFrom
        self.originals = originals
        proposal = commandDraft
        previewBlocks = try store.validateProposal(commandDraft, on: day, originals: originals,
                                                   now: now, calendar: calendar, replanningFrom: replanningFrom)
    }

    func makeAdjustmentSession() -> AIPlanSession? {
        guard !isGenerating, let proposal else { return nil }
        let adjustment = AIPlanSession(day: day)
        adjustment.initialRequest = initialRequest ?? (prompt, clarifications)
        adjustment.adjustmentDraft = proposal
        adjustment.adjustmentHistory = adjustmentHistory
        adjustment.originals = originals
        return adjustment
    }

    func requestGeneration() {
        guard canGenerate else { return }
        errorMessage = nil
        noticeMessage = nil
        isGenerating = true
        generationID = UUID()
    }

    func generate(using service: AIPlanningService, store: PlannerStore, referenceDate: Date?) async {
        guard let requestID = generationID else { return }
        isGenerating = true
        defer { if generationID == requestID { isGenerating = false } }
        do {
            let now = referenceDate ?? .now
            let existing = try store.items(on: day, calendar: calendar)
            let snapshots = existing.map { AIPlanOriginal($0) }
            let otherDay: PlannerDay = calendar.isDate(day, inSameDayAs: now) ? .tomorrow : .today
            let otherDate = otherDay.date(relativeTo: now, calendar: calendar)
            let otherItems = try store.items(on: otherDate, calendar: calendar)
            let reference = AIPlanningContext.ReferenceDay(day: otherDate, items: otherItems, calendar: calendar)
            var replies = clarifications
            if let question = clarificationMessage {
                let answer = clarificationAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
                replies.append(.init(question: question, answer: answer))
            }
            let adjustment = adjustmentDraft.map {
                AIPlanningContext.Adjustment(draft: $0, request: .init(instruction: prompt, clarifications: replies),
                                             history: adjustmentHistory)
            }
            let context = try AIPlanningContext(day: day, prompt: initialRequest?.prompt ?? prompt, existing: existing,
                                                now: now, calendar: calendar, referenceDay: reference,
                                                clarifications: initialRequest?.clarifications ?? replies,
                                                adjustment: adjustment)
            let result = try await service.propose(context)
            try Task.checkCancellation()
            guard generationID == requestID else { return }
            if isAdjusting {
                guard let outcome = result.outcome else {
                    throw AIPlanningError.server("Adjustments are unavailable right now.")
                }
                if outcome != .draft {
                    clarificationAnswer = ""
                    clarificationMessage = outcome == .question ? result.summary : nil
                    noticeMessage = outcome == .noChange ? result.summary : nil
                    clarifications = outcome == .question ? replies : []
                    return
                }
            }
            let revisedIDs = result.revisedIDs
            let targets = snapshots.filter { revisedIDs.contains($0.id) }.map { snapshot in
                originals.first(where: { $0.id == snapshot.id }) ?? snapshot
            }
            let preview = if result.changeCount > 0 {
                try store.validateProposal(result, on: day, originals: targets,
                                           now: referenceDate ?? .now, calendar: calendar)
            } else {
                [AIPlanPreviewBlock]()
            }
            originals = targets
            previewBlocks = preview
            clarifications = replies
            clarificationAnswer = ""
            proposal = result
            if let adjustment {
                adjustmentHistory = Array((adjustmentHistory + [adjustment.request]).suffix(4))
            }
            clarificationMessage = !isAdjusting && result.changeCount == 0
                ? (result.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                   ? "Describe the tasks and fixed times you’d like to plan." : result.summary)
                : nil
            proposedPrompt = prompt
        } catch is CancellationError {
            // Dismissal cancels the structured task and leaves persisted data alone.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func apply(store: PlannerStore, now: Date) -> Bool {
        guard let proposal else { return false }
        guard !requestChanged else {
            errorMessage = "Your request changed. Generate again before applying."
            return false
        }
        do {
            try store.applyProposal(proposal, on: day, originals: originals, now: now, calendar: calendar,
                                    replanningFrom: replanningFrom)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func editSuggestion(_ id: UUID, title: String, start: Date?, durationMinutes: Int,
                        store: PlannerStore, now: Date, calendar: Calendar = .current) throws {
        guard !isGenerating, var updated = proposal else { throw AIPlanningError.invalidProposal }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 200 else { throw AIPlanningError.invalidProposal }
        if let start, !calendar.isDate(start, inSameDayAs: day) { throw PlannerError.invalidTime }
        let minute = start.map { AIPlanningContext.minute($0, calendar: calendar) }
        if let index = updated.items.firstIndex(where: { $0.id == id }) {
            var item = updated.items[index]
            item.title = title
            item.startMinute = minute
            if item.durationMinutes != durationMinutes {
                item.durationMinutes = durationMinutes
                item.durationIsEstimate = false
            }
            updated.items[index] = item
        } else if let index = updated.updates.firstIndex(where: { $0.id == id }),
                  let original = originals.first(where: { $0.id == id }) {
            let update = AIPlanUpdate(id: id, startMinute: minute, durationMinutes: durationMinutes,
                                      title: title == original.title ? nil : title)
            if try update.start(on: day, originalStart: original.start, calendar: calendar) == original.start,
               durationMinutes == original.durationMinutes, update.title == nil {
                try removeSuggestion(id, store: store, now: now, calendar: calendar)
                return
            }
            updated.updates[index] = update
        } else {
            throw AIPlanningError.invalidProposal
        }
        try updateDraft(updated, editedID: id, store: store, now: now, calendar: calendar)
    }

    func removeSuggestion(_ id: UUID, store: PlannerStore, now: Date,
                          calendar: Calendar = .current) throws {
        guard !isGenerating, var updated = proposal else { throw AIPlanningError.invalidProposal }
        updated.items.removeAll { $0.id == id }
        updated.updates.removeAll { $0.id == id }
        updated.removals.removeAll { $0 == id }
        updated.carryForwardItemIDs.remove(id)
        updated.calendarEditItemIDs.remove(id)
        try updateDraft(updated, editedID: id, store: store, now: now, calendar: calendar)
    }

    private func updateDraft(_ updated: AIPlanDraft, editedID: UUID, store: PlannerStore, now: Date,
                             calendar: Calendar) throws {
        let preview = try store.validateProposalEdit(updated, id: editedID, on: day, originals: originals,
                                                     now: now, calendar: calendar, replanningFrom: replanningFrom)
        proposal = updated
        previewBlocks = preview
        errorMessage = nil
    }
}
