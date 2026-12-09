import SwiftUI

struct PlanCommandSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool
    @State private var prompt = ""
    @State private var submission: String?

    let day: Date
    let hasBlocks: Bool
    let service: PlanCommandService
    let store: PlannerStore
    let referenceDate: Date?
    let onPreview: (AIPlanSession) -> Void

    private var command: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSubmit: Bool { submission == nil && !command.isEmpty && command.utf16.count <= 4000 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.subheadline)
                        .foregroundStyle(PlannerTheme.secondaryText)

                    TextField(hasBlocks ? "What would you like to change?" : "What would you like to plan?",
                              text: $prompt, axis: .vertical)
                        .lineLimit(3...6)
                        .focused($isFocused)
                        .disabled(submission != nil)
                        .padding(14)
                        .background(PlannerTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("plan-command-prompt")

                    if command.utf16.count > 4000 {
                        Text("Keep your request within 4,000 characters.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button {
                        isFocused = false
                        submission = command
                    } label: {
                        HStack(spacing: 8) {
                            if submission != nil { ProgressView() }
                            Text(submission == nil ? "Preview" : "Planning…")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canSubmit)
                    .accessibilityIdentifier("plan-command-submit")

                    Text(PlannerRoutineSummary.isEnabled
                         ? "OpenAI receives your request and schedule, plus a short routine summary when available."
                         : "Your request and schedule are shared with OpenAI.")
                        .font(.footnote)
                        .foregroundStyle(PlannerTheme.secondaryText)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PlannerTheme.background)
            .navigationTitle(hasBlocks ? "Replan" : "Plan my day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { isFocused = true }
            .task(id: submission) {
                guard let submission else { return }
                let review = try? await service.review(command: submission, on: day, store: store,
                                                       referenceDate: referenceDate)
                guard !Task.isCancelled else { return }
                if let review { onPreview(review) }
                dismiss()
            }
        }
    }
}
