import SwiftUI

struct UnscheduledSection: View {
    let title: String
    let items: [PlannerItem]
    let onSelect: (PlannerItem) -> Void
    let onToggleCompletion: (PlannerItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(PlannerTheme.ink)

                ItemCountBadge(count: items.count)
                    .accessibilityIdentifier("later-count")
            }

            if items.isEmpty {
                Text("Nothing waiting. Add an item whenever it crosses your mind.")
                    .font(.subheadline)
                    .foregroundStyle(PlannerTheme.mutedText)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        UnscheduledRow(
                            item: item,
                            onSelect: { onSelect(item) },
                            onToggleCompletion: { onToggleCompletion(item) }
                        )

                        if index < items.count - 1 {
                            Divider()
                                .overlay(PlannerTheme.separator.opacity(0.55))
                                .padding(.leading, 62)
                        }
                    }
                }
                .plannerCard()
            }
        }
    }
}

private struct UnscheduledRow: View {
    let item: PlannerItem
    let onSelect: () -> Void
    let onToggleCompletion: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            CompletionButton(item: item, action: onToggleCompletion)

            Button(action: onSelect) {
                HStack {
                    Text(item.title)
                        .font(.body.weight(.medium))
                        .strikethrough(item.isCompleted)
                        .foregroundStyle(item.isCompleted ? PlannerTheme.mutedText : PlannerTheme.ink)
                        .multilineTextAlignment(.leading)

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PlannerTheme.mutedText)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
    }
}

