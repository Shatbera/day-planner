import Foundation

// A proposal is a value, never a SwiftData model. Dismissing it cannot change a plan.
struct AIPlanDraft: Codable, Sendable {
    enum Outcome: String, Codable, Sendable {
        case draft, question
        case noChange = "no_change"
    }

    var summary: String
    var items: [AIPlanItem]
    var updates: [AIPlanUpdate]
    var removals: [UUID]
    var carryForwardItemIDs: Set<UUID>
    var calendarEditItemIDs: Set<UUID>
    let outcome: Outcome?

    var changeCount: Int { items.count + updates.count + removals.count }
    var revisedIDs: Set<UUID> { Set(updates.map(\.id) + removals) }

    init(summary: String, items: [AIPlanItem], updates: [AIPlanUpdate] = [], removals: [UUID] = [],
         carryForwardItemIDs: Set<UUID> = [], calendarEditItemIDs: Set<UUID> = [], outcome: Outcome? = nil) {
        self.summary = summary
        self.items = items
        self.updates = updates
        self.removals = removals
        self.carryForwardItemIDs = carryForwardItemIDs
        self.calendarEditItemIDs = calendarEditItemIDs
        self.outcome = outcome
    }

    private enum CodingKeys: String, CodingKey { case summary, items, updates, removals, carryForwardItemIDs, calendarEditItemIDs, outcome }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        summary = try container.decode(String.self, forKey: .summary)
        items = try container.decode([AIPlanItem].self, forKey: .items)
        carryForwardItemIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .carryForwardItemIDs) ?? []
        calendarEditItemIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .calendarEditItemIDs) ?? []
        outcome = try container.decodeIfPresent(Outcome.self, forKey: .outcome)
        // The earlier backend returns additions only.
        if container.contains(.updates) || container.contains(.removals) {
            updates = try container.decode([AIPlanUpdate].self, forKey: .updates)
            removals = try container.decode([UUID].self, forKey: .removals)
        } else {
            updates = []
            removals = []
        }
    }
}

struct AIPlanUpdate: Codable, Sendable {
    let id: UUID
    let startMinute: Int?
    let durationMinutes: Int
    let title: String?

    private enum CodingKeys: String, CodingKey { case id, startMinute, durationMinutes, title }

    init(id: UUID, startMinute: Int?, durationMinutes: Int, title: String? = nil) {
        self.id = id
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.title = title
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        guard container.contains(.startMinute) else {
            throw DecodingError.keyNotFound(CodingKeys.startMinute,
                .init(codingPath: container.codingPath, debugDescription: "An update needs a final start or null."))
        }
        startMinute = try container.decodeIfPresent(Int.self, forKey: .startMinute)
        durationMinutes = try container.decode(Int.self, forKey: .durationMinutes)
        title = try container.decodeIfPresent(String.self, forKey: .title)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(startMinute, forKey: .startMinute)
        try container.encode(durationMinutes, forKey: .durationMinutes)
        try container.encodeIfPresent(title, forKey: .title)
    }

    func start(on day: Date, originalStart: Date?, calendar: Calendar) throws -> Date? {
        guard let startMinute else { return nil }
        if let originalStart, AIPlanningContext.minute(originalStart, calendar: calendar) == startMinute {
            return originalStart
        }
        return try AIPlanRules.startDate(minute: startMinute, on: day, calendar: calendar)
    }
}

// Local only. A revision can apply only to the saved version supplied when generation began.
struct AIPlanOriginal: Equatable, Sendable {
    let id: UUID
    let title: String
    let start: Date?
    let durationMinutes: Int
    let isCompleted: Bool
    let updatedAt: Date

    @MainActor
    init(_ item: PlannerItem) {
        id = item.id
        title = item.title
        start = item.scheduledStart
        durationMinutes = item.durationMinutes
        isCompleted = item.isCompleted
        updatedAt = item.updatedAt
    }
}

struct AIPlanPreviewBlock: Identifiable, Sendable {
    enum Change: Sendable {
        case addition
        case update(AIPlanOriginal)
        case removal
    }

    let id: UUID
    let title: String
    let start: Date?
    let durationMinutes: Int
    let change: Change

    var isRemoval: Bool {
        if case .removal = change { return true }
        return false
    }

    var interval: DateInterval? {
        guard let start, let end = Calendar.current.date(byAdding: .minute, value: durationMinutes, to: start) else {
            return nil
        }
        return DateInterval(start: start, end: end)
    }
}

