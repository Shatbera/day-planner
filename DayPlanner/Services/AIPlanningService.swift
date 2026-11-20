import Foundation

struct AIPlanningService: Sendable {
    let endpoint: URL
    var session: URLSession = .shared

    var requiresPreviewAccess: Bool { endpoint.scheme == "https" }

    func hasPreviewAccess() throws -> Bool {
        try PlannerAccessStore().token(for: endpoint) != nil
    }

    func savePreviewAccess(_ token: String) throws {
        try PlannerAccessStore().save(token, for: endpoint)
    }

    static var configured: AIPlanningService? {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["DAY_PLANNER_API_URL"], let url = URL(string: value) {
            return AIPlanningService(endpoint: url)
        }
        #endif
        // Release builds enable this only after a production backend has been configured.
        if let value = Bundle.main.object(forInfoDictionaryKey: "PlannerAPIURL") as? String,
           let url = URL(string: value), url.scheme == "https", url.host != nil {
            return AIPlanningService(endpoint: url)
        }
        #if DEBUG && targetEnvironment(simulator)
        return AIPlanningService(endpoint: URL(string: "http://localhost:8787/v1/plan")!)
        #else
        return nil
        #endif
    }

    func propose(_ context: AIPlanningContext) async throws -> AIPlanDraft {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 65
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(context)
        do {
            if requiresPreviewAccess, let token = try PlannerAccessStore().token(for: endpoint) {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            let (data, response) = try await session.data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, data.count <= 64_000 else {
                throw AIPlanningError.invalidProposal
            }
            guard http.statusCode == 200 else {
                // Never display arbitrary provider/network response bodies in the UI.
                switch http.statusCode {
                case 401: throw AIPlanningError.server("Enter or update your preview access code to use planning on this device.")
                case 429: throw AIPlanningError.server("Planning is busy. Please try again in a minute.")
                case 422: throw AIPlanningError.server("Try a clearer request with your tasks and fixed times.")
                default: throw AIPlanningError.unavailable
                }
            }
            let draft = try JSONDecoder().decode(AIPlanDraft.self, from: data)
            guard draft.items.count <= AIPlanRules.maximumItems, draft.summary.count <= 2000 else {
                throw AIPlanningError.invalidProposal
            }
            return draft
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as AIPlanningError {
            throw error
        } catch let error as PlannerAccessStore.AccessError {
            throw error
        } catch is DecodingError {
            throw AIPlanningError.invalidProposal
        } catch {
            throw AIPlanningError.unavailable
        }
    }
}
