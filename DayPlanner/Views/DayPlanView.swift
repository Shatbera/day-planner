import SwiftData
import SwiftUI

struct DayPlanView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    let day: PlannerDay
    let date: Date
    let now: Date
    let store: PlannerStore
    let calendarImport: CalendarImportPresentation?
    let onCommand: ((Bool) -> Void)?
    let onFeedback: (PlannerFeedback) -> Void
    let onPlan: () -> Void
    let reviewSession: AIPlanSession?
    let referenceDate: Date?
    private var isReviewing: Bool { reviewSession != nil }
    private var editingTime: Date { referenceDate ?? .now }
    private var displayedDay: PlannerDay? {
        if !isReviewing { return day }
        return PlannerDay.allCases.first {
            Calendar.current.isDate(date, inSameDayAs: $0.date(relativeTo: now))
        }
    }

    @Query private var items: [PlannerItem]
    @State private var editorDestination: EditorDestination?
    @State private var pendingDeletion: PlannerStore.DeletedItem?
    @State private var showsCreationPreview = false
    @State private var errorMessage = ""
    @State private var isShowingError = false
    @State private var showsCalendarConflicts = false
    @State private var calendarBlockToShow: UUID?
    @State private var visibleSuggestion: CalendarSuggestion?

    init(day: PlannerDay, date: Date, now: Date, store: PlannerStore, calendarImport: CalendarImportPresentation? = nil,
         reviewSession: AIPlanSession? = nil, referenceDate: Date? = nil, onCommand: ((Bool) -> Void)? = nil,
         onFeedback: @escaping (PlannerFeedback) -> Void,
         onPlan: @escaping () -> Void = {}) {
        self.day = day
        self.date = date
        self.now = now
        self.store = store
        self.calendarImport = calendarImport
        self.onCommand = onCommand
        self.onFeedback = onFeedback
        self.onPlan = onPlan
        self.reviewSession = reviewSession
        self.referenceDate = referenceDate
        let start = Calendar.current.startOfDay(for: date)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        var descriptor = FetchDescriptor<PlannerItem>(
            predicate: #Predicate<PlannerItem> { $0.day >= start && $0.day < end },
            sortBy: [SortDescriptor(\PlannerItem.createdAt)]
        )
        descriptor.includePendingChanges = false
        _items = Query(descriptor)
    }

    var body: some View {
        let blocks = reviewSession?.previewBlocks ?? []
        let replacedIDs = Set(blocks.compactMap { block -> UUID? in
            if case .addition = block.change { return nil }
            return block.id
        })
        let visibleItems = items.filter { !replacedIDs.contains($0.id) }
        let scheduledItems = visibleItems.filter { $0.scheduledStart != nil }.sorted {
            ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture)
        }
        let unscheduledItems = visibleItems.filter { $0.scheduledStart == nil }.sorted {
            if $0.isCompleted != $1.isCompleted { return !$0.isCompleted }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        let isToday = displayedDay == .today
        let current = isToday ? ScheduleValidator.currentItem(at: now, among: scheduledItems) : nil
        let showsNowCard = current != nil
        let nowCardAnimation: Animation? = reduceMotion ? nil : .snappy
        let suggestions = blocks.filter { !$0.isRemoval }
        let removals = blocks.filter(\.isRemoval).sorted {
            ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture)
        }

        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        pageHeading

                        if !removals.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Will be removed")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(PlannerTheme.secondaryText)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(removals) { block in
                                    TimelineSuggestionView(block: block, onSelect: { openSuggestion(block) })
                                }
                            }
                        }

                        if let current {
                            NowCard(
                                item: current,
                                now: now,
                                onComplete: { toggleCompletion(current) },
                                onOpen: { editorDestination = .edit(current) },
                                scheduledItems: scheduledItems,
                                onExtend: extendFromNow,
                                isReadOnly: isReviewing
                            )
                        }

                        DayTimelineView(
                            date: date,
                            items: scheduledItems,
                            referenceDate: isToday ? now : nil,
                            pendingStart: showsCreationPreview ? editorDestination?.creationStart : nil,
                            onSelect: { editorDestination = .edit($0) },
                            onToggleCompletion: { toggleCompletion($0) },
                            onJumpToNow: {
                                withAnimation(.snappy) {
                                    proxy.scrollTo(
                                        TimelineGeometry.hourAnchor(Calendar.current.component(.hour, from: now)),
                                        anchor: .top
                                    )
                                }
                            },
                            onCreate: {
                                showsCreationPreview = true
                                editorDestination = .new(day: date, start: $0)
                            },
                            onMove: reschedule,
                            suggestions: suggestions.filter { $0.start != nil },
                            isReadOnly: isReviewing,
                            onEditSuggestion: openSuggestion,
                            onMoveSuggestion: moveSuggestion,
                            calendarConflictCount: calendarImport?.conflictResult?.conflicts.count ?? 0,
                            onOpenCalendarConflicts: { showsCalendarConflicts = true }
                        )
                        .id("timeline")
                        .modifier(
                            TimelineScrollAnchor(
                                showsNowCard: showsNowCard,
                                viewportHeight: viewport.size.height,
                                restore: { anchor in
                                    withAnimation(nowCardAnimation) {
                                        proxy.scrollTo("timeline", anchor: anchor)
                                    }
                                }
                            )
                        )

                        UnscheduledSection(
                            title: displayedDay?.unscheduledTitle ?? "Unscheduled",
                            items: unscheduledItems,
                            onSelect: { editorDestination = .edit($0) },
                            onToggleCompletion: { toggleCompletion($0, animation: .snappy) },
                            suggestions: suggestions.filter { $0.start == nil },
                            isReadOnly: isReviewing,
                            onEditSuggestion: openSuggestion
                        )
                    }
                    .animation(nowCardAnimation, value: showsNowCard)
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
                    .padding(.bottom, isReviewing ? 20 : 80)
                    .coordinateSpace(name: "day-content")
                }
                .coordinateSpace(name: "day-scroll")
                .scrollDismissesKeyboard(.interactively)
                .scrollIndicators(.hidden)
                .background(PlannerTheme.background)
                .sheet(isPresented: $showsCalendarConflicts, onDismiss: {
                    showCalendarBlock(in: scheduledItems, using: proxy)
                }) {
                    calendarConflictsSheet(scheduledItems: scheduledItems)
                }
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { visibleSuggestion = nil }
        }
        .sheet(item: $editorDestination, onDismiss: finishEditorDismissal) { destination in
            Group {
                switch destination {
                case .edit(let item):
                    ItemEditorSheet(item: item, store: store, onDelete: { pendingDeletion = $0 })
                case .new(let day, let start):
                    ItemEditorSheet(day: day, scheduledStart: start, store: store,
                                    onWillDismiss: clearCreationPreview)
                case .suggestion(let block):
                    if let reviewSession {
                        let proposal = reviewSession.proposal
                        let canUnschedule = proposal?.carryForwardItemIDs.contains(block.id) != true
                            && proposal?.calendarEditItemIDs.contains(block.id) != true
                        AIPlanItemEditor(block: block, day: date, now: editingTime,
                                         canUnschedule: canUnschedule,
                                         onSave: { draft in
                            let start = try draft.scheduledStart(on: date)
                            try reviewSession.editSuggestion(block.id, title: draft.title, start: start,
                                                             durationMinutes: draft.durationMinutes, store: store, now: editingTime)
                        }, onRemove: {
                            try reviewSession.removeSuggestion(block.id, store: store, now: editingTime)
                        })
                    }
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .alert("Couldn’t Update Item", isPresented: $isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
    }

    private var pageHeading: some View {
        VStack(alignment: .leading, spacing: 5) {
            dayTitle
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    dateLabel.fixedSize()
                    Spacer(minLength: 0)
                    dailySummary.fixedSize()
                }
                VStack(alignment: .leading, spacing: 5) {
                    dateLabel
                    dailySummary
                }
            }
            if !isReviewing {
                dayActions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var calendarSuggestion: CalendarSuggestion? {
        guard day == .today, let calendarImport else { return nil }
        guard calendarImport.canSuggest, !calendarImport.isImporting,
              editorDestination == nil, !showsCalendarConflicts else { return visibleSuggestion }
        return store.calendarSuggestion(for: calendarImport.events, among: items, on: date,
                                        current: visibleSuggestion)
    }

    private var dayActions: some View {
        let suggestion = calendarSuggestion
        return VStack(alignment: .leading, spacing: 5) {
            if let suggestion, let calendarImport {
                CalendarSuggestionView(suggestion: suggestion, isImporting: calendarImport.isImporting,
                                       onImport: { calendarImport.onImport(suggestion.eventIDs) },
                                       onIgnore: { visibleSuggestion = nil })
                planButton
            } else {
                standardActions
            }
        }
        .onChange(of: suggestion, initial: true) {
            guard suggestion != visibleSuggestion else { return }
            visibleSuggestion = suggestion
            if let suggestion { store.recordCalendarSuggestion(suggestion) }
        }
    }

    private var standardActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                calendarImportButton.fixedSize()
                planButton.fixedSize()
            }
            VStack(alignment: .leading, spacing: items.isEmpty ? 8 : 0) {
                calendarImportButton
                planButton
            }
        }
    }

    @ViewBuilder private func calendarConflictsSheet(scheduledItems: [PlannerItem]) -> some View {
        if let calendarImport, let result = calendarImport.conflictResult {
            CalendarImportConflictsSheet(
                conflicts: result.conflicts,
                scheduledItems: scheduledItems,
                onShowBlock: { calendarBlockToShow = $0 },
                onClearNotice: calendarImport.onDismiss
            )
        }
    }

    private func showCalendarBlock(in scheduledItems: [PlannerItem], using proxy: ScrollViewProxy) {
        defer { calendarBlockToShow = nil }
        guard let id = calendarBlockToShow,
              let start = scheduledItems.first(where: { $0.id == id })?.scheduledStart else { return }
        let hour = Calendar.current.component(.hour, from: start)
        withAnimation(reduceMotion ? nil : .snappy) {
            proxy.scrollTo(TimelineGeometry.hourAnchor(hour), anchor: .top)
        }
    }

    @ViewBuilder private var calendarImportButton: some View {
        if let calendarImport {
            let hasEvents = store.hasImportableCalendarEvents(calendarImport.events, among: items, on: date)
            dayActionButton(
                calendarImport.isImporting ? "Importing…" : "Import from Calendar",
                systemImage: "calendar",
                isBordered: hasEvents,
                action: { calendarImport.onImport(nil) }
            )
            .accessibilityValue(hasEvents ? "Events available to import" : "")
            .accessibilityIdentifier("calendar-import")
        }
    }

    private var dayTitle: some View {
        Text(displayedDay?.title ?? "Review plan")
            .font(.largeTitle.bold())
            .foregroundStyle(PlannerTheme.ink)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("day-title")
    }

    @ViewBuilder private var planButton: some View {
        if Self.isAIPlannerEnabled, AIPlanningService.configured != nil {
            Button("Plan my day", systemImage: "sparkles", action: onPlan)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .accessibilityIdentifier("plan-day")
        } else if let onCommand {
            dayActionButton(items.isEmpty ? "Plan my day" : "Replan", systemImage: "sparkles",
                            isBordered: items.isEmpty) {
                onCommand(!items.isEmpty)
            }
            .accessibilityIdentifier("plan-command")
        }
    }

    @ViewBuilder private func dayActionButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        isBordered: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: isBordered ? nil : 44)
                .contentShape(Rectangle())
        }

        if isBordered {
            button.buttonStyle(.bordered)
        } else {
            button
                .buttonStyle(.borderless)
                .tint(PlannerTheme.secondaryText)
        }
    }

    private static var isAIPlannerEnabled: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["DAY_PLANNER_ENABLE_AI_PLANNER"] == "1" {
            return true
        }
        #endif
        return false
    }

    private var dateLabel: some View {
        Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            .font(.callout.weight(.medium))
            .foregroundStyle(PlannerTheme.secondaryText)
            .accessibilityIdentifier("selected-date")
    }

    @ViewBuilder
    private var dailySummary: some View {
        if !isReviewing && !items.isEmpty {
            Text(displayedDay == .today
                 ? "\(items.filter(\.isCompleted).count) of \(items.count) done"
                 : "\(items.count) planned")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(PlannerTheme.mutedText)
                .accessibilityIdentifier("day-summary")
        }
    }

    private func toggleCompletion(_ item: PlannerItem, animation: Animation? = nil) {
        do {
            try withAnimation(animation) { try store.toggleCompletion(item) }
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
        }
    }

    private func reschedule(_ move: TimelineMove) -> Bool {
        do {
            try store.reschedule(move)
            return true
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
            return false
        }
    }

    private func extendFromNow(_ choice: Result<TimelineExtension, Error>) {
        do {
            let undo = try store.applyExtension(choice.get(), now: editingTime)
            let message = undo.plan.shifts.isEmpty ? "Duration restored" : "Schedule restored"
            let action = PlannerFeedback.Undo(successMessage: message) { [store, referenceDate] in
                try store.undoExtension(undo, now: referenceDate ?? .now)
            }
            onFeedback(PlannerFeedback(day: undo.plan.day, message: "Extended to \(PlannerTimeFormat.time(undo.plan.end))",
                                       systemImage: "clock", undo: action))
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
        }
    }

    private func openSuggestion(_ block: AIPlanPreviewBlock) {
        editorDestination = .suggestion(block)
    }

    private func moveSuggestion(_ block: AIPlanPreviewBlock, to start: Date) {
        do {
            try reviewSession?.editSuggestion(block.id, title: block.title, start: start,
                                              durationMinutes: block.durationMinutes, store: store, now: editingTime)
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
        }
    }

    private func clearCreationPreview() {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { showsCreationPreview = false }
    }

    private func finishEditorDismissal() {
        clearCreationPreview()
        guard let deleted = pendingDeletion else { return }
        pendingDeletion = nil
        let message = deleted.wasScheduled ? "Block deleted" : "Item deleted"
        let restoration = deleted.wasScheduled ? "Block restored" : "Item restored"
        let action = PlannerFeedback.Undo(successMessage: restoration) { [store, referenceDate] in
            try store.restoreDeletedItem(deleted, now: referenceDate ?? .now)
        }
        onFeedback(PlannerFeedback(day: deleted.day, message: message, systemImage: "trash", undo: action))
    }

    private enum EditorDestination: Identifiable {
        case edit(PlannerItem)
        case new(day: Date, start: Date)
        case suggestion(AIPlanPreviewBlock)

        var creationStart: Date? {
            guard case .new(_, let start) = self else { return nil }
            return start
        }

        var id: String {
            switch self {
            case .edit(let item): "edit-\(item.id)"
            case .new(let day, let start): "new-\(day.timeIntervalSince1970)-\(start.timeIntervalSince1970)"
            case .suggestion(let block): "suggestion-\(block.id)"
            }
        }
    }
}

private struct TimelineScrollAnchor: ViewModifier {
    let showsNowCard: Bool
    let viewportHeight: CGFloat
    let restore: (UnitPoint) -> Void

    @State private var previousLayout: Layout?

    func body(content: Content) -> some View {
        let showsNowCard = showsNowCard
        content.onGeometryChange(for: Layout.self) { geometry in
            let frame = geometry.frame(in: .named("day-scroll"))
            let contentFrame = geometry.frame(in: .named("day-content"))
            return Layout(
                frame: frame,
                showsNowCard: showsNowCard,
                isScrolled: contentFrame.minY - frame.minY > 1
            )
        } action: { layout in
            let previous = previousLayout
            previousLayout = layout
            guard let previous,
                  previous.isScrolled,
                  previous.showsNowCard != layout.showsNowCard,
                  layout.frame.height > viewportHeight else { return }

            // Match the timeline's old viewport position after the card above changes height.
            let anchorY = previous.frame.minY / (viewportHeight - layout.frame.height)
            restore(UnitPoint(x: 0.5, y: anchorY))
        }
    }

    private struct Layout: Equatable {
        let frame: CGRect
        let showsNowCard: Bool
        let isScrolled: Bool
    }
}
