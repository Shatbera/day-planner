import SwiftData
import SwiftUI

struct PlannerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedDay: PlannerDay = .today
    @State private var now: Date
    @State private var newItemDay: NewItemDay?
    @State private var planningDay: NewItemDay?
    private let referenceDate: Date?

    init(referenceDate: Date? = nil) {
        self.referenceDate = referenceDate
        _now = State(initialValue: referenceDate ?? .now)
    }

    var body: some View {
        let store = PlannerStore(context: modelContext)

        NavigationStack {
            TabView(selection: $selectedDay) {
                ForEach(PlannerDay.allCases) { day in
                    let date = day.date(relativeTo: now)
                    DayPlanView(day: day, date: date, now: now, store: store) {
                        planningDay = NewItemDay(date: date)
                    }
                        .id(date)
                        .tag(day)
                        .accessibilityHidden(day != selectedDay)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .overlay(alignment: .bottomTrailing) {
                AddItemButton {
                    newItemDay = NewItemDay(date: selectedDay.date(relativeTo: referenceDate ?? .now))
                }
                .accessibilityHint("Adds an item to \(selectedDay.title.lowercased())")
                .padding(20)
            }
            .background(PlannerTheme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .fontDesign(.rounded)
        .sheet(item: $newItemDay) { destination in
            ItemEditorSheet(day: destination.date, store: store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $planningDay) { destination in
            if let service = AIPlanningService.configured {
                AIPlanningSheet(day: destination.date, store: store, service: service, referenceDate: referenceDate)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            // Refresh on foreground and across midnight, without queued scroll callbacks.
            while !Task.isCancelled {
                now = referenceDate ?? .now
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    return
                }
            }
        }
    }
}

private struct NewItemDay: Identifiable {
    let date: Date
    var id: Date { date }
}

#Preview {
    PlannerView()
        .modelContainer(for: PlannerItem.self, inMemory: true)
}
