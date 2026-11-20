import Foundation
import Observation

@MainActor @Observable
final class AIPlanSession {
    let day: Date
    var prompt = ""
    var proposal: AIPlanDraft?
    var existingItems: [AIPlanningContext.ExistingItem] = []
    var errorMessage: String?
    var isGenerating = false
    private(set) var generationID: UUID?
    private var proposedPrompt: String?

    var requestChanged: Bool { proposedPrompt.map { $0 != prompt } ?? false }

    init(day: Date) { self.day = day }

    func requestGeneration() {
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              prompt.count <= 4000, !isGenerating else { return }
        errorMessage = nil
        isGenerating = true
        generationID = UUID()
    }

    func generate(using service: AIPlanningService, store: PlannerStore, now: Date) async {
        guard let requestID = generationID else { return }
        isGenerating = true
        defer { if generationID == requestID { isGenerating = false } }
        do {
            let context = try AIPlanningContext(day: day, prompt: prompt, existing: store.items(on: day), now: now)
            let result = try await service.propose(context)
            try Task.checkCancellation()
            guard generationID == requestID else { return }
            // Validate model output before showing it; an empty proposal can contain a clarification.
            if !result.items.isEmpty {
                try store.validateProposal(result, on: day, now: now)
            }
            existingItems = context.existingItems
            proposal = result
            proposedPrompt = context.prompt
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
            try store.applyProposal(proposal, on: day, now: now)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
