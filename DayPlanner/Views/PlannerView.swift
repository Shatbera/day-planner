import SwiftData
import SwiftUI
import UIKit

struct PlannerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedDay: PlannerDay = .today
    @State private var now: Date
    @State private var newItemDay: NewItemDay?
    @State private var planningDay: NewItemDay?
    @State private var commandDestination: PlanCommandDestination?
    @State private var reviewSession: AIPlanSession?
    @State private var adjustmentSession: AIPlanSession?
    @State private var showsApplyError = false
    @State private var calendarReader = CalendarEventReader()
    @State private var calendarEventsByDate: [Date: [CalendarImportEvent]] = [:]
    @State private var calendarImportDay: Date?
    @State private var calendarImportConflicts: [Date: CalendarImportResult] = [:]
    @State private var calendarImportNotice: CalendarImportNotice?
    @State private var calendarImportError: (any Error)?
    @State private var showsCalendarImportError = false
    private let referenceDate: Date?

    init(referenceDate: Date? = nil) {
        self.referenceDate = referenceDate
        _now = State(initialValue: referenceDate ?? .now)
    }

    var body: some View {
        let store = PlannerStore(context: modelContext)
        let commandService = PlanCommandService.configured
        let isReviewing = reviewSession != nil
        let calendarImportDay = self.calendarImportDay
        let calendarImportDates = scenePhase == .active && calendarImportDay == nil
            ? PlannerDay.allCases.map { $0.date(relativeTo: now) } : []
        let calendarImportNotice = self.calendarImportNotice
        let selectedDate = selectedDay.date(relativeTo: now)
        let routineRefreshDay = scenePhase == .active ? Calendar.current.startOfDay(for: now) : nil

        NavigationStack {
            TabView(selection: pageSelection) {
                // Keep the current page in place and give the pager no other destination during review.
                ForEach(isReviewing ? [selectedDay] : PlannerDay.allCases) { day in
                    let date = reviewSession?.day ?? day.date(relativeTo: now)
                    DayPlanView(day: day, date: date, now: now, store: store, calendarImport: calendarImport(on: date),
                                reviewSession: reviewSession, referenceDate: referenceDate,
                                onCommand: commandService == nil ? nil : { hasBlocks in
                                    commandDestination = PlanCommandDestination(day: date, hasBlocks: hasBlocks)
                                }) {
                        planningDay = NewItemDay(date: date)
                    }
                        .id(date)
                        .tag(day)
                        .accessibilityHidden(day != selectedDay)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: isReviewing ? .never : .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .overlay(alignment: .bottomTrailing) {
                if !isReviewing {
                    AddItemButton {
                        newItemDay = NewItemDay(date: selectedDay.date(relativeTo: referenceDate ?? .now))
                    }
                    .accessibilityHint("Adds an item to \(selectedDay.title.lowercased())")
                    .padding(20)
                }
            }
            .overlay(alignment: .bottom) {
                ZStack {
                    if let calendarImportNotice, calendarImportNotice.day == selectedDate, !isReviewing {
                        CalendarImportToast(notice: calendarImportNotice)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 72)
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: calendarImportNotice?.id)
            }
            .background(PlannerTheme.background.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let session = reviewSession {
                    AIPlanDraftBar(canApply: !session.previewBlocks.isEmpty, onApply: {
                        if session.apply(store: store, now: referenceDate ?? .now) {
                            finishReview()
                        } else {
                            showsApplyError = true
                        }
                    }, onDiscard: finishReview, onAdjust: session.isCommandReview ? nil : {
                        adjustmentSession = session.makeAdjustmentSession()
                    })
                }
            }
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
                AIPlanningSheet(session: AIPlanSession(day: destination.date), store: store, service: service,
                                referenceDate: referenceDate) { session in
                    reviewSession = session
                }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: $commandDestination) { destination in
            if let commandService {
                PlanCommandSheet(day: destination.day, hasBlocks: destination.hasBlocks, service: commandService,
                                 store: store, referenceDate: referenceDate) { session in
                    reviewSession = session
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: $adjustmentSession) { session in
            if let service = AIPlanningService.configured {
                AIPlanningSheet(session: session, store: store, service: service,
                                referenceDate: referenceDate) { updated in
                    reviewSession = updated
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
        }
        .alert("Couldn’t Apply Plan", isPresented: $showsApplyError, presenting: reviewSession?.errorMessage) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error)
        }
        .alert("Couldn’t Import Calendar", isPresented: $showsCalendarImportError, presenting: calendarImportError) { error in
            if (error as? CalendarImportError) == .accessDenied,
               let settings = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(settings) }
            }
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
        .task(id: calendarImportDay) {
            guard let day = calendarImportDay else { return }
            await importCalendar(on: day, store: store)
        }
        .task(id: calendarImportDates) {
            guard !calendarImportDates.isEmpty else { return }
            await watchCalendarEvents(on: calendarImportDates)
        }
        .task(id: calendarImportNotice?.id) {
            guard let calendarImportNotice else { return }
            if calendarImportNotice.day == selectedDate, !isReviewing {
                AccessibilityNotification.Announcement(calendarImportNotice.message).post()
            }
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }
            if self.calendarImportNotice?.id == calendarImportNotice.id {
                self.calendarImportNotice = nil
            }
        }
        .task(id: routineRefreshDay) {
            guard let routineRefreshDay, commandService != nil else { return }
            _ = try? PlannerRoutineSummary.current(in: store, now: routineRefreshDay)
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

    private func calendarImport(on date: Date) -> CalendarImportPresentation {
        CalendarImportPresentation(
            events: calendarEventsByDate[date] ?? [],
            conflictResult: calendarImportConflicts[date],
            isImporting: calendarImportDay != nil,
            onImport: {
                guard calendarImportDay == nil else { return }
                calendarImportNotice = nil
                calendarImportDay = date
            },
            onDismiss: { calendarImportConflicts.removeValue(forKey: date) }
        )
    }

    private func watchCalendarEvents(on dates: [Date]) async {
        guard !Task.isCancelled else { return }
        let changes = calendarReader.changes.map { _ in () }
        refreshCalendarEvents(on: dates)
        for await _ in changes {
            guard !Task.isCancelled else { return }
            refreshCalendarEvents(on: dates)
        }
    }

    private func refreshCalendarEvents(on dates: [Date]) {
        let calendar = Calendar.current
        calendarEventsByDate = dates.reduce(into: [:]) { eventsByDate, date in
            eventsByDate[date] = calendarReader.eventsIfAuthorized(on: date, calendar: calendar)
        }
    }

    private func importCalendar(on day: Date, store: PlannerStore) async {
        defer { calendarImportDay = nil }
        let calendar = Calendar.current
        do {
            let events = try await calendarReader.events(on: day, calendar: calendar)
            try Task.checkCancellation()
            let result = try store.importCalendarEvents(events, on: day, calendar: calendar)
            let visibleDates = PlannerDay.allCases.map { $0.date(relativeTo: now, calendar: calendar) }
            calendarImportConflicts = calendarImportConflicts.filter { visibleDates.contains($0.key) }
            if result.conflicts.isEmpty {
                calendarImportConflicts.removeValue(forKey: day)
            } else {
                calendarImportConflicts[day] = result
            }
            if result.conflicts.isEmpty || result.importedCount > 0 {
                calendarImportNotice = CalendarImportNotice(day: day, result: result)
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            calendarImportError = error
            showsCalendarImportError = true
        }
    }

    private var pageSelection: Binding<PlannerDay> {
        Binding(get: { selectedDay }, set: { day in
            if reviewSession == nil { selectedDay = day }
        })
    }

    private func finishReview() {
        if let date = reviewSession?.day {
            now = referenceDate ?? .now
            let tomorrow = PlannerDay.tomorrow.date(relativeTo: now)
            selectedDay = Calendar.current.isDate(date, inSameDayAs: tomorrow) ? .tomorrow : .today
        }
        reviewSession = nil
    }
}

private struct NewItemDay: Identifiable {
    let date: Date
    var id: Date { date }
}

private struct PlanCommandDestination: Identifiable {
    let day: Date
    let hasBlocks: Bool
    var id: Date { day }
}

#Preview {
    PlannerView()
        .modelContainer(for: PlannerItem.self, inMemory: true)
}
