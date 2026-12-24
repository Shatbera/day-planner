import CryptoKit
import Foundation

struct CalendarSuggestion: Equatable {
    let day: Date
    let eventIDs: Set<String>
    let isUpdate: Bool
}

struct CalendarImportRequest: Equatable {
    let day: Date
    var eventIDs: Set<String>?

    func selectedEvents(from events: [CalendarImportEvent]) -> [CalendarImportEvent] {
        guard let eventIDs else { return events }
        return events.filter { eventIDs.contains($0.id) }
    }
}

extension PlannerStore {
    private static let suggestionKey = "CalendarSuggestion.shown"

    private func shownCalendarIDs(on day: Date, defaults: UserDefaults) -> Set<Data> {
        guard let history = defaults.dictionary(forKey: Self.suggestionKey),
              history["day"] as? Date == day,
              let ids = history["ids"] as? [Data] else { return [] }
        return Set(ids)
    }

    private func fingerprint(_ id: String) -> Data {
        Data(SHA256.hash(data: Data(id.utf8)))
    }

    func calendarSuggestion(
        for events: [CalendarImportEvent], among items: [PlannerItem], on day: Date,
        current: CalendarSuggestion?, defaults: UserDefaults = .standard
    ) -> CalendarSuggestion? {
        guard !events.isEmpty else { return nil }
        let shown = shownCalendarIDs(on: day, defaults: defaults)
        let imported = Set(items.compactMap(\.calendarImportID))
        let visible = current?.day == day ? current?.eventIDs ?? [] : []
        let candidates = events.filter { event in
            !imported.contains(event.id) && (visible.contains(event.id) || !shown.contains(fingerprint(event.id)))
        }
        guard hasImportableCalendarEvents(candidates, among: items, on: day) else { return nil }
        let ids = Set(candidates.map(\.id))
        let isUpdate = ids.isDisjoint(with: visible) ? !shown.isEmpty : current?.isUpdate == true
        return CalendarSuggestion(day: day, eventIDs: ids, isUpdate: isUpdate)
    }

    func recordCalendarSuggestion(_ suggestion: CalendarSuggestion, defaults: UserDefaults = .standard) {
        var shown = shownCalendarIDs(on: suggestion.day, defaults: defaults)
        shown.formUnion(suggestion.eventIDs.map(fingerprint))
        defaults.set(["day": suggestion.day, "ids": Array(shown)], forKey: Self.suggestionKey)
    }
}
