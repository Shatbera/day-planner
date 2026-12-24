import SwiftUI

struct PlannerFeedback: Identifiable {
    struct Undo {
        let successMessage: String
        let perform: @MainActor () throws -> Void
    }

    let id = UUID()
    let day: Date
    let message: String
    var systemImage: String? = "checkmark"
    var accessibilityIdentifier = "planner-feedback"
    var undo: Undo? = nil

    var lifetime: Duration { undo == nil ? .seconds(3) : .seconds(15) }
}

struct PlannerFeedbackBadge: View {
    let feedback: PlannerFeedback
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            message
            if feedback.undo != nil {
                undoButton.fixedSize(horizontal: true, vertical: false)
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(PlannerTheme.ink)
        .padding(.horizontal, 16)
        .background(.regularMaterial, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(PlannerTheme.secondaryText.opacity(0.14))
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .accessibilityIdentifier(feedback.accessibilityIdentifier)
        .allowsHitTesting(feedback.undo != nil)
    }

    private var message: some View {
        HStack(spacing: 8) {
            if let systemImage = feedback.systemImage {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
            }
            Text(feedback.message)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 10)
    }

    private var undoButton: some View {
        Button(action: onUndo) {
            Text("Undo")
                .fontWeight(.bold)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("feedback-undo")
    }
}
