import SwiftUI

struct ItemEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: PlannerItem?
    let day: Date
    let store: PlannerStore
    private let referenceDate: Date?
    private let onWillDismiss: () -> Void
    private let onDelete: (PlannerStore.DeletedItem) -> Void

    private enum StartMode {
        case automatic, manual, unavailable
    }

    @State private var draft: PlannerItemDraft
    @State private var startMode = StartMode.manual
    @State private var errorMessage: String?
    @State private var isConfirmingDelete = false
    @FocusState private var isTitleFocused: Bool

    private var canSave: Bool {
        !draft.trimmedTitle.isEmpty && startMode != .unavailable
    }

    private var startSelection: Binding<Date> {
        Binding(get: { draft.startTime }, set: { start in
            draft.startTime = start
            startMode = .manual
            errorMessage = nil
        })
    }

    private var durationOptions: [Int] {
        var durations = Set(ScheduleValidator.durationOptions)
        if let item { durations.insert(item.durationMinutes) }
        return durations.sorted()
    }

    init(item: PlannerItem, store: PlannerStore, onDelete: @escaping (PlannerStore.DeletedItem) -> Void) {
        self.item = item
        self.day = item.day
        self.store = store
        self.referenceDate = nil
        self.onWillDismiss = {}
        self.onDelete = onDelete
        _draft = State(initialValue: PlannerItemDraft(item: item))
    }

    init(day: Date, scheduledStart: Date? = nil, store: PlannerStore, referenceDate: Date? = nil,
         onWillDismiss: @escaping () -> Void = {}) {
        self.item = nil
        self.day = day
        self.store = store
        self.referenceDate = referenceDate
        self.onWillDismiss = onWillDismiss
        self.onDelete = { _ in }
        _draft = State(initialValue: PlannerItemDraft(day: day, scheduledStart: scheduledStart,
                                                     now: referenceDate ?? .now))
        _startMode = State(initialValue: scheduledStart == nil ? .automatic : .manual)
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
                            if item == nil, canSave { save() }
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
                            selection: startSelection,
                            displayedComponents: .hourAndMinute
                        )
                        .environment(\.locale, PlannerTimeFormat.locale)
                        .accessibilityIdentifier("item-start")

                        Picker("Duration", selection: durationSelection) {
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
            .onChange(of: draft.isScheduled) { suggestStart() }
            .onChange(of: draft.durationMinutes) { suggestStart() }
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
                        .disabled(!canSave)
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
            }
        }
    }

    private var durationSelection: Binding<Int> {
        Binding(get: { draft.durationMinutes }, set: { duration in
            draft.durationMinutes = duration
        })
    }

    private func suggestStart() {
        errorMessage = nil
        guard startMode != .manual else { return }
        startMode = .automatic
        guard draft.isScheduled else { return }
        do {
            let items = try store.items(on: day)
            guard let start = ScheduleValidator.nextOpening(on: day, durationMinutes: draft.durationMinutes,
                                                           among: items, now: referenceDate ?? .now) else {
                startMode = .unavailable
                errorMessage = "No opening fits. Try a shorter block, choose a time or turn off scheduling."
                return
            }
            draft.startTime = start
        } catch {
            startMode = .unavailable
            errorMessage = error.localizedDescription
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
            onDelete(try store.delete(item))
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

