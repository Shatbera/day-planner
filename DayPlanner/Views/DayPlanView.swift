import SwiftData
import SwiftUI

struct DayPlanView: View {
    let day: PlannerDay
    let date: Date
    let now: Date
    let store: PlannerStore
    let onPlan: () -> Void

    @Query private var items: [PlannerItem]
    @State private var editorDestination: EditorDestination?
    @State private var showsCreationPreview = false
    @State private var errorMessage = ""
    @State private var isShowingError = false

    init(day: PlannerDay, date: Date, now: Date, store: PlannerStore, onPlan: @escaping () -> Void = {}) {
        self.day = day
        self.date = date
        self.now = now
        self.store = store
        self.onPlan = onPlan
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
        let scheduledItems = items.filter { $0.scheduledStart != nil }.sorted {
            ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture)
        }
        let unscheduledItems = items.filter { $0.scheduledStart == nil }.sorted {
            if $0.isCompleted != $1.isCompleted { return !$0.isCompleted }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        let current = day == .today ? ScheduleValidator.currentItem(at: now, among: scheduledItems) : nil

        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        pageHeading

                        if let current {
                            NowCard(
                                item: current,
                                now: now,
                                onComplete: { toggleCompletion(current) },
                                onOpen: { editorDestination = .edit(current) }
                            )
                        }

                        DayTimelineView(
                            date: date,
                            items: scheduledItems,
                            referenceDate: day == .today ? now : nil,
                            pendingStart: showsCreationPreview ? editorDestination?.creationStart : nil,
                            onSelect: { editorDestination = .edit($0) },
                            onToggleCompletion: { toggleCompletion($0, animation: nil) },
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
                            onMove: reschedule
                        )
                        .id("timeline")
                        .modifier(
                            TimelineScrollAnchor(
                                showsNowCard: current != nil,
                                viewportHeight: viewport.size.height,
                                restore: { anchor in
                                    withAnimation(nil) {
                                        proxy.scrollTo("timeline", anchor: anchor)
                                    }
                                }
                            )
                        )

                        UnscheduledSection(
                            title: day.unscheduledTitle,
                            items: unscheduledItems,
                            onSelect: { editorDestination = .edit($0) },
                            onToggleCompletion: { toggleCompletion($0) }
                        )
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
                    .padding(.bottom, 80)
                    .coordinateSpace(name: "day-content")
                }
                .coordinateSpace(name: "day-scroll")
                .scrollDismissesKeyboard(.interactively)
                .scrollIndicators(.hidden)
                .background(PlannerTheme.background)
            }
        }
        .sheet(item: $editorDestination, onDismiss: clearCreationPreview) { destination in
            Group {
                switch destination {
                case .edit(let item):
                    ItemEditorSheet(item: item, store: store)
                case .new(let day, let start):
                    ItemEditorSheet(day: day, scheduledStart: start, store: store,
                                    onWillDismiss: clearCreationPreview)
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
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    dayTitle.fixedSize()
                    Spacer(minLength: 8)
                    planButton.fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    dayTitle
                    planButton
                }
            }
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dayTitle: some View {
        Text(day.title)
            .font(.largeTitle.bold())
            .foregroundStyle(PlannerTheme.ink)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("day-title")
    }

    @ViewBuilder private var planButton: some View {
        if AIPlanningService.configured != nil {
            Button("Plan my day", systemImage: "sparkles", action: onPlan)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .accessibilityIdentifier("plan-day")
        }
    }

    private var dateLabel: some View {
        Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            .font(.callout.weight(.medium))
            .foregroundStyle(PlannerTheme.secondaryText)
            .accessibilityIdentifier("selected-date")
    }

    @ViewBuilder
    private var dailySummary: some View {
        if !items.isEmpty {
            Text(day == .today
                 ? "\(items.filter(\.isCompleted).count) of \(items.count) done"
                 : "\(items.count) planned")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(PlannerTheme.mutedText)
                .accessibilityIdentifier("day-summary")
        }
    }

    private func toggleCompletion(_ item: PlannerItem, animation: Animation? = .snappy) {
        do {
            try withAnimation(animation) { try store.toggleCompletion(item) }
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
        }
    }

    private func reschedule(_ item: PlannerItem, to start: Date) {
        do {
            try store.reschedule(item, to: start)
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

    private enum EditorDestination: Identifiable {
        case edit(PlannerItem)
        case new(day: Date, start: Date)

        var creationStart: Date? {
            guard case .new(_, let start) = self else { return nil }
            return start
        }

        var id: String {
            switch self {
            case .edit(let item): "edit-\(item.id)"
            case .new(let day, let start): "new-\(day.timeIntervalSince1970)-\(start.timeIntervalSince1970)"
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
