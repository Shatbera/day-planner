import XCTest
@testable import DayPlanner

@MainActor
final class AIPlanningServiceTests: XCTestCase {
    func testAppBundleDeclaresPlannerEndpointConfiguration() {
        XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "PlannerAPIURL") as? String)
    }

    private func context() throws -> AIPlanningContext {
        try AIPlanningContext(day: .now, prompt: "Study Python", existing: [], now: .now)
    }

    private func service(status: Int = 200, body: String) -> AIPlanningService {
        let endpoint = URL(string: "https://planner.test/\(UUID().uuidString)")!
        PlanningURLProtocol.responses.set(endpoint, status: status, data: Data(body.utf8))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PlanningURLProtocol.self]
        return AIPlanningService(endpoint: endpoint, session: URLSession(configuration: config))
    }

    func testDecodesProposalAndClarificationWithoutMutatingData() async throws {
        let client = service(body: """
        {"summary":"A little breathing room","items":[{"title":"Python","startMinute":600,
        "durationMinutes":60,"durationIsEstimate":true,"note":"Estimated one hour"}]}
        """)
        let proposal = try await client.propose(context())
        XCTAssertEqual(proposal.items.first?.startMinute, 600)
        XCTAssertTrue(proposal.items.first?.durationIsEstimate == true)
        let empty = try await service(body: "{\"summary\":\"When does class finish?\",\"items\":[]}").propose(context())
        XCTAssertTrue(empty.items.isEmpty)
        XCTAssertEqual(empty.summary, "When does class finish?")
    }

    func testHTTPFailuresDoNotExposeBackendResponseBody() async throws {
        for code in [401, 403, 422, 429, 500, 503] {
            do {
                _ = try await service(status: code, body: "private diagnostic text").propose(context())
                XCTFail("Expected failure for \(code)")
            } catch {
                XCTAssertFalse(error.localizedDescription.contains("private diagnostic"))
            }
        }
    }

    func testMalformedAndOversizedResponsesAreRejected() async throws {
        for value in ["not json", "{\"items\":[]}", String(repeating: "x", count: 65_000)] {
            do {
                _ = try await service(body: value).propose(context())
                XCTFail("Expected rejection")
            } catch {
                XCTAssertTrue(error is AIPlanningError)
            }
        }
    }

    func testCancellationIsNotReportedAsServiceFailure() async throws {
        let client = service(body: "{\"summary\":\"\",\"items\":[]}")
        let request = try context()
        let task = Task { try await client.propose(request) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    func testPreviewAccessIsStoredPerEndpointAndRejectsOpenAIKeys() throws {
        let endpoint = URL(string: "https://\(UUID().uuidString).planner.test/v1/plan")!
        let other = URL(string: "https://\(UUID().uuidString).planner.test/v1/plan")!
        let store = PlannerAccessStore()
        defer { try? store.remove(for: endpoint) }
        XCTAssertNil(try store.token(for: endpoint))
        try store.save("synthetic_preview_access_code_123456", for: endpoint)
        XCTAssertEqual(try store.token(for: endpoint), "synthetic_preview_access_code_123456")
        XCTAssertNil(try store.token(for: other))
        XCTAssertThrowsError(try store.save("sk-proj-this-is-not-a-preview-access-code", for: endpoint))
        XCTAssertEqual(try store.token(for: endpoint), "synthetic_preview_access_code_123456")
        try store.save("replacement_preview_access_code_12345", for: endpoint)
        XCTAssertEqual(try store.token(for: endpoint), "replacement_preview_access_code_12345")
        try store.remove(for: endpoint)
        XCTAssertNil(try store.token(for: endpoint))
    }

    func testHostedRequestsCarryPrivatePreviewAccess() async throws {
        let client = service(body: "{\"summary\":\"Ready\",\"items\":[]}")
        let store = PlannerAccessStore()
        try store.save("synthetic_preview_access_code_123456", for: client.endpoint)
        defer { try? store.remove(for: client.endpoint) }
        _ = try await client.propose(context())
        XCTAssertEqual(PlanningURLProtocol.responses.lastAuthorization(for: client.endpoint),
                       "Bearer synthetic_preview_access_code_123456")
    }
}

private final class PlanningURLProtocol: URLProtocol, @unchecked Sendable {
    static let responses = ResponseBox()

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "planner.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if let url = request.url {
            Self.responses.capture(request.value(forHTTPHeaderField: "Authorization"), for: url)
        }
        guard let url = request.url, let (status, data) = Self.responses.take(url),
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    final class ResponseBox: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [URL: (Int, Data)] = [:]
        private var authorizations: [URL: String] = [:]
        func set(_ url: URL, status: Int, data: Data) { lock.withLock { values[url] = (status, data) } }
        func take(_ url: URL) -> (Int, Data)? { lock.withLock { values.removeValue(forKey: url) } }
        func capture(_ value: String?, for url: URL) { lock.withLock { authorizations[url] = value } }
        func lastAuthorization(for url: URL) -> String? { lock.withLock { authorizations[url] } }
    }
}
