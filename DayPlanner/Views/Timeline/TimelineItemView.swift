import SwiftUI

struct TimelineItemView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: PlannerItem
    var displayedStart: Date? = nil
    let onSelect: () -> Void
    let onToggleCompletion: () -> Void
    var isReadOnly = false

    private var isCompact: Bool { item.durationMinutes <= 30 }
    private var showsCompletionButton: Bool { !isReadOnly && item.durationMinutes >= 30 }

    var body: some View {
        if isReadOnly {
            block
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilitySummary)
        } else {
            block
                .accessibilityElement(children: .contain)
                .accessibilityAction(named: item.isCompleted ? "Mark incomplete" : "Mark complete", onToggleCompletion)
                .accessibilityHint("Tap to edit. Hold and drag to change the time.")
        }
    }

    private var block: some View {
        HStack(spacing: 4) {
            if showsCompletionButton {
                CompletionButton(item: item, expandsVertically: true, action: onToggleCompletion)
            }

            if isReadOnly {
                label
            } else {
                Button(action: onSelect) {
                    label
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accessibilitySummary)
            }
        }
        .padding(.leading, showsCompletionButton ? 2 : 12)
        .padding(.trailing, 12)
        .background(item.isCompleted ? PlannerTheme.surface : PlannerTheme.blockFill)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(item.isCompleted ? PlannerTheme.completion : PlannerTheme.accent)
                .frame(width: 3)
                .padding(.vertical, isCompact ? 3 : 7)
        }
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .stroke((item.isCompleted ? PlannerTheme.separator : PlannerTheme.accent).opacity(0.25))
        }
        .opacity(item.isCompleted ? 0.65 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: item.isCompleted)
        .transaction { transaction in
            // Ignore inherited springs; this block only uses its own completion fade.
            transaction.animation = nil
        }
        .contentShape(Rectangle())
        .fontDesign(.rounded)
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 3) {
            title
            if !isCompact { timeText }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var title: some View {
        Text(item.title)
            .font(isCompact ? .footnote.weight(.semibold) : .body.weight(.semibold))
            .foregroundStyle(item.isCompleted ? PlannerTheme.mutedText : PlannerTheme.ink)
            .strikethrough(item.isCompleted)
            .lineLimit(isCompact ? 1 : 2)
            .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private var timeText: some View {
        if let start = displayedStart ?? item.scheduledStart,
           let end = Calendar.current.date(byAdding: .minute, value: item.durationMinutes, to: start) {
            Text(PlannerTimeFormat.range(from: start, to: end))
                .font(.caption)
                .foregroundStyle(PlannerTheme.secondaryText)
                .lineLimit(1)
        }
    }

    private var accessibilitySummary: String {
        guard let start = item.scheduledStart, let end = item.scheduledEnd else { return item.title }
        let time = "\(PlannerTimeFormat.time(start)) to \(PlannerTimeFormat.time(end))"
        return "\(item.title), \(time)\(item.isCompleted ? ", completed" : "")"
    }
}

