import SwiftUI

struct UnscheduledSection: View {
    let title: String
    let items: [PlannerItem]
    let onSelect: (PlannerItem) -> Void
    let onToggleCompletion: (PlannerItem) -> Void
    var suggestions: [AIPlanPreviewBlock] = []
    var isReadOnly = false
    var onEditSuggestion: (AIPlanPreviewBlock) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(PlannerTheme.ink)

                if !isReadOnly {
                    ItemCountBadge(count: items.count)
                        .accessibilityIdentifier("later-count")
                }
            }

            if items.isEmpty && suggestions.isEmpty {
                Text(isReadOnly ? "Nothing waiting." : "Nothing waiting. Add an item whenever it crosses your mind.")
                    .font(.subheadline)
                    .foregroundStyle(PlannerTheme.mutedText)
                    .padding(.vertical, 8)
            } else if !items.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        UnscheduledRow(
                            item: item,
                            onSelect: { onSelect(item) },
                            onToggleCompletion: { onToggleCompletion(item) },
                            isReadOnly: isReadOnly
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

            ForEach(suggestions) { block in
                TimelineSuggestionView(block: block, onSelect: { onEditSuggestion(block) })
            }
        }
    }
}

private struct UnscheduledRow: View {
    let item: PlannerItem
    let onSelect: () -> Void
    let onToggleCompletion: () -> Void
    let isReadOnly: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isReadOnly {
                title
                    .accessibilityLabel(item.isCompleted ? "\(item.title), completed" : item.title)
                Spacer(minLength: 0)
            } else {
                CompletionButton(item: item, action: onToggleCompletion)
                Button(action: onSelect) {
                    HStack {
                        title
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
        }
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
    }

    private var title: some View {
        Text(item.title)
            .font(.body.weight(.medium))
            .strikethrough(item.isCompleted)
            .foregroundStyle(item.isCompleted ? PlannerTheme.mutedText : PlannerTheme.ink)
            .multilineTextAlignment(.leading)
    }
}

