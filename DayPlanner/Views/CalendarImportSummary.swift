import SwiftUI

struct CalendarImportPresentation {
    let events: [CalendarImportEvent]
    let conflictResult: CalendarImportResult?
    let isImporting: Bool
    let canSuggest: Bool
    let onImport: (Set<String>?) -> Void
    let onDismiss: () -> Void
}

struct CalendarSuggestionView: View {
    let suggestion: CalendarSuggestion
    let isImporting: Bool
    let onImport: () -> Void
    let onIgnore: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                label.fixedSize()
                Spacer(minLength: 0)
                actions.fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .plannerCard()
    }

    private var label: some View {
        let count = suggestion.eventIDs.count
        let title = suggestion.isUpdate
            ? (count == 1 ? "1 new calendar event" : "\(count) new calendar events")
            : (count == 1 ? "1 calendar event today" : "\(count) calendar events today")
        return Label(title, systemImage: "calendar")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(PlannerTheme.ink)
            .accessibilityIdentifier("calendar-suggestion")
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button(isImporting ? "Importing…" : "Import", action: onImport)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("calendar-suggestion-import")
            Button("Ignore", action: onIgnore)
                .foregroundStyle(PlannerTheme.secondaryText)
                .accessibilityIdentifier("calendar-suggestion-ignore")
        }
        .font(.subheadline.weight(.semibold))
        .frame(minHeight: 44)
        .disabled(isImporting)
    }
}

extension PlannerFeedback {
    static func calendarImport(day: Date, result: CalendarImportResult, undo: Undo?) -> PlannerFeedback {
        let message: String
        if result.importedCount == 1 {
            message = "1 event imported"
        } else if result.importedCount > 1 {
            message = "\(result.importedCount) events imported"
        } else if result.alreadyImportedCount > 0 {
            message = "No new events"
        } else {
            message = "No timed events to import"
        }
        return PlannerFeedback(day: day, message: message, systemImage: result.importedCount > 0 ? "checkmark" : nil,
                               accessibilityIdentifier: "calendar-import-toast", undo: undo)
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
