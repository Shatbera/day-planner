import SwiftUI

struct DayTimelineView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let date: Date
    let items: [PlannerItem]
    let referenceDate: Date?
    let pendingStart: Date? // Retain the preview while its creation sheet is presented.
    let onSelect: (PlannerItem) -> Void
    let onToggleCompletion: (PlannerItem) -> Void
    let onJumpToNow: () -> Void
    let onCreate: (Date) -> Void
    let onMove: (TimelineMove) -> Bool
    var suggestions: [AIPlanPreviewBlock] = []
    var isReadOnly = false
    var onEditSuggestion: (AIPlanPreviewBlock) -> Void = { _ in }
    var onMoveSuggestion: (AIPlanPreviewBlock, Date) -> Void = { _, _ in }
    var calendarConflictCount = 0
    var onOpenCalendarConflicts: () -> Void = {}

    @State private var previewStart: Date?
    @State private var movePreview: MovePreview?
    @State private var draggedY: CGFloat = 0
    @State private var committedStarts: [UUID: Date] = [:]
    @State private var rejectedDrag = false
    @ScaledMetric(relativeTo: .body) private var hourHeight: CGFloat = 82
    @ScaledMetric(relativeTo: .caption) private var labelWidth: CGFloat = 48
    private let topInset: CGFloat = 8

    private var geometry: TimelineGeometry {
        TimelineGeometry(items: items, additionalIntervals: suggestions.compactMap(\.interval), referenceDate: referenceDate,
                                hourHeight: hourHeight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading

            timeline(geometry)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: previewStart) { old, new in
            old == nil && new != nil
        }
        .sensoryFeedback(.error, trigger: rejectedDrag)
        .sensoryFeedback(.selection, trigger: movePreview?.move?.index) { (old: Int?, new: Int?) in
            old != nil && new != nil && old != new
        }
        .onChange(of: isReadOnly) { resetPreviews() }
        .onChange(of: date) { resetPreviews() }
        .onChange(of: items.map(\.scheduledStart)) { committedStarts = [:] }
        .onDisappear(perform: resetPreviews)
    }

    private func timeline(_ geometry: TimelineGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            hourGrid(geometry)
                .allowsHitTesting(false)

            GeometryReader { proxy in
                let canvasWidth = max(0, proxy.size.width - labelWidth - 8)

                if !isReadOnly {
                    TimelineLongPressArea(
                        onChanged: { point in
                            previewStart = point.flatMap { proposedStart(at: $0, geometry: geometry) }
                        },
                        onEnded: { point in
                            if let start = proposedStart(at: point, geometry: geometry) {
                                onCreate(start)
                            }
                        }
                    )
                    .frame(width: canvasWidth, height: geometry.totalHeight)
                    .offset(x: labelWidth + 8, y: topInset)
                    .accessibilityHidden(true)
                }

                savedBlocks(geometry: geometry, width: canvasWidth)

                ForEach(suggestions) { block in
                    if let start = block.start {
                        suggestedBlock(block, start: start, geometry: geometry)
                            .frame(width: canvasWidth, height: geometry.height(for: block.durationMinutes) - 2)
                            .offset(x: labelWidth + 8, y: geometry.yPosition(for: start) + topInset + 1)
                            .zIndex(1)
                    }
                }

                if !isReadOnly, let previewStart = previewStart ?? pendingStart {
                    selectionPreview(start: previewStart, geometry: geometry, width: canvasWidth)
                        .transition(.identity)
                        .zIndex(3)
                }

                if let movePreview {
                    movingBlock(movePreview, geometry: geometry, width: canvasWidth)
                        .zIndex(5)
                }

                if let referenceDate, geometry.contains(referenceDate) {
                    currentTimeLine(width: proxy.size.width - labelWidth - 4)
                        .offset(x: labelWidth + 4, y: geometry.yPosition(for: referenceDate))
                        .allowsHitTesting(false)
                        .zIndex(4)
                }
            }
        }
        .frame(height: geometry.totalHeight + topInset * 2)
    }

    private func resetPreviews() {
        movePreview = nil
        previewStart = nil
        committedStarts = [:]
    }

    private var heading: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                timelineTitle.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                calendarConflictButton.fixedSize(horizontal: true, vertical: false)
                nowButton.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    timelineTitle
                    Spacer(minLength: 0)
                    nowButton
                }
                calendarConflictButton
            }
        }
    }

    private var timelineTitle: some View {
        HStack(spacing: 8) {
            Text("Timeline")
                .font(.title3.weight(.bold))
                .foregroundStyle(PlannerTheme.ink)

            if !isReadOnly {
                ItemCountBadge(count: items.count)
                    .accessibilityIdentifier("timeline-count")
            }
        }
    }

    @ViewBuilder private var nowButton: some View {
        if referenceDate != nil && !isReadOnly {
            Button("Now", systemImage: "arrow.down.to.line", action: onJumpToNow)
                .font(.subheadline)
        }
    }

    @ViewBuilder private var calendarConflictButton: some View {
        if calendarConflictCount > 0 && !isReadOnly {
            CalendarImportConflictButton(count: calendarConflictCount, onOpen: onOpenCalendarConflicts)
        }
    }

    private func savedBlocks(geometry: TimelineGeometry, width: CGFloat) -> some View {
        ForEach(items) { item in
            if let start = item.scheduledStart {
                // The active gesture host stays at its original position until release.
                let shifted: Date? = movePreview?.itemID == item.id
                    ? nil : movePreview?.move?.changes[item.id] ?? committedStarts[item.id]
                savedBlock(item, start: start, displayedStart: shifted, geometry: geometry)
                    .frame(width: width, height: max(1, geometry.height(for: item.durationMinutes) - 2))
                    .offset(x: labelWidth + 8, y: geometry.yPosition(for: shifted ?? start) + topInset + 1)
                    .zIndex(2)
            }
        }
    }

    @ViewBuilder
    private func savedBlock(_ item: PlannerItem, start: Date, displayedStart: Date?,
                            geometry: TimelineGeometry) -> some View {
        let block = TimelineItemView(
            item: item, displayedStart: displayedStart,
            onSelect: { onSelect(item) },
            onToggleCompletion: { onToggleCompletion(item) },
            isReadOnly: isReadOnly
        )
        if isReadOnly {
            block
        } else {
            draggable(id: item.id, start: start, duration: item.durationMinutes, geometry: geometry) {
                block
            }
        }
    }

    private func suggestedBlock(_ block: AIPlanPreviewBlock, start: Date, geometry: TimelineGeometry) -> some View {
        draggable(id: block.id, start: start, duration: block.durationMinutes, geometry: geometry,
                  dropSuggestion: { onMoveSuggestion(block, $0) }) {
            TimelineSuggestionView(block: block, onSelect: { onEditSuggestion(block) })
        }
    }

    private func draggable<Content: View>(id: UUID, start: Date, duration: Int, geometry: TimelineGeometry,
                                          dropSuggestion: ((Date) -> Void)? = nil,
                                          @ViewBuilder content: @escaping () -> Content) -> some View {
        TimelineBlockDragArea(
            canvasBottom: geometry.totalHeight - geometry.yPosition(for: start),
            onChanged: { drag in
                updateMove(id: id, original: start, duration: duration, drag: drag,
                           geometry: geometry, isSuggestion: dropSuggestion != nil)
            },
            onEnded: { drag in
                guard movePreview?.itemID == id else { return }
                updateMove(id: id, original: start, duration: duration, drag: drag,
                           geometry: geometry, isSuggestion: dropSuggestion != nil)
                let preview = movePreview
                movePreview = nil
                guard let preview, preview.isValid else {
                    rejectedDrag.toggle()
                    return
                }
                if let move = preview.move, !move.changes.isEmpty {
                    if onMove(move) {
                        // Keep the drop visible while the query receives the saved starts.
                        committedStarts = move.changes
                    }
                } else if preview.start != start {
                    dropSuggestion?(preview.start)
                }
            }, onCancelled: {
                if movePreview?.itemID == id { withAnimation(moveAnimation) { movePreview = nil } }
            }
        ) {
            content().opacity(movePreview?.itemID == id ? 0 : 1)
        }
    }

    @ViewBuilder
    private func movingBlock(_ preview: MovePreview, geometry: TimelineGeometry, width: CGFloat) -> some View {
        let style: TimelineDragStyle = preview.isValid ? .available : .unavailable
        if let item = items.first(where: { $0.id == preview.itemID }) {
            DraggedBlock(
                y: $draggedY, destination: preview.isValid ? preview.start : nil,
                geometry: geometry, width: width, height: geometry.height(for: item.durationMinutes) - 2
            ) {
                TimelineItemView(item: item, displayedStart: preview.start, onSelect: {}, onToggleCompletion: {},
                                 dragStyle: style)
            }
            .offset(x: labelWidth + 8, y: topInset + 1)
            .transition(.identity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else if let block = suggestions.first(where: { $0.id == preview.itemID }) {
            positionedBlock(preview: preview, duration: block.durationMinutes, geometry: geometry, width: width) {
                TimelineSuggestionView(block: block, displayedStart: preview.start, dragStyle: style)
            }
        }
    }

    private var moveAnimation: Animation? {
        reduceMotion ? nil : .interactiveSpring(response: 0.28, dampingFraction: 0.95)
    }

    private struct DraggedBlock<Content: View>: View {
        @Binding var y: CGFloat
        let destination: Date?
        let geometry: TimelineGeometry
        let width: CGFloat
        let height: CGFloat
        @ViewBuilder var content: () -> Content

        var body: some View {
            let cardY = y
            ZStack(alignment: .topLeading) {
                if let destination, let landingY = geometry.landingY(for: destination, near: cardY) {
                    RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(PlannerTheme.accent.opacity(0.55),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .frame(width: width, height: height)
                        .offset(y: landingY)
                }

                content()
                    .frame(width: width, height: height)
                    .offset(y: cardY)
            }
            .transaction { $0.animation = nil }
        }
    }

    private func positionedBlock<Content: View>(preview: MovePreview, duration: Int, geometry: TimelineGeometry,
                                               width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: width, height: geometry.height(for: duration) - 2)
            .modifier(DragCardOffset(y: geometry.yPosition(for: preview.start) + topInset + 1))
            .offset(x: labelWidth + 8)
            .transition(.identity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private nonisolated struct DragCardOffset: ViewModifier, Animatable {
        var y: CGFloat

        var animatableData: CGFloat {
            get { y }
            set { y = newValue }
        }

        func body(content: Content) -> some View {
            // Apply the interpolated position to the whole card on each frame.
            content.offset(y: y).transaction { $0.animation = nil }
        }
    }

    private func updateMove(id: UUID, original: Date, duration: Int, drag: TimelineDrag,
                            geometry: TimelineGeometry, isSuggestion: Bool) {
        let freeStart = geometry.movedStart(from: original, by: drag.translation, durationMinutes: duration, on: date)
        let previous = movePreview?.itemID == id ? movePreview : nil
        let move: TimelineMove?
        let isValid: Bool
        if isSuggestion {
            move = nil
            isValid = freeStart.map { canPlaceSuggestion(at: $0, duration: duration, excluding: id) } ?? false
        } else {
            let cardY = geometry.draggedY(from: original, by: drag.translation, durationMinutes: duration)
            draggedY = cardY
            let destination = geometry.dragDestination(for: drag, from: original, excluding: id,
                                                       among: items, snappedStart: freeStart,
                                                       previousIndex: previous?.move?.index)
            if let last = previous?.move, last.destination == destination, last.day == date {
                move = last
            } else {
                move = destination.flatMap { TimelineMove(itemID: id, to: $0, among: items, on: date) }
            }
            isValid = move.flatMap { geometry.landingY(for: $0.start, near: cardY) } != nil
        }
        let proposedStart = isSuggestion ? freeStart : move?.start
        // Keep the last valid layout readable while the pointer is over an invalid destination.
        let start = (isValid ? proposedStart : previous?.start) ?? original
        let preview = MovePreview(itemID: id, start: start, isValid: isValid, move: isValid ? move : previous?.move)
        guard movePreview != preview else { return }
        let positionsChanged = previous?.start != preview.start || previous?.move?.changes != preview.move?.changes
        withAnimation(previous != nil && positionsChanged ? moveAnimation : nil) {
            movePreview = preview
        }
    }

    private func canPlaceSuggestion(at start: Date, duration: Int, excluding id: UUID) -> Bool {
        if let referenceDate, start < referenceDate { return false }
        guard (try? ScheduleValidator.validatePlacement(start: start, durationMinutes: duration, on: date,
                                                         excluding: id, among: items)) != nil,
              let end = Calendar.current.date(byAdding: .minute, value: duration, to: start) else { return false }
        return !suggestions.contains { block in
            guard block.id != id, let interval = block.interval else { return false }
            return interval.start < end && start < interval.end
        }
    }

    private struct MovePreview: Equatable {
        let itemID: UUID
        let start: Date
        let isValid: Bool
        let move: TimelineMove?
    }

    private func selectionPreview(start: Date, geometry: TimelineGeometry, width: CGFloat) -> some View {
        let y = geometry.yPosition(for: start)
        return HStack(spacing: 6) {
            Image(systemName: "plus")
            Text(PlannerTimeFormat.time(start))
            Spacer(minLength: 0)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(PlannerTheme.accent)
        .padding(.horizontal, 10)
        .frame(width: width, height: min(geometry.height(for: 30), geometry.totalHeight - y) - 2)
        .background(PlannerTheme.blockFill.opacity(0.7), in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(PlannerTheme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .offset(x: labelWidth + 8, y: y + topInset + 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func proposedStart(at point: CGPoint, geometry: TimelineGeometry) -> Date? {
        guard let start = geometry.snappedStart(at: point.y, on: date) else { return nil }
        let isOccupied = items.contains { item in
            guard let existingStart = item.scheduledStart, let end = item.scheduledEnd else { return false }
            return existingStart <= start && start < end
        }
        return isOccupied ? nil : start
    }

    private func hourGrid(_ geometry: TimelineGeometry) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(geometry.hours), id: \.self) { hour in
                hourMarker(hour)
                    .frame(height: geometry.hourHeight, alignment: .top)
                    .id(TimelineGeometry.hourAnchor(hour))
            }
            if geometry.endHour == 24 {
                hourMarker(geometry.endHour)
            }
        }
        .padding(.top, topInset)
    }

    private func hourMarker(_ hour: Int) -> some View {
        HStack(spacing: 8) {
            Text(PlannerTimeFormat.hour(hour))
                .font(.caption.weight(.medium))
                .foregroundStyle(PlannerTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: labelWidth, alignment: .trailing)

            Rectangle()
                .fill(PlannerTheme.separator.opacity(0.65))
                .frame(height: 1)
        }
        .frame(height: 1)
    }

    private func currentTimeLine(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Circle()
                .fill(PlannerTheme.currentTime)
                .frame(width: 9, height: 9)
            Rectangle()
                .fill(PlannerTheme.currentTime)
                .frame(width: max(0, width - 9), height: 1.5)
        }
        .offset(x: -4.5, y: topInset - 4.5)
        .accessibilityHidden(true)
    }
}