struct AIPlanItem: Codable, Identifiable, Sendable {
    let id: UUID
    var title: String
    var startMinute: Int?
    var durationMinutes: Int
    var durationIsEstimate: Bool
    var note: String

    enum CodingKeys: String, CodingKey {
        case id, title, startMinute, durationMinutes, durationIsEstimate, note
    }

    init(title: String, startMinute: Int?, durationMinutes: Int, durationIsEstimate: Bool, note: String) {
        id = UUID()
        self.title = title
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.durationIsEstimate = durationIsEstimate
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decode(String.self, forKey: .title)
        startMinute = try container.decodeIfPresent(Int.self, forKey: .startMinute)
        durationMinutes = try container.decode(Int.self, forKey: .durationMinutes)
        durationIsEstimate = try container.decode(Bool.self, forKey: .durationIsEstimate)
        note = try container.decode(String.self, forKey: .note)
    }
}

struct AIPlanningContext: Encodable, Sendable {
    let day: String
    let currentDay: String
    let timeZone: String
    let earliestStartMinute: Int
    let prompt: String
    let existingItems: [ExistingItem]
    let referenceDay: ReferenceDay?
    let clarifications: [Clarification]
    let adjustment: Adjustment?
    let allowsRevisions = true
    let checksIntent = true

    struct Clarification: Encodable, Sendable {
        let question: String
        let answer: String
    }

    struct Adjustment: Encodable, Sendable {
        struct Turn: Encodable, Sendable {
            let instruction: String
            let clarifications: [Clarification]
        }

        let draft: AIPlanDraft
        let request: Turn
        let history: [Turn]
    }

    struct ExistingItem: Encodable, Sendable, Identifiable {
        let id: UUID
        let title: String
        let startMinute: Int?
        let durationMinutes: Int
        let isCompleted: Bool

        private enum CodingKeys: String, CodingKey { case id, title, startMinute, durationMinutes, isCompleted }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(title, forKey: .title)
            if let startMinute {
                try container.encode(startMinute, forKey: .startMinute)
            } else {
                try container.encodeNil(forKey: .startMinute)
            }
            try container.encode(durationMinutes, forKey: .durationMinutes)
            try container.encode(isCompleted, forKey: .isCompleted)
        }
    }

    struct ReferenceDay: Encodable, Sendable {
        struct Block: Encodable, Sendable {
            let title: String
            let startMinute: Int?
            let durationMinutes: Int
            let isCompleted: Bool
        }

        let day: String
        let items: [Block]

        @MainActor
        init(day: Date, items: [PlannerItem], calendar: Calendar) {
            self.day = AIPlanningContext.dayString(day, calendar: calendar)
            self.items = items.map {
                Block(title: $0.title, startMinute: $0.scheduledStart.map { AIPlanningContext.minute($0, calendar: calendar) },
                      durationMinutes: $0.durationMinutes, isCompleted: $0.isCompleted)
            }
        }
    }

    @MainActor
    init(day: Date, prompt: String, existing: [PlannerItem], now: Date, calendar: Calendar = .current,
         referenceDay: ReferenceDay? = nil, clarifications: [Clarification] = [], adjustment: Adjustment? = nil) throws {
        try AIPlanRules.validateDay(day, now: now, calendar: calendar)
        self.day = Self.dayString(day, calendar: calendar)
        currentDay = Self.dayString(now, calendar: calendar)
        timeZone = calendar.timeZone.identifier
        let nextSlot = ScheduleValidator.roundedUpToQuarterHour(now, calendar: calendar)
        earliestStartMinute = calendar.isDate(day, inSameDayAs: now)
            ? (calendar.isDate(nextSlot, inSameDayAs: now) ? Self.minute(nextSlot, calendar: calendar) : 1440)
            : 0
        self.prompt = prompt
        self.referenceDay = referenceDay
        self.clarifications = clarifications
        self.adjustment = adjustment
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
    case unavailable, invalidProposal, dayExpired, pastTime, emptyProposal, staleProposal, protectedItem
    case server(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Planning is unavailable right now. Your existing plan is unchanged. Try again shortly."
        case .invalidProposal: "This proposal couldn’t be used. Try describing your day again."
        case .dayExpired: "This day has passed. Choose Today or Tomorrow to start a new plan."
        case .pastTime: "A proposed start time has passed. Generate a fresh plan."
        case .emptyProposal: "There are no changes to apply."
        case .staleProposal: "An item in this draft has changed. Generate a fresh plan."
        case .protectedItem: "A block in this draft is complete or has already started. Generate a fresh plan."
        case .server(let message): message
        }
    }
}
