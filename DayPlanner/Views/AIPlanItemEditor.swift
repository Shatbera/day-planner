import SwiftUI

struct AIPlanItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlannerItemDraft
    @State private var errorMessage: String?
    let block: AIPlanPreviewBlock
    let canUnschedule: Bool
    let onSave: (PlannerItemDraft) throws -> Void
    let onRemove: () throws -> Void

    init(block: AIPlanPreviewBlock, day: Date, now: Date, canUnschedule: Bool,
         onSave: @escaping (PlannerItemDraft) throws -> Void, onRemove: @escaping () throws -> Void) {
        self.block = block
        self.canUnschedule = canUnschedule
        self.onSave = onSave
        self.onRemove = onRemove
        var draft = PlannerItemDraft(day: day, scheduledStart: block.start, now: now)
        draft.title = block.title
        draft.durationMinutes = block.durationMinutes
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                if block.isRemoval {
                    Text(block.title)
                } else {
                    Section {
                        TextField("Title", text: $draft.title)
                            .accessibilityIdentifier("ai-item-title")
                        if canUnschedule {
                            Toggle("Schedule on timeline", isOn: $draft.isScheduled)
                        }
                        if draft.isScheduled {
                            DatePicker("Start", selection: $draft.startTime, displayedComponents: .hourAndMinute)
                                .environment(\.locale, PlannerTimeFormat.locale)
                        }
                        Picker("Duration", selection: $draft.durationMinutes) {
                            ForEach(Set(ScheduleValidator.durationOptions + [block.durationMinutes]).sorted(), id: \.self) { minutes in
                                Text(PlannerTimeFormat.duration(minutes)).tag(minutes)
                            }
                        }
                    }
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
                Section {
                    Button(removalAction, role: block.isRemoval ? nil : .destructive) { finish(onRemove) }
                        .accessibilityIdentifier("ai-item-remove")
                }
            }
            .scrollContentBackground(.hidden)
            .background(PlannerTheme.background)
            .navigationTitle(block.isRemoval ? "Suggested Removal" : "Edit Suggestion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if !block.isRemoval {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { finish { try onSave(draft) } }
                            .disabled(draft.trimmedTitle.isEmpty)
                            .accessibilityIdentifier("ai-item-save")
                    }
                }
            }
        }
    }

    private var removalAction: String {
        switch block.change {
        case .addition: "Remove Suggestion"
        case .update: "Undo Suggested Change"
        case .removal: "Keep Block"
        }
    }

    private func finish(_ action: () throws -> Void) {
        do {
            try action()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
