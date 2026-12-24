import Network
import XCTest

private let moreTimeRequest = "I need more time for Python tomorrow. Keep the afternoon free."
private let durationQuestion = "How much more time for Python?"
private let relativeAnswer = "30 minutes more"
private let initialPlanRequest = "Plan one hour of Python and groceries tomorrow."
private let adjustmentRequest = "Move Python later."
private let adjustmentQuestion = "What time for Python?"

@MainActor
final class AIPlanningFlowTests: XCTestCase {
    func testAIControlsAreHiddenByDefaultWithBackendConfigured() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["DAY_PLANNER_API_URL"] = "http://localhost:8787/v1/plan"
        app.launch()

        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["plan-command"].exists)
        XCTAssertFalse(app.buttons["plan-day"].exists)
        app.swipeLeft()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Tomorrow")
        XCTAssertFalse(app.buttons["plan-command"].exists)
        XCTAssertFalse(app.buttons["plan-day"].exists)
    }

    func testTimelineCommandChangesLabelAndReturnsWithoutAConversation() throws {
        continueAfterFailure = false
        let ready = expectation(description: "Local fixture ready")
        let server = try PlanningFixtureServer { ready.fulfill() }
        defer { server.stop() }
        wait(for: [ready], timeout: 5)
        let port = try XCTUnwrap(server.port)
        let now = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now)!
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["DAY_PLANNER_ENABLE_PLAN_COMMAND"] = "1"
        app.launchEnvironment["DAY_PLANNER_API_URL"] = "http://localhost:\(port)/v1/plan"
        app.launchEnvironment["DAY_PLANNER_TEST_DATE"] = String(now.timeIntervalSince1970)
        app.launch()

        let plan = app.buttons["plan-command"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        XCTAssertTrue(plan.label.contains("Plan my day"))
        submitTimelineCommand("Plan an hour of study.", in: app)
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ai-adjust"].exists)
        app.buttons["ai-apply"].tap()
        XCTAssertTrue(plan.waitForExistence(timeout: 3))
        XCTAssertTrue(plan.label.contains("Replan"))

        submitTimelineCommand("Can penguins fly?", in: app)
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ai-apply"].exists)

        submitTimelineCommand("Move study to noon.", in: app)
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        let study = app.descendants(matching: .any).matching(identifier: "ai-proposed-Study").firstMatch
        reveal(study, app: app)
        XCTAssertTrue(study.label.contains("12:00 PM"))
        app.buttons["ai-discard"].tap()
        app.terminate()
    }

    private func submitTimelineCommand(_ text: String, in app: XCUIApplication) {
        app.buttons["plan-command"].tap()
        let field = app.descendants(matching: .any).matching(identifier: "plan-command-prompt").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        field.typeText(text)
        app.buttons["plan-command-submit"].tap()
    }

    func testReviewLocksSelectedDayUntilDiscardOrApply() throws {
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
        app.launchEnvironment["DAY_PLANNER_ENABLE_AI_PLANNER"] = "1"
        app.launchEnvironment["DAY_PLANNER_API_URL"] = "http://localhost:\(port)/v1/plan"
        app.launchEnvironment["DAY_PLANNER_TEST_DATE"] = String(referenceDate.timeIntervalSince1970)
        app.launch()
        XCTAssertTrue(app.buttons["plan-day"].waitForExistence(timeout: 5))
        app.swipeLeft()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Tomorrow")

        // Cancelling the request returns to the normal day.
        app.buttons["plan-day"].tap()
        XCTAssertTrue(app.navigationBars["Plan my day"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["ai-apply"].exists)

        generate(app)
        let proposed = app.descendants(matching: .any).matching(identifier: "ai-proposed-Python").firstMatch
        reveal(proposed, app: app)
        XCTAssertEqual(server.lastDay, expectedDay)
        XCTAssertFalse(app.staticTexts["day-summary"].exists)
        XCTAssertFalse(app.buttons["add-item"].exists)
        XCTAssertFalse(app.buttons["plan-day"].exists)

        // A horizontal swipe cannot leave review. A suggestion opens its draft editor.
        app.swipeRight()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Tomorrow")
        reveal(proposed, app: app)
        proposed.tap()
        XCTAssertTrue(app.textFields["ai-item-title"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(proposed.waitForExistence(timeout: 3))
        let groceries = app.descendants(matching: .any).matching(identifier: "ai-proposed-Groceries").firstMatch
        reveal(groceries, app: app)
        groceries.tap()
        let removeSuggestion = app.buttons["ai-item-remove"]
        XCTAssertTrue(removeSuggestion.waitForExistence(timeout: 3))
        removeSuggestion.tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 3))
        XCTAssertFalse(groceries.exists)
        let adjust = app.buttons["ai-adjust"]
        adjust.tap()
        XCTAssertTrue(app.navigationBars["Adjust plan"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(adjust.waitForExistence(timeout: 3))
        XCTAssertFalse(groceries.exists)

        adjust.tap()
        XCTAssertTrue(app.navigationBars["Adjust plan"].waitForExistence(timeout: 3))
        let adjustment = app.descendants(matching: .any).matching(identifier: "ai-prompt").firstMatch
        adjustment.tap()
        adjustment.typeText(adjustmentRequest)
        app.buttons["ai-generate"].tap()
        let adjustmentPrompt = app.staticTexts["ai-clarification"]
        XCTAssertTrue(adjustmentPrompt.waitForExistence(timeout: 5))
        XCTAssertEqual(adjustmentPrompt.label, adjustmentQuestion)
        adjustment.tap()
        adjustment.typeText("Noon")
        app.buttons["ai-generate"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        reveal(proposed, app: app)
        XCTAssertTrue(proposed.label.contains("12:00 PM"))
        XCTAssertFalse(groceries.exists)
        XCTAssertTrue(app.buttons["ai-apply"].isHittable)
        app.buttons["ai-discard"].tap()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["ai-apply"].exists)
        XCTAssertFalse(proposed.exists)
        XCTAssertFalse(groceries.exists)
        XCTAssertFalse(app.staticTexts["day-summary"].exists)
        app.swipeRight()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Today")
        app.swipeLeft()

        // Apply saves the whole draft to its captured day and restores normal interactions.
        generate(app)
        app.buttons["ai-apply"].tap()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["day-summary"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["day-summary"].label, "2 planned")
        XCTAssertEqual(app.staticTexts["day-title"].label, "Tomorrow")
        XCTAssertFalse(app.buttons["ai-apply"].exists)

        // A short answer extends the original saved block and keeps the first request in the payload.
        submit(app, request: moreTimeRequest)
        let question = app.staticTexts["ai-clarification"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        XCTAssertEqual(question.label, durationQuestion)
        let answer = app.descendants(matching: .any).matching(identifier: "ai-prompt").firstMatch
        answer.tap()
        answer.typeText(relativeAnswer)
        app.buttons["ai-generate"].tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
        reveal(proposed, app: app)
        XCTAssertTrue(proposed.label.contains("60 → 90 min"))
        app.buttons["ai-discard"].tap()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 3))

        // A removal-only plan still opens review. Keeping the block undoes the draft removal.
        generate(app, prompt: "Cancel Python tomorrow.")
        let removal = app.descendants(matching: .any).matching(identifier: "ai-removal-Python").firstMatch
        reveal(removal, app: app)
        removal.tap()
        XCTAssertTrue(removeSuggestion.waitForExistence(timeout: 3))
        removeSuggestion.tap()
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["ai-apply"].isEnabled)
        app.buttons["ai-discard"].tap()
        XCTAssertTrue(app.staticTexts["day-summary"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["day-summary"].label, "2 planned")

        generate(app, prompt: "Cancel Python tomorrow.")
        XCTAssertTrue(removal.waitForExistence(timeout: 3))
        app.buttons["ai-apply"].tap()
        XCTAssertTrue(app.staticTexts["day-summary"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["day-summary"].label, "1 planned")
        app.swipeRight()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Today")
        XCTAssertFalse(app.staticTexts["day-summary"].exists)
        app.terminate()
    }

    private func generate(_ app: XCUIApplication, prompt request: String = initialPlanRequest) {
        submit(app, request: request)
        XCTAssertTrue(app.buttons["ai-apply"].waitForExistence(timeout: 5))
    }

    private func submit(_ app: XCUIApplication, request: String) {
        let planButton = app.buttons["plan-day"]
        for _ in 0..<6 {
            if planButton.isHittable { break }
            app.swipeDown()
        }
        XCTAssertTrue(planButton.isHittable)
        planButton.tap()
        let prompt = app.descendants(matching: .any).matching(identifier: "ai-prompt").firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 3))
        prompt.tap()
        prompt.typeText(request)
        app.buttons["ai-generate"].tap()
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
            let request = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            self.lock.withLock { self.capturedDay = request?["day"] as? String }
            var response = Data("""
            {"summary":"A simple day with breathing room.","items":[
            {"title":"Python","startMinute":540,"durationMinutes":60,"durationIsEstimate":false,"note":""},
            {"title":"Groceries","startMinute":null,"durationMinutes":30,"durationIsEstimate":true,"note":"Choose a time later."}]}
            """.utf8)
            if request?["prompt"] as? String == "Cancel Python tomorrow.",
               let existing = request?["existingItems"] as? [[String: Any]],
               let id = existing.first(where: { $0["title"] as? String == "Python" })?["id"] as? String,
               let removal = try? JSONSerialization.data(withJSONObject: [
                   "summary": "", "items": [], "updates": [], "removals": [id]
               ]) {
                response = removal
            }
            if request?["prompt"] as? String == moreTimeRequest {
                let replies = request?["clarifications"] as? [[String: String]] ?? []
                if replies.isEmpty {
                    response = Data("""
                    {"summary":"\(durationQuestion)","items":[],"updates":[],"removals":[]}
                    """.utf8)
                } else if replies == [["question": durationQuestion, "answer": relativeAnswer]],
                          let existing = request?["existingItems"] as? [[String: Any]],
                          let id = existing.first(where: { $0["title"] as? String == "Python" })?["id"] as? String {
                    response = Data("""
                    {"summary":"","items":[],"updates":[{"id":"\(id)","startMinute":540,"durationMinutes":90}],"removals":[]}
                    """.utf8)
                }
            }
            if let adjustment = request?["adjustment"] as? [String: Any],
               request?["prompt"] as? String == initialPlanRequest,
               let draft = adjustment["draft"] as? [String: Any],
               let draftItems = draft["items"] as? [[String: Any]], draftItems.count == 1,
               let id = draftItems.first?["id"] as? String,
               let turn = adjustment["request"] as? [String: Any],
               turn["instruction"] as? String == adjustmentRequest {
                let replies = turn["clarifications"] as? [[String: String]] ?? []
                if replies.isEmpty {
                    response = Data("""
                    {"outcome":"question","summary":"\(adjustmentQuestion)","items":[],"updates":[],"removals":[]}
                    """.utf8)
                } else if replies == [["question": adjustmentQuestion, "answer": "Noon"]] {
                    response = Data("""
                    {"outcome":"draft","summary":"","items":[{"id":"\(id)","title":"Python","startMinute":720,
                    "durationMinutes":60,"durationIsEstimate":false,"note":""}],"updates":[],"removals":[]}
                    """.utf8)
                }
            }
            var status = "200 OK"
            if headers.hasPrefix("POST /v1/replan ") {
                let context = request?["context"] as? [String: Any]
                switch context?["prompt"] as? String {
                case "Plan an hour of study.":
                    response = Data("""
                    {"summary":"","items":[{"title":"Study","startMinute":600,
                    "durationMinutes":60,"durationIsEstimate":false,"note":""}],"updates":[],"removals":[]}
                    """.utf8)
                case "Move study to noon.":
                    let items = context?["existingItems"] as? [[String: Any]]
                    if let id = items?.first(where: { $0["title"] as? String == "Study" })?["id"] as? String {
                        response = Data("""
                        {"summary":"","items":[],"updates":[{"id":"\(id)","startMinute":720,"durationMinutes":60}],"removals":[]}
                        """.utf8)
                    }
                default:
                    status = "204 No Content"
                    response = Data()
                }
            }
            var output = Data("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(response.count)\r\nConnection: close\r\n\r\n".utf8)
            output.append(response)
            connection.send(content: output, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
