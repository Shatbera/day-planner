import SwiftUI

struct AIPlanItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlannerItemDraft
    @State private var errorMessage: String?
    private let item: AIPlanItem
    private let day: Date
    private let onSave: (AIPlanItem) -> Void

    init(item: AIPlanItem, day: Date, onSave: @escaping (AIPlanItem) -> Void) {
        self.item = item
        self.day = day
        self.onSave = onSave
        _draft = State(initialValue: (try? item.editorDraft(on: day)) ?? PlannerItemDraft(day: day))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    TextField("Title", text: $draft.title).accessibilityIdentifier("ai-item-title")
                    Toggle("Schedule on timeline", isOn: $draft.isScheduled)
                    if draft.isScheduled {
                        DatePicker("Start", selection: $draft.startTime, displayedComponents: .hourAndMinute)
                            .environment(\.locale, PlannerTimeFormat.locale)
                    }
                    Picker("Duration", selection: $draft.durationMinutes) {
                        ForEach(ScheduleValidator.durationOptions, id: \.self) { minutes in
                            Text(PlannerTimeFormat.duration(minutes)).tag(minutes)
                        }
                    }
                }
                if !item.note.isEmpty {
                    Section("Planning note") { Text(item.note).foregroundStyle(.secondary) }
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
            .scrollContentBackground(.hidden)
            .background(PlannerTheme.background)
            .navigationTitle("Edit proposed item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(draft.trimmedTitle.isEmpty)
                }
            }
        }
    }

    private func save() {
        do {
            let start = try draft.scheduledStart(on: day)
            if let start { try ScheduleValidator.validate(start: start, durationMinutes: draft.durationMinutes, on: day) }
            var edited = item
            edited.title = draft.trimmedTitle
            edited.startMinute = start.map { AIPlanningContext.minute($0) }
            edited.durationMinutes = draft.durationMinutes
            if draft.durationMinutes != item.durationMinutes { edited.durationIsEstimate = false }
            onSave(edited)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
