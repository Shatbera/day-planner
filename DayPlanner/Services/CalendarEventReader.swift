import EventKit
import Foundation

struct CalendarImportEvent: Sendable {
    let id: String
    let slot: CalendarImportSlot
}

struct CalendarImportSlot: Equatable, Sendable {
    let title: String
    let start: Date
    let end: Date

    func overlaps(start otherStart: Date, end otherEnd: Date) -> Bool {
        start < otherEnd && otherStart < end
    }
}

struct CalendarImportResult {
    struct Conflict: Identifiable {
        let id: String
        let event: CalendarImportSlot
        let overlaps: [CalendarImportSlot]
    }

    var importedCount = 0
    var alreadyImportedCount = 0
    var conflicts: [Conflict] = []
    var undo: PlannerStore.CalendarImportUndo?
}

enum CalendarImportError: LocalizedError {
    case accessDenied
    case accessRestricted
    case calendarUnavailable

    var errorDescription: String? {
        switch self {
        case .accessDenied: "Allow full Calendar access in Settings to import events."
        case .accessRestricted: "Calendar access is restricted on this device."
        case .calendarUnavailable: "Your calendars couldn’t be read. Try again."
        }
    }
}

@MainActor
final class CalendarEventReader {
    private lazy var store = EKEventStore()

    var changes: NotificationCenter.Notifications {
        NotificationCenter.default.notifications(named: .EKEventStoreChanged)
    }

    func eventsIfAuthorized(on day: Date, calendar: Calendar) -> [CalendarImportEvent] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
        return events(in: interval, calendar: calendar)
    }

    func events(on day: Date, calendar: Calendar) async throws -> [CalendarImportEvent] {
        try Task.checkCancellation()
        guard let interval = calendar.dateInterval(of: .day, for: day) else {
            throw CalendarImportError.calendarUnavailable
        }

        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            break
        case .notDetermined, .writeOnly:
            let granted: Bool
            do {
                granted = try await store.requestFullAccessToEvents()
            } catch {
                throw CalendarImportError.calendarUnavailable
            }
            guard granted else { throw CalendarImportError.accessDenied }
        case .denied:
            throw CalendarImportError.accessDenied
        case .restricted:
            throw CalendarImportError.accessRestricted
        @unknown default:
            throw CalendarImportError.calendarUnavailable
        }
        try Task.checkCancellation()
        return events(in: interval, calendar: calendar)
    }

    private func events(in interval: DateInterval, calendar: Calendar) -> [CalendarImportEvent] {
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard !event.isAllDay, event.status != .canceled, event.availability != .free,
                  event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true,
                  let start = event.startDate, let end = event.endDate,
                  start >= interval.start, end <= interval.end, end > start,
                  calendar.dateInterval(of: .minute, for: start)?.start == start,
                  calendar.dateInterval(of: .minute, for: end)?.start == end else { return nil }

            let calendarID = event.calendar.calendarIdentifier
            let itemID = event.calendarItemExternalIdentifier ?? event.calendarItemIdentifier
            // The server identifier is shared by the occurrences of a recurring event.
            let occurrence = (event.hasRecurrenceRules || event.isDetached)
                ? (event.occurrenceDate ?? start).timeIntervalSinceReferenceDate.description : ""
            let id = "\(calendarID.count):\(calendarID)\(itemID.count):\(itemID)\(occurrence)"
            let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return CalendarImportEvent(id: id, slot: CalendarImportSlot(
                title: title.isEmpty ? "Untitled event" : title, start: start, end: end
            ))
        }
    }
}
