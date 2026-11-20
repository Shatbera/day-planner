import Foundation

// A proposal is a value, never a SwiftData model. Dismissing it cannot change a plan.
struct AIPlanDraft: Decodable, Sendable {
    var summary: String
    var items: [AIPlanItem]
}

struct AIPlanItem: Decodable, Identifiable, Sendable {
    let id = UUID()
    var title: String
    var startMinute: Int?
    var durationMinutes: Int
    var durationIsEstimate: Bool
    var note: String

    enum CodingKeys: String, CodingKey {
        case title, startMinute, durationMinutes, durationIsEstimate, note
    }

    func editorDraft(on day: Date, now: Date = .now, calendar: Calendar = .current) throws -> PlannerItemDraft {
        let start = try startMinute.map { try AIPlanRules.startDate(minute: $0, on: day, calendar: calendar) }
        var draft = PlannerItemDraft(day: day, scheduledStart: start, now: now, calendar: calendar)
        draft.title = title
        draft.durationMinutes = durationMinutes
        return draft
    }
}

struct AIPlanningContext: Encodable, Sendable {
    let day: String
    let currentDay: String
    let timeZone: String
    let earliestStartMinute: Int
    let prompt: String
    let existingItems: [ExistingItem]

    struct ExistingItem: Encodable, Sendable, Identifiable {
        let id: UUID
        let title: String
        let startMinute: Int?
        let durationMinutes: Int
        let isCompleted: Bool
    }

    @MainActor
    init(day: Date, prompt: String, existing: [PlannerItem], now: Date, calendar: Calendar = .current) throws {
        try AIPlanRules.validateDay(day, now: now, calendar: calendar)
        self.day = Self.dayString(day, calendar: calendar)
        currentDay = Self.dayString(now, calendar: calendar)
        timeZone = calendar.timeZone.identifier
        let nextSlot = ScheduleValidator.roundedUpToQuarterHour(now, calendar: calendar)
        earliestStartMinute = calendar.isDate(day, inSameDayAs: now)
            ? (calendar.isDate(nextSlot, inSameDayAs: now) ? Self.minute(nextSlot, calendar: calendar) : 1440)
            : 0
        self.prompt = prompt
        existingItems = existing.map {
            ExistingItem(id: $0.id, title: $0.title,
                         startMinute: $0.scheduledStart.map { Self.minute($0, calendar: calendar) },
                         durationMinutes: $0.durationMinutes, isCompleted: $0.isCompleted)
        }
    }

    static func minute(_ date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    static func dayString(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

enum AIPlanRules {
    static let maximumItems = 24

    static func validateDay(_ day: Date, now: Date, calendar: Calendar) throws {
        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              calendar.isDate(day, inSameDayAs: today) || calendar.isDate(day, inSameDayAs: tomorrow)
        else { throw AIPlanningError.dayExpired }
    }

    static func startDate(minute: Int, on day: Date, calendar: Calendar) throws -> Date {
        guard (0..<1440).contains(minute),
              let start = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                                        of: day, matchingPolicy: .strict, repeatedTimePolicy: .first),
              calendar.isDate(start, inSameDayAs: day),
              AIPlanningContext.minute(start, calendar: calendar) == minute
        else { throw PlannerError.invalidTime }
        return start
    }
}

enum AIPlanningError: LocalizedError {
    case unavailable, invalidProposal, dayExpired, pastTime, emptyProposal
    case server(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Planning is unavailable right now. Your existing plan is unchanged. Try again shortly."
        case .invalidProposal: "This proposal couldn’t be used. Try describing your day again."
        case .dayExpired: "This day has passed. Close this sheet and choose Today or Tomorrow again."
        case .pastTime: "A proposed start time has passed. Edit it or generate a fresh proposal."
        case .emptyProposal: "Add at least one item before applying the plan."
        case .server(let message): message
        }
    }
}
