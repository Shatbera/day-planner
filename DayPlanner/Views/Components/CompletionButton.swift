import SwiftUI

struct CompletionButton: View {
    let item: PlannerItem
    var expandsVertically = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(item.isCompleted ? PlannerTheme.completion : PlannerTheme.accent)
                .frame(width: 44, height: expandsVertically ? nil : 44)
                .frame(maxHeight: expandsVertically ? .infinity : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.isCompleted ? "Mark \(item.title) incomplete" : "Complete \(item.title)")
    }
}
