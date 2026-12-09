import SwiftUI

// Generation is cancellable sheet work. Only a successful draft is handed to the main planner.
struct AIPlanningSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: AIPlanSession
    @FocusState private var isPromptFocused: Bool
    let store: PlannerStore
    let service: AIPlanningService
    let referenceDate: Date?
    let onPreview: (AIPlanSession) -> Void

    init(session: AIPlanSession, store: PlannerStore, service: AIPlanningService,
         referenceDate: Date? = nil, onPreview: @escaping (AIPlanSession) -> Void) {
        _session = State(initialValue: session)
        self.store = store
        self.service = service
        self.referenceDate = referenceDate
        self.onPreview = onPreview
    }

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(session.day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.subheadline)
                        .foregroundStyle(PlannerTheme.secondaryText)
                        .accessibilityIdentifier("ai-selected-date")

                    if let clarification = session.clarificationMessage {
                        Text(clarification)
                            .foregroundStyle(PlannerTheme.ink)
                            .accessibilityIdentifier("ai-clarification")
                    }
                    let isAnswering = session.clarificationMessage != nil
                    let placeholder = session.isAdjusting ? "What would you like to change?" : "What would you like to plan or change?"
                    TextField(isAnswering ? "Your answer…" : placeholder,
                              text: isAnswering ? $session.clarificationAnswer : $session.prompt, axis: .vertical)
                        .lineLimit(3...6)
                        .foregroundStyle(PlannerTheme.ink)
                        .focused($isPromptFocused)
                        .accessibilityLabel(isAnswering ? "Your answer" : (session.isAdjusting ? "Your adjustment" : "Your day"))
                        .accessibilityIdentifier("ai-prompt")
                        .disabled(session.isGenerating)
                        .padding(14)
                        .background(PlannerTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(PlannerTheme.separator, lineWidth: 1)
                        }

                    if session.requestLength > session.requestLimit {
                        Text("Keep your request within \(session.requestLimit) characters.")
                            .font(.footnote).foregroundStyle(.red)
                    }

                    if let notice = session.noticeMessage {
                        Text(notice).font(.footnote).foregroundStyle(PlannerTheme.secondaryText)
                            .accessibilityIdentifier("ai-notice")
                    }

                    if let error = session.errorMessage {
                        Text(error).font(.footnote).foregroundStyle(.red)
                            .accessibilityIdentifier("ai-error")
                    }

                    Button {
                        isPromptFocused = false
                        session.requestGeneration()
                    } label: {
                        HStack(spacing: 8) {
                            if session.isGenerating { ProgressView() }
                            Text(buttonTitle(isAnswering: isAnswering))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!session.canGenerate)
                    .accessibilityIdentifier("ai-generate")

                    Text(session.isAdjusting
                         ? "Your request, draft, and both days’ items are sent to OpenAI."
                         : "Your request and both days’ items are sent to OpenAI.")
                        .font(.caption).foregroundStyle(PlannerTheme.secondaryText)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PlannerTheme.background)
            .navigationTitle(session.isAdjusting ? "Adjust plan" : "Plan my day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task(id: session.generationID) {
                // Only a button-triggered request starts generation; presenting the sheet does not.
                guard session.isGenerating else { return }
                await session.generate(using: service, store: store, referenceDate: referenceDate)
                guard !Task.isCancelled, session.errorMessage == nil,
                      session.isReadyForReview, !session.requestChanged else { return }
                onPreview(session)
                dismiss()
            }
        }
    }

    private func buttonTitle(isAnswering: Bool) -> String {
        if session.isGenerating { return session.isAdjusting ? "Adjusting…" : "Planning…" }
        if isAnswering { return "Continue" }
        return session.isAdjusting ? "Update draft" : "Suggest a plan"
    }
}
