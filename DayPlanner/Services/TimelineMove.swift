import Foundation

/// A drag preview contains only values. The store rebuilds it before committing any starts.
struct TimelineMove: Equatable {
    enum Destination: Equatable {
        case time(Date)
        case insertion(start: Date, index: Int)
    }

    let day: Date
    let itemID: UUID
    let destination: Destination
    let start: Date
    let index: Int
    let changes: [UUID: Date]
    private let original: [Block]

    private struct Block: Equatable {
        let id: UUID
        let start: Date
        let duration: Int
        let isFixed: Bool

        init?(_ item: PlannerItem) {
            guard let start = item.scheduledStart else { return nil }
            id = item.id
            self.start = start
            duration = item.durationMinutes
            isFixed = item.isCompleted || item.calendarImportID != nil
        }

        var length: TimeInterval { TimeInterval(duration) * 60 }
        var end: Date { start.addingTimeInterval(length) }
    }

    init?(itemID: UUID, to destination: Destination, among items: [PlannerItem], on day: Date,
          calendar: Calendar = .current) {
        var blocks = items.compactMap(Block.init).sorted { $0.start < $1.start }
        guard let source = blocks.firstIndex(where: { $0.id == itemID }),
              Set(blocks.map(\.id)).count == blocks.count else { return nil }
        original = blocks
        self.day = day
        self.itemID = itemID
        self.destination = destination
        let moving = blocks.remove(at: source)
        var changes: [UUID: Date] = [:]
        switch destination {
        case .time(let time):
            start = time
            index = blocks.prefix { $0.start < time }.count
        case .insertion(let time, let position):
            guard (0...blocks.count).contains(position) else { return nil }
            start = time
            index = moving.isFixed ? blocks.prefix { $0.start < time }.count : position
            guard !moving.isFixed else { break }

            // Keep the dragged block on the snapped time and make room on both sides.
            // Existing gaps absorb the shift and fixed blocks prevent displacement.
            var cursor = start.addingTimeInterval(moving.length)
            for block in blocks[index...] {
                guard block.start < cursor else { break }
                guard !block.isFixed else { return nil }
                changes[block.id] = cursor
                cursor = cursor.addingTimeInterval(block.length)
            }
            cursor = start
            for block in blocks[..<index].reversed() {
                guard block.end > cursor else { break }
                guard !block.isFixed else { return nil }
                cursor = cursor.addingTimeInterval(-block.length)
                changes[block.id] = cursor
            }
        }

        if start != moving.start { changes[moving.id] = start }
        blocks.insert(moving, at: index)
        var previousEnd: Date?
        for block in blocks {
            let time = changes[block.id] ?? block.start
            if let previousEnd, time < previousEnd { return nil }
            guard (try? ScheduleValidator.validate(start: time, durationMinutes: block.duration,
                                                   on: day, calendar: calendar)) != nil else { return nil }
            previousEnd = time.addingTimeInterval(block.length)
        }
        self.changes = changes
    }
}
