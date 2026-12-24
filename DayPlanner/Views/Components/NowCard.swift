import SwiftUI

struct NowCard: View {
    let item: PlannerItem
    let now: Date
    let onComplete: () -> Void
    let onOpen: () -> Void
    let scheduledItems: [PlannerItem]
    let onExtend: (Result<TimelineExtension, Error>) -> Void
    var isReadOnly = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                header
                titleRow
            }

            if !isReadOnly {
                VStack(spacing: 4) {
                    completeButton
                    if TimelineExtension.canExtend(item) {
                        extensionActions
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .plannerCard()
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                status.fixedSize()
                Spacer(minLength: 0)
                scheduledRange.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                status
                scheduledRange
            }
        }
    }

    @ViewBuilder private var titleRow: some View {
        if isReadOnly {
            title
        } else {
            Button(action: onOpen) {
                title
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit this block")
            .accessibilityIdentifier("now-edit")
        }
    }

    private var title: some View {
        Text(item.title)
            .font(.title2.bold())
            .foregroundStyle(PlannerTheme.ink)
            .multilineTextAlignment(.leading)
    }

    private var actionShape: RoundedRectangle { RoundedRectangle(cornerRadius: 11) }

    private var completeButton: some View {
        Button(action: onComplete) {
            Label("Complete", systemImage: "checkmark")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(PlannerTheme.surface)
                .background(PlannerTheme.ink, in: actionShape)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Complete \(item.title)")
    }

    private var extensionActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { extensionButtons }
            VStack(spacing: 0) { extensionButtons }
        }
    }

    private var extensionButtons: some View {
        ForEach(TimelineExtension.increments, id: \.self) { minutes in
            let amount = minutes == 60 ? "1 hour" : "\(minutes) min"
            Button {
                onExtend(Result {
                    try TimelineExtension(itemID: item.id, to: item.durationMinutes + minutes,
                                          among: scheduledItems, on: item.day)
                })
            } label: {
                Text("+\(amount)")
                    .font(.footnote.weight(.semibold))
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .foregroundStyle(PlannerTheme.accent)
                    .background(PlannerTheme.blockFill, in: actionShape)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(minutes == 60 ? "Extend by 1 hour" : "Extend by \(minutes) minutes")
            .accessibilityIdentifier("now-extend-\(minutes)")
        }
    }

    private var status: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Label("NOW", systemImage: "sparkle")
                .font(.caption.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(PlannerTheme.currentTime)

            if let end = item.scheduledEnd,
               let remaining = PlannerTimeFormat.remaining(until: end, at: now) {
                Text("·")
                    .font(.caption)
                    .foregroundStyle(PlannerTheme.mutedText)
                    .accessibilityHidden(true)
                Text(remaining)
                    .font(.caption)
                    .foregroundStyle(PlannerTheme.secondaryText)
                    .monospacedDigit()
                    .accessibilityIdentifier("now-remaining")
            }
        }
    }

    @ViewBuilder
    private var scheduledRange: some View {
        if let start = item.scheduledStart, let end = item.scheduledEnd {
            Text(PlannerTimeFormat.range(from: start, to: end))
                .font(.footnote.weight(.medium))
                .foregroundStyle(PlannerTheme.mutedText)
        }
    }
}
