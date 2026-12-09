import SwiftUI

struct DayTimelineView: View {
    let date: Date
    let items: [PlannerItem]
    let referenceDate: Date?
    let pendingStart: Date? // Retain the preview while its creation sheet is presented.
    let onSelect: (PlannerItem) -> Void
    let onToggleCompletion: (PlannerItem) -> Void
    let onJumpToNow: () -> Void
    let onCreate: (Date) -> Void
    let onMove: (PlannerItem, Date) -> Void
    var suggestions: [AIPlanPreviewBlock] = []
    var isReadOnly = false
    var onEditSuggestion: (AIPlanPreviewBlock) -> Void = { _ in }
    var onMoveSuggestion: (AIPlanPreviewBlock, Date) -> Void = { _, _ in }
    var calendarConflictCount = 0
    var onOpenCalendarConflicts: () -> Void = {}

    @State private var previewStart: Date?
    @State private var movePreview: MovePreview?
    @State private var rejectedMove = false
    @ScaledMetric(relativeTo: .body) private var hourHeight: CGFloat = 82
    @ScaledMetric(relativeTo: .caption) private var labelWidth: CGFloat = 48
    private let topInset: CGFloat = 8

    var body: some View {
        let geometry = TimelineGeometry(items: items,
                                        additionalIntervals: suggestions.compactMap(\.interval),
                                        referenceDate: referenceDate, hourHeight: hourHeight)

        VStack(alignment: .leading, spacing: 12) {
            heading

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

                    ForEach(items) { item in
                        if let start = item.scheduledStart {
                            savedBlock(item, start: start, geometry: geometry)
                                .frame(width: canvasWidth, height: geometry.height(for: item.durationMinutes) - 2)
                                .offset(x: labelWidth + 8, y: geometry.yPosition(for: start) + topInset + 1)
                                .zIndex(2)
                        }
                    }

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
                        if let item = items.first(where: { $0.id == movePreview.itemID }) {
                            movingBlock(preview: movePreview, duration: item.durationMinutes,
                                        geometry: geometry, width: canvasWidth) {
                                TimelineItemView(item: item, displayedStart: movePreview.start,
                                                 onSelect: {}, onToggleCompletion: {})
                            }.zIndex(5)
                        } else if let block = suggestions.first(where: { $0.id == movePreview.itemID }) {
                            movingBlock(preview: movePreview, duration: block.durationMinutes,
                                        geometry: geometry, width: canvasWidth) {
                                TimelineSuggestionView(block: block, displayedStart: movePreview.start)
                            }.zIndex(5)
                        }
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
        .sensoryFeedback(.impact(weight: .light), trigger: previewStart) { old, new in
            old == nil && new != nil
        }
        .sensoryFeedback(.error, trigger: rejectedMove)
        .onChange(of: isReadOnly) {
            movePreview = nil
            previewStart = nil
        }
        .onDisappear {
            movePreview = nil
            previewStart = nil
        }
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

    @ViewBuilder
    private func savedBlock(_ item: PlannerItem, start: Date, geometry: TimelineGeometry) -> some View {
        let block = TimelineItemView(
            item: item, onSelect: { onSelect(item) }, onToggleCompletion: { onToggleCompletion(item) },
            isReadOnly: isReadOnly
        )
        if isReadOnly {
            block
        } else {
            draggable(id: item.id, start: start, duration: item.durationMinutes, geometry: geometry,
                      onDrop: { onMove(item, $0) }) {
                block
            }
        }
    }

    private func suggestedBlock(_ block: AIPlanPreviewBlock, start: Date, geometry: TimelineGeometry) -> some View {
        draggable(id: block.id, start: start, duration: block.durationMinutes, geometry: geometry,
                  protectPast: true, onDrop: { onMoveSuggestion(block, $0) }) {
            TimelineSuggestionView(block: block, onSelect: { onEditSuggestion(block) })
        }
    }

    private func draggable<Content: View>(id: UUID, start: Date, duration: Int, geometry: TimelineGeometry,
                                          protectPast: Bool = false, onDrop: @escaping (Date) -> Void,
                                          @ViewBuilder content: @escaping () -> Content) -> some View {
        TimelineBlockDragArea(
            canvasBottom: geometry.totalHeight - geometry.yPosition(for: start),
            onChanged: { updateMove(id: id, original: start, duration: duration, translation: $0,
                                    geometry: geometry, protectPast: protectPast) },
            onEnded: { translation in
                updateMove(id: id, original: start, duration: duration, translation: translation,
                           geometry: geometry, protectPast: protectPast)
                let preview = movePreview
                movePreview = nil
                guard let preview, preview.isValid, let target = preview.start else {
                    rejectedMove.toggle()
                    return
                }
                if target != start { onDrop(target) }
            }, onCancelled: { movePreview = nil }
        ) {
            content().opacity(movePreview?.itemID == id ? 0.2 : 1)
        }
    }

    private func movingBlock<Content: View>(preview: MovePreview, duration: Int, geometry: TimelineGeometry,
                                           width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: width, height: geometry.height(for: duration) - 2)
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(preview.isValid ? PlannerTheme.accent : .red, lineWidth: 2)
            }
            .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 5) {
                    if !preview.isValid { Image(systemName: "exclamationmark.circle.fill") }
                    Text(preview.start.map { PlannerTimeFormat.time($0) } ?? "Unavailable time")
                    if !preview.isValid, preview.start != nil { Text("· Unavailable") }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(preview.isValid ? PlannerTheme.accent : .red)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(PlannerTheme.surface, in: Capsule())
                .offset(y: -27)
            }
            .offset(x: labelWidth + 8, y: preview.y + topInset + 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func updateMove(id: UUID, original: Date, duration: Int, translation: CGFloat,
                            geometry: TimelineGeometry, protectPast: Bool) {
        let start = geometry.movedStart(from: original, by: translation, durationMinutes: duration, on: date)
        let isValid = start.map { canPlace(at: $0, duration: duration, excluding: id, protectPast: protectPast) } ?? false
        let y = start.map(geometry.yPosition) ?? min(
            max(0, geometry.totalHeight - geometry.height(for: duration)),
            max(0, geometry.yPosition(for: original) + translation)
        )
        let preview = MovePreview(itemID: id, start: start, y: y, isValid: isValid)
        if movePreview != preview { movePreview = preview }
    }

    private func canPlace(at start: Date, duration: Int, excluding id: UUID, protectPast: Bool) -> Bool {
        if protectPast, let referenceDate, start < referenceDate { return false }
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
        let start: Date?
        let y: CGFloat
        let isValid: Bool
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
                HStack(alignment: .top, spacing: 8) {
                    Text(PlannerTimeFormat.hour(hour))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(PlannerTheme.mutedText)
                        .frame(width: labelWidth, alignment: .trailing)
                        .offset(y: -7)

                    Rectangle()
                        .fill(PlannerTheme.separator.opacity(0.65))
                        .frame(height: 1)
                }
                .frame(height: geometry.hourHeight, alignment: .top)
                .id(TimelineGeometry.hourAnchor(hour))
            }
        }
        .padding(.top, topInset)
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

