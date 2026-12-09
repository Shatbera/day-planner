import SwiftUI

struct ItemEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: PlannerItem?
    let day: Date
    let store: PlannerStore
    private let onWillDismiss: () -> Void

    @State private var draft: PlannerItemDraft
    @State private var errorMessage: String?
    @State private var isConfirmingDelete = false
    @FocusState private var isTitleFocused: Bool

    private var durationOptions: [Int] {
        let presets = ScheduleValidator.durationOptions
        guard let duration = item?.durationMinutes, !presets.contains(duration) else { return presets }
        return (presets + [duration]).sorted()
    }

    init(item: PlannerItem, store: PlannerStore) {
        self.item = item
        self.day = item.day
        self.store = store
        self.onWillDismiss = {}
        _draft = State(initialValue: PlannerItemDraft(item: item))
    }

    init(day: Date, scheduledStart: Date? = nil, store: PlannerStore,
         onWillDismiss: @escaping () -> Void = {}) {
        self.item = nil
        self.day = day
        self.store = store
        self.onWillDismiss = onWillDismiss
        _draft = State(initialValue: PlannerItemDraft(day: day, scheduledStart: scheduledStart))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    TextField("What needs your attention?", text: $draft.title)
                        .focused($isTitleFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            isTitleFocused = false
                            if item == nil, !draft.trimmedTitle.isEmpty { save() }
                        }
                        .accessibilityIdentifier("item-title")
                    if item != nil {
                        Toggle("Completed", isOn: $draft.isCompleted)
                    }
                }

                Section {
                    Toggle("Schedule on timeline", isOn: $draft.isScheduled.animation())
                        .accessibilityIdentifier("item-scheduled")

                    if draft.isScheduled {
                        DatePicker(
                            "Start",
                            selection: $draft.startTime,
                            displayedComponents: .hourAndMinute
                        )
                        .environment(\.locale, PlannerTimeFormat.locale)
                        .accessibilityIdentifier("item-start")

                        Picker("Duration", selection: $draft.durationMinutes) {
                            ForEach(durationOptions, id: \.self) { minutes in
                                Text(PlannerTimeFormat.duration(minutes)).tag(minutes)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("item-duration")
                    }
                } header: {
                    Text("Plan")
                } footer: {
                    Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if item != nil {
                    Section {
                        Button("Delete Item", role: .destructive) {
                            isConfirmingDelete = true
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PlannerTheme.background)
            .navigationTitle(item == nil ? "New Item" : "Edit Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: close)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(item == nil ? "Add" : "Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(draft.trimmedTitle.isEmpty)
                }
            }
            .task { isTitleFocused = item == nil }
            .confirmationDialog(
                "Delete this item?",
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("Delete Item", role: .destructive) { deleteItem() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This cannot be undone.")
            }
        }
    }

    private func save() {
        errorMessage = nil
        do {
            if let item {
                try store.update(item, from: draft)
            } else {
                try store.add(from: draft, on: day)
            }
            close()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteItem() {
        guard let item else { return }
        do {
            try store.delete(item)
            close()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func close() {
        onWillDismiss()
        dismiss()
    }
}

