import Network
import XCTest

@MainActor
final class AIPlanningFlowTests: XCTestCase {
    func testPreviewCancellationEditingAndApplyStayOnSelectedDay() throws {
        continueAfterFailure = false
        let ready = expectation(description: "Local fixture ready")
        let server = try PlanningFixtureServer { ready.fulfill() }
        defer { server.stop() }
        wait(for: [ready], timeout: 5)
        let port = try XCTUnwrap(server.port)
        let referenceDate = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now)!
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: referenceDate)!
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: tomorrow)
        let expectedDay = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["DAY_PLANNER_API_URL"] = "http://localhost:\(port)/v1/plan"
        app.launchEnvironment["DAY_PLANNER_TEST_DATE"] = String(referenceDate.timeIntervalSince1970)
        app.launch()
        XCTAssertTrue(app.buttons["plan-day"].waitForExistence(timeout: 5))
        app.swipeLeft()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Tomorrow")

        // Generating and inspecting a proposal must not save anything.
        generate(app)
        let proposed = app.buttons["ai-proposed-Python"]
        reveal(proposed, app: app)
        XCTAssertEqual(server.lastDay, expectedDay)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["plan-day"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["day-summary"].exists)

        // Edit the value draft, then commit the whole proposal to Tomorrow.
        generate(app)
        reveal(proposed, app: app)
        proposed.tap()
        let title = app.textFields["ai-item-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.tap()
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "Python practice")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 3))
        app.buttons["ai-apply"].tap()
        XCTAssertTrue(app.staticTexts["day-summary"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["day-summary"].label, "2 planned")
        XCTAssertEqual(app.staticTexts["day-title"].label, "Tomorrow")
        app.swipeRight()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Today")
        XCTAssertFalse(app.staticTexts["day-summary"].exists)
        app.terminate()
    }

    private func generate(_ app: XCUIApplication) {
        app.buttons["plan-day"].tap()
        let prompt = app.descendants(matching: .any).matching(identifier: "ai-prompt").firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 3))
        prompt.tap()
        prompt.typeText("Plan one hour of Python and groceries tomorrow.")
        app.buttons["ai-generate"].tap()
        XCTAssertTrue(app.staticTexts["ai-summary"].waitForExistence(timeout: 5))
    }

    private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
}

// A local HTTP fixture exercises the real transport and UI without API charges or secret access.
private final class PlanningFixtureServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "planner-ui-fixture")
    private let lock = NSLock()
    private var capturedDay: String?
    var port: UInt16? { listener.port?.rawValue }
    var lastDay: String? { lock.withLock { capturedDay } }

    init(ready: @escaping @Sendable () -> Void) throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.stateUpdateHandler = { state in if case .ready = state { ready() } }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: self.queue)
            self.receive(connection, accumulated: Data())
        }
        listener.start(queue: queue)
    }

    func stop() { listener.cancel() }

    private func receive(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64_000) { [weak self] data, _, complete, error in
            guard let self, error == nil, let data else { connection.cancel(); return }
            let bytes = accumulated + data
            guard bytes.count <= 64_000 else { connection.cancel(); return }
            guard let boundary = bytes.range(of: Data("\r\n\r\n".utf8)) else {
                if !complete { self.receive(connection, accumulated: bytes) }
                return
            }
            let headers = String(decoding: bytes[..<boundary.lowerBound], as: UTF8.self)
            let length = headers.components(separatedBy: "\r\n").first(where: {
                $0.lowercased().hasPrefix("content-length:")
            }).flatMap { Int($0.split(separator: ":", maxSplits: 1)[1].trimmingCharacters(in: .whitespaces)) } ?? 0
            guard bytes.count - boundary.upperBound >= length else {
                self.receive(connection, accumulated: bytes)
                return
            }
            let body = bytes[boundary.upperBound...]
            if let request = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                self.lock.withLock { self.capturedDay = request["day"] as? String }
            }
            let response = Data("""
            {"summary":"A simple day with breathing room.","items":[
            {"title":"Python","startMinute":540,"durationMinutes":60,"durationIsEstimate":false,"note":""},
            {"title":"Groceries","startMinute":null,"durationMinutes":30,"durationIsEstimate":true,"note":"Choose a time later."}]}
            """.utf8)
            var output = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(response.count)\r\nConnection: close\r\n\r\n".utf8)
            output.append(response)
            connection.send(content: output, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
