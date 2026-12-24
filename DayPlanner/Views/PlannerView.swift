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
    @State private var calendarImportRequest: CalendarImportRequest?
    @State private var calendarImportConflicts: [Date: CalendarImportResult] = [:]
    @State private var feedback: PlannerFeedback?
    @State private var undoError: String?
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
        let calendarImportRequest = self.calendarImportRequest
        let calendarImportDates = scenePhase == .active && calendarImportRequest == nil
            ? PlannerDay.allCases.map { $0.date(relativeTo: now) } : []
        let feedback = self.feedback
        let selectedDate = selectedDay.date(relativeTo: now)
        let visibleFeedback = feedback.flatMap { notice in
            !isReviewing && Calendar.current.isDate(notice.day, inSameDayAs: selectedDate) ? notice : nil
        }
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
                                }, onFeedback: { self.feedback = $0 }) {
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
                    if let feedback = visibleFeedback {
                        PlannerFeedbackBadge(feedback: feedback, onUndo: { undoFeedback(feedback) })
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 76)
                            .id(feedback.id)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? .easeInOut(duration: 0.18) : .snappy, value: visibleFeedback?.id)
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
            ItemEditorSheet(day: destination.date, store: store, referenceDate: referenceDate)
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
        .alert("Couldn’t Undo", isPresented: showsUndoError, presenting: undoError) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error)
        }
        .task(id: calendarImportRequest) {
            guard let calendarImportRequest else { return }
            await importCalendar(calendarImportRequest, store: store)
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { calendarEventsByDate = [:] }
        }
        .task(id: calendarImportDates) {
            guard !calendarImportDates.isEmpty else { return }
            await watchCalendarEvents(on: calendarImportDates)
        }
        .task(id: feedback?.id) {
            guard let feedback else { return }
            if Calendar.current.isDate(feedback.day, inSameDayAs: selectedDate), !isReviewing {
                let message = feedback.undo == nil ? feedback.message : "\(feedback.message). Undo available."
                AccessibilityNotification.Announcement(message).post()
            }
            do {
                try await Task.sleep(for: feedback.lifetime)
            } catch {
                return
            }
            if self.feedback?.id == feedback.id {
                self.feedback = nil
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
            isImporting: calendarImportRequest != nil,
            canSuggest: scenePhase == .active && selectedDay == .today && reviewSession == nil
                && newItemDay == nil && planningDay == nil && commandDestination == nil,
            onImport: { eventIDs in
                guard calendarImportRequest == nil else { return }
                if feedback?.undo == nil { feedback = nil }
                calendarImportRequest = CalendarImportRequest(day: date, eventIDs: eventIDs)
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

    private func importCalendar(_ request: CalendarImportRequest, store: PlannerStore) async {
        defer { calendarImportRequest = nil }
        let day = request.day
        let calendar = Calendar.current
        do {
            let events = try await calendarReader.events(on: day, calendar: calendar)
            try Task.checkCancellation()
            let result = try store.importCalendarEvents(request.selectedEvents(from: events), on: day, calendar: calendar)
            let visibleDates = PlannerDay.allCases.map { $0.date(relativeTo: now, calendar: calendar) }
            calendarImportConflicts = calendarImportConflicts.filter { visibleDates.contains($0.key) }
            if result.conflicts.isEmpty {
                calendarImportConflicts.removeValue(forKey: day)
            } else {
                calendarImportConflicts[day] = result
            }
            if let importUndo = result.undo {
                let message = result.importedCount == 1 ? "Imported event removed" : "Imported events removed"
                let undo = PlannerFeedback.Undo(successMessage: message) {
                    try store.undoCalendarImport(importUndo, calendar: calendar)
                    calendarImportConflicts.removeValue(forKey: day)
                }
                feedback = .calendarImport(day: day, result: result, undo: undo)
            } else if result.conflicts.isEmpty && feedback?.undo == nil {
                feedback = .calendarImport(day: day, result: result, undo: nil)
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            calendarImportError = error
            showsCalendarImportError = true
        }
    }

    private var showsUndoError: Binding<Bool> {
        Binding(get: { undoError != nil }, set: { isShowing in
            if !isShowing { undoError = nil }
        })
    }

    private func undoFeedback(_ feedback: PlannerFeedback) {
        guard self.feedback?.id == feedback.id, let undo = feedback.undo else { return }
        do {
            try undo.perform()
            self.feedback = PlannerFeedback(day: feedback.day, message: undo.successMessage)
        } catch {
            switch error {
            case PlannerError.staleExtension, PlannerError.staleCalendarImport:
                self.feedback = nil
            default:
                break
            }
            undoError = error.localizedDescription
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
