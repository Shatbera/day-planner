import SwiftUI

struct AIPlanningSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: AIPlanSession
    @State private var editingItem: AIPlanItem?
    @State private var previewCode = ""
    @State private var hasPreviewAccess = false
    @State private var showsPreviewAccess = true
    @FocusState private var isPromptFocused: Bool
    let store: PlannerStore
    let service: AIPlanningService
    let referenceDate: Date?

    init(day: Date, store: PlannerStore, service: AIPlanningService, referenceDate: Date? = nil) {
        _session = State(initialValue: AIPlanSession(day: day))
        self.store = store
        self.service = service
        self.referenceDate = referenceDate
    }

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            Form {
                if service.requiresPreviewAccess {
                    Section {
                        DisclosureGroup("Private preview access", isExpanded: $showsPreviewAccess) {
                            SecureField("Preview access code", text: $previewCode)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("ai-preview-code")
                            Button("Save access") {
                                do {
                                    try service.savePreviewAccess(previewCode)
                                    hasPreviewAccess = true
                                    previewCode = ""
                                    showsPreviewAccess = false
                                    session.errorMessage = nil
                                    isPromptFocused = true
                                } catch { session.errorMessage = error.localizedDescription }
                            }
                            .disabled(previewCode.isEmpty)
                            if hasPreviewAccess { Text("Access is saved on this device.").foregroundStyle(.secondary) }
                        }
                    } footer: {
                        Text("Use your private preview code. Your OpenAI API key stays on the server.")
                    }
                }
                Section {
                    Text(session.day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.headline)
                        .accessibilityIdentifier("ai-selected-date")
                    Text("Describe your tasks, fixed commitments, and time you want to keep free.")
                        .foregroundStyle(.secondary)
                    TextField("Class 2–4 PM, one hour of Python, groceries…", text: $session.prompt, axis: .vertical)
                        .lineLimit(4...8)
                        .focused($isPromptFocused)
                        .accessibilityIdentifier("ai-prompt")
                        .disabled(session.isGenerating)
                    if session.prompt.count > 4000 {
                        Text("Keep your request under 4,000 characters.").foregroundStyle(.red)
                    }
                    Button {
                        isPromptFocused = false
                        session.requestGeneration()
                    } label: {
                        HStack {
                            Label(session.proposal == nil ? "Suggest a plan" : "Generate again", systemImage: "sparkles")
                            Spacer()
                            if session.isGenerating { ProgressView() }
                        }
                    }
                    .accessibilityIdentifier("ai-generate")
                    .disabled(session.isGenerating || session.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || session.prompt.count > 4000 || (service.requiresPreviewAccess && !hasPreviewAccess))
                } header: {
                    Text("What’s on your day?")
                } footer: {
                    Text("Your request and this day’s items are sent to OpenAI to suggest a plan. Review it before applying. Existing items stay in place.")
                }

                if let error = session.errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("ai-error")
                    }
                }

                if session.proposal != nil {
                    if session.requestChanged {
                        Text("Your request has changed. Generate again to update the proposal.")
                            .foregroundStyle(.secondary)
                    }
                    AIPlanReview(session: session) { editingItem = $0 }
                        .disabled(session.isGenerating)
                }
            }
            .scrollContentBackground(.hidden)
            .background(PlannerTheme.background)
            .navigationTitle("Plan my day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply plan") {
                        isPromptFocused = false
                        if session.apply(store: store, now: referenceDate ?? .now) { dismiss() }
                    }
                    .fontWeight(.semibold)
                    .disabled(session.isGenerating || session.proposal?.items.isEmpty != false || session.requestChanged)
                    .accessibilityIdentifier("ai-apply")
                }
            }
            .task {
                guard service.requiresPreviewAccess else {
                    isPromptFocused = true
                    return
                }
                do { hasPreviewAccess = try service.hasPreviewAccess() }
                catch { session.errorMessage = error.localizedDescription }
                showsPreviewAccess = !hasPreviewAccess
                isPromptFocused = !service.requiresPreviewAccess || hasPreviewAccess
            }
            .task(id: session.generationID) {
                await session.generate(using: service, store: store, now: referenceDate ?? .now)
            }
        }
        .sheet(item: $editingItem) { item in
            AIPlanItemEditor(item: item, day: session.day) { edited in
                guard let index = session.proposal?.items.firstIndex(where: { $0.id == edited.id }) else { return }
                session.proposal?.items[index] = edited
                session.errorMessage = nil
            }
        }
    }
}
