import SwiftUI

struct NowCard: View {
    let item: PlannerItem
    let now: Date
    let onComplete: () -> Void
    let onOpen: () -> Void
    var isReadOnly = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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

            Text(item.title)
                .font(.title2.bold())
                .foregroundStyle(PlannerTheme.ink)

            if !isReadOnly {
                actions
            }
        }
        .padding(18)
        .plannerCard()
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button(action: onComplete) {
                Label("Complete", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(PlannerTheme.surface)
                    .background(PlannerTheme.ink, in: RoundedRectangle(cornerRadius: 11))
            }
            .accessibilityLabel("Complete \(item.title)")
            .buttonStyle(.plain)

            Button("Edit", action: onOpen)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .foregroundStyle(PlannerTheme.ink)
                .background(PlannerTheme.separator.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
                .buttonStyle(.plain)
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

