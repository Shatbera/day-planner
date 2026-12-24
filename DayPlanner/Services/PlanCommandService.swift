import Foundation

struct PlanCommandService: Sendable {
    let planningEndpoint: URL
    let session: URLSession

    static var configured: Self? {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["DAY_PLANNER_ENABLE_PLAN_COMMAND"] == "1",
              let service = AIPlanningService.configured else { return nil }
        return Self(planningEndpoint: service.endpoint, session: service.session)
        #else
        return nil
        #endif
    }

    @MainActor
    func review(command: String, on day: Date, store: PlannerStore, referenceDate: Date?) async throws -> AIPlanSession? {
        let now = referenceDate ?? .now
        let calendar = Calendar.current
        let items = try store.items(on: day, calendar: calendar)
        let originals = items.map { AIPlanOriginal($0) }
        let otherDay: PlannerDay = calendar.isDate(day, inSameDayAs: now) ? .tomorrow : .today
        let otherDate = otherDay.date(relativeTo: now, calendar: calendar)
        let reference = try AIPlanningContext.ReferenceDay(
            day: otherDate, items: store.items(on: otherDate, calendar: calendar), calendar: calendar
        )
        let context = try AIPlanningContext(day: day, prompt: command, existing: items, now: now,
                                            calendar: calendar, referenceDay: reference)
        let payload = Request(
            context: context,
            fixedItemIDs: items.filter { $0.calendarImportID != nil }.map(\.id),
            routineSummary: try? PlannerRoutineSummary.current(in: store, now: now, calendar: calendar)
        )
        guard let draft = try await propose(payload) else { return nil }
        try Task.checkCancellation()
        return try AIPlanSession(day: day, commandDraft: draft, originals: originals,
                                 store: store, replanningFrom: now, now: referenceDate ?? .now)
    }

    private func propose(_ payload: Request) async throws -> AIPlanDraft? {
        let endpoint = planningEndpoint.deletingLastPathComponent().appendingPathComponent("replan")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 65
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        if planningEndpoint.scheme == "https", let token = try PlannerAccessStore().token(for: planningEndpoint) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIPlanningError.unavailable }
        if http.statusCode == 204 { return nil }
        guard http.statusCode == 200, data.count <= 64_000 else { throw AIPlanningError.unavailable }
        let draft = try JSONDecoder().decode(AIPlanDraft.self, from: data)
        return draft.changeCount > 0 ? draft : nil
    }

    private struct Request: Encodable, Sendable {
        let context: AIPlanningContext
        let fixedItemIDs: [UUID]
        let allowsCalendarEdits = true
        let routineSummary: PlannerRoutineSummary?
    }
}
