import SwiftUI

struct ItemCountBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text("\(count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(PlannerTheme.mutedText)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(PlannerTheme.separator.opacity(0.45), in: Capsule())
                .accessibilityLabel(count == 1 ? "1 item" : "\(count) items")
        }
    }
}
