import SwiftUI

enum TimelineDragStyle {
    case available
    case unavailable

    var borderColor: Color {
        self == .available ? PlannerTheme.accent : .red
    }
}

struct TimelineItemView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var compactTitleWidth: CGFloat = 72
    let item: PlannerItem
    var displayedStart: Date? = nil
    let onSelect: () -> Void
    let onToggleCompletion: () -> Void
    var isReadOnly = false
    var dragStyle: TimelineDragStyle? = nil

    private var duration: Int { item.durationMinutes }
    private var isCompact: Bool { duration <= 30 }
    private var usesSmallType: Bool { duration < 30 }
    private var showsCompletionButton: Bool { !isReadOnly && duration >= 15 }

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
            if isReadOnly {
                label
            } else {
                Button(action: onSelect) {
                    label
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accessibilitySummary)
            }
            if dragStyle == .unavailable {
                Text("Unavailable")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PlannerTheme.secondaryText)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            if showsCompletionButton {
                CompletionButton(item: item, expandsVertically: true,
                                 symbolFont: .subheadline,
                                 action: onToggleCompletion)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, showsCompletionButton ? 2 : 12)
        .background(item.isCompleted ? PlannerTheme.surface : PlannerTheme.blockFill)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(item.isCompleted ? PlannerTheme.completion : PlannerTheme.accent)
                .frame(width: 3)
                .padding(.vertical, isCompact ? 3 : 7)
        }
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay {
            let outline = RoundedRectangle(cornerRadius: 13)
            if let dragStyle {
                outline.strokeBorder(dragStyle.borderColor, lineWidth: 2)
            } else {
                outline.stroke((item.isCompleted ? PlannerTheme.separator : PlannerTheme.accent).opacity(0.25))
            }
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
        Group {
            if isCompact {
                if dragStyle == .unavailable {
                    title
                } else {
                    compactLabel
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    title
                    timeText
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var compactLabel: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title.frame(minWidth: compactTitleWidth, idealWidth: compactTitleWidth,
                            maxWidth: .infinity, alignment: .leading)
                timeText.fixedSize(horizontal: true, vertical: false)
            }
            title
        }
    }

    private var title: some View {
        Text(item.title)
            .font(usesSmallType ? .footnote.weight(.semibold) : .body.weight(.semibold))
            .foregroundStyle(item.isCompleted ? PlannerTheme.mutedText : PlannerTheme.ink)
            .strikethrough(item.isCompleted)
            .lineLimit(isCompact ? 1 : 2)
            .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private var timeText: some View {
        if let start = displayedStart ?? item.scheduledStart,
           let end = Calendar.current.date(byAdding: .minute, value: duration, to: start) {
            Text(PlannerTimeFormat.range(from: start, to: end))
                .font(usesSmallType ? .caption2 : .caption)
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

