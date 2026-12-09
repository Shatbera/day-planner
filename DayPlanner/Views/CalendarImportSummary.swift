import SwiftUI

struct CalendarImportPresentation {
    let events: [CalendarImportEvent]
    let conflictResult: CalendarImportResult?
    let isImporting: Bool
    let onImport: () -> Void
    let onDismiss: () -> Void
}

struct CalendarImportNotice: Identifiable {
    let id = UUID()
    let day: Date
    let message: String
    let showsCheckmark: Bool

    init(day: Date, result: CalendarImportResult) {
        self.day = day
        showsCheckmark = result.importedCount > 0
        if result.importedCount == 1 {
            message = "1 event imported"
        } else if result.importedCount > 1 {
            message = "\(result.importedCount) events imported"
        } else if result.alreadyImportedCount > 0 {
            message = "No new events"
        } else {
            message = "No timed events to import"
        }
    }
}

struct CalendarImportToast: View {
    let notice: CalendarImportNotice

    var body: some View {
        HStack(spacing: 8) {
            if notice.showsCheckmark {
                Image(systemName: "checkmark")
                    .accessibilityHidden(true)
            }
            Text(notice.message)
                .multilineTextAlignment(.center)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(PlannerTheme.ink)
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(.regularMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(PlannerTheme.separator.opacity(0.7))
        }
        .accessibilityIdentifier("calendar-import-toast")
        .allowsHitTesting(false)
    }
}

struct CalendarImportConflictButton: View {
    let count: Int
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 5) {
                Text(count == 1 ? "1 calendar event skipped" : "\(count) calendar events skipped")
                Image(systemName: "chevron.right")
                    .accessibilityHidden(true)
            }
            .font(.footnote.weight(.semibold))
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(PlannerTheme.accent)
        .accessibilityIdentifier("calendar-import-result")
    }
}

struct CalendarImportConflictsSheet: View {
    @Environment(\.dismiss) private var dismiss

    let conflicts: [CalendarImportResult.Conflict]
    let scheduledItems: [PlannerItem]
    let onShowBlock: (UUID) -> Void
    let onClearNotice: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(conflicts) { conflict in
                        conflictCard(for: conflict.event)
                    }
                    Button("Dismiss notice") {
                        dismiss()
                        onClearNotice()
                    }
                    .font(.subheadline)
                }
                .padding(18)
            }
            .background(PlannerTheme.background)
            .navigationTitle(conflicts.count == 1 ? "Calendar conflict" : "Calendar conflicts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func conflictCard(for event: CalendarImportSlot) -> some View {
        let overlaps = scheduledItems.compactMap { item -> PlanBlock? in
            guard let start = item.scheduledStart, let end = item.scheduledEnd,
                  event.overlaps(start: start, end: end) else { return nil }
            return PlanBlock(id: item.id, slot: CalendarImportSlot(title: item.title, start: start, end: end))
        }
        let sharedTime = overlaps.count == 1 && overlaps.first?.slot.start == event.start
            && overlaps.first?.slot.end == event.end

        return VStack(alignment: .leading, spacing: 12) {
            if sharedTime {
                Text(timeRange(event))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PlannerTheme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            eventDetails("Calendar · Skipped", slot: event, showTime: !sharedTime)

            if overlaps.isEmpty {
                Text("This time is now free. Import from Calendar to try again.")
                    .font(.footnote)
                    .foregroundStyle(PlannerTheme.secondaryText)
            }
            ForEach(overlaps) { block in
                Divider()
                eventDetails("Your plan · Kept", slot: block.slot, showTime: !sharedTime)
                Button("Show block", systemImage: "arrow.down.to.line") {
                    onShowBlock(block.id)
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .accessibilityLabel("Show block \(block.slot.title)")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plannerCard()
    }

    private func eventDetails(_ label: String, slot: CalendarImportSlot, showTime: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(PlannerTheme.secondaryText)
            Text(slot.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(PlannerTheme.ink)
            if showTime {
                Text(timeRange(slot))
                    .font(.subheadline)
                    .foregroundStyle(PlannerTheme.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func timeRange(_ slot: CalendarImportSlot) -> String {
        PlannerTimeFormat.range(from: slot.start, to: slot.end)
    }

    private struct PlanBlock: Identifiable {
        let id: UUID
        let slot: CalendarImportSlot
    }
}
