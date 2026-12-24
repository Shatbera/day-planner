import SwiftUI

struct TimelineSuggestionView: View {
    let block: AIPlanPreviewBlock
    var onSelect: (() -> Void)? = nil
    var displayedStart: Date? = nil
    var dragStyle: TimelineDragStyle? = nil

    var body: some View {
        Group {
            if let onSelect {
                Button(action: onSelect) { card.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            } else {
                card.accessibilityElement(children: .ignore)
            }
        }
        .accessibilityLabel(accessibilitySummary)
        .accessibilityIdentifier(block.isRemoval ? "ai-removal-\(block.title)" : "ai-proposed-\(block.title)")
    }

    private var card: some View {
        Group {
            if isRow {
                details
            } else {
                ViewThatFits(in: .vertical) {
                    details.fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        title.font(.footnote.weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                        if let changeDescription {
                            Text(changeDescription)
                                .font(.caption2)
                                .foregroundStyle(PlannerTheme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isRow ? 10 : 0)
        .frame(maxWidth: .infinity, minHeight: isRow ? 64 : nil, maxHeight: .infinity, alignment: .leading)
        .background(PlannerTheme.surface, in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            let outline = RoundedRectangle(cornerRadius: 13)
            if let dragStyle {
                outline.strokeBorder(dragStyle.borderColor, lineWidth: 2)
                    .allowsHitTesting(false)
            } else {
                outline.strokeBorder(block.isRemoval ? PlannerTheme.secondaryText : PlannerTheme.accent,
                                     style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .allowsHitTesting(false)
            }
        }
    }

    private var isRow: Bool { block.isRemoval || block.start == nil }

    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            title.font(.body.weight(.semibold)).lineLimit(2)
            Text(timeDescription)
                .font(.caption)
                .foregroundStyle(PlannerTheme.secondaryText)
                .lineLimit(1)
            if let changeDescription {
                Text(changeDescription)
                    .font(.caption)
                    .foregroundStyle(PlannerTheme.secondaryText)
            }
        }
    }

    private var title: some View {
        Text(block.title)
            .strikethrough(block.isRemoval)
            .foregroundStyle(PlannerTheme.ink)
    }

    private var timeDescription: String {
        if let start = displayedStart ?? block.start,
           let end = Calendar.current.date(byAdding: .minute, value: block.durationMinutes, to: start) {
            return PlannerTimeFormat.range(from: start, to: end)
        }
        return PlannerTimeFormat.duration(block.durationMinutes)
    }

    private var changeDescription: String? {
        guard case .update(let previous) = block.change else { return nil }
        var changes: [String] = []
        let start = displayedStart ?? block.start
        if start != previous.start {
            if let oldStart = previous.start {
                let time = PlannerTimeFormat.time(oldStart)
                changes.append(start == nil ? "Was at \(time)" : "Moved from \(time)")
            } else {
                changes.append("Was unscheduled")
            }
        }
        if block.durationMinutes != previous.durationMinutes {
            changes.append("\(previous.durationMinutes) → \(block.durationMinutes) min")
        }
        if block.title != previous.title { changes.append("Was \(previous.title)") }
        return changes.isEmpty ? nil : changes.joined(separator: " · ")
    }

    private var accessibilitySummary: String {
        let prefix = block.isRemoval ? "Will be removed" : "Suggested"
        return ["\(prefix): \(block.title)", timeDescription, changeDescription]
            .compactMap { $0 }.joined(separator: ", ")
    }
}
