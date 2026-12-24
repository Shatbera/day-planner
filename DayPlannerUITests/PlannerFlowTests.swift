import XCTest

@MainActor
final class PlannerFlowTests: XCTestCase {
    #if targetEnvironment(simulator)
    func testCalendarImportRequestsPermissionAndOffersSettingsAfterDenial() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.resetAuthorizationStatus(for: .calendar)
        app.launch()

        let importButton = app.buttons["calendar-import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        importButton.tap()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let prompt = springboard.alerts.firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons.containing(NSPredicate(format: "label BEGINSWITH[c] %@", "Don")).firstMatch.tap()

        let denied = app.alerts["Couldn’t Import Calendar"]
        XCTAssertTrue(denied.waitForExistence(timeout: 5))
        XCTAssertTrue(denied.buttons["Open Settings"].exists)
        denied.buttons["OK"].tap()
        XCTAssertTrue(importButton.isEnabled)
    }
    #endif

    func testPlanDaysWithKeyboardAndPagerInDarkMode() throws {
        try exercisePlanner(appearance: "Dark")
    }

    func testPlanDaysWithKeyboardAndPagerInLightMode() throws {
        try exercisePlanner(appearance: "Light")
    }

    func testAddingTwoScheduledBlocksUsesTheFirstOpeningEachTime() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        let now = try XCTUnwrap(Calendar.current.date(bySettingHour: 14, minute: 4, second: 0, of: .now))
        app.launchEnvironment["DAY_PLANNER_TEST_DATE"] = String(now.timeIntervalSince1970)
        app.launch()

        for (name, time) in [("First", "2:15 PM to 2:45 PM"), ("Second", "2:45 PM to 3:15 PM")] {
            let add = app.buttons["add-item"]
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            add.tap()
            let title = app.textFields["item-title"]
            XCTAssertTrue(title.waitForExistence(timeout: 3))
            title.typeText(name)
            app.switches["item-scheduled"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            app.buttons["Add"].tap()
            XCTAssertTrue(app.buttons["\(name), \(time)"].waitForExistence(timeout: 3))
        }
    }

    func testShorteningANewBlockFindsTheLastOpeningBeforeMidnight() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        let now = try XCTUnwrap(Calendar.current.date(bySettingHour: 23, minute: 44, second: 0, of: .now))
        app.launchEnvironment["DAY_PLANNER_TEST_DATE"] = String(now.timeIntervalSince1970)
        app.launch()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        app.buttons["add-item"].tap()
        let title = app.textFields["item-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Read")
        app.switches["item-scheduled"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["item-duration"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Add"].isEnabled)
        app.buttons["item-duration"].tap()
        app.buttons["15 min"].tap()
        app.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["Read, 11:45 PM to 12:00 AM"].waitForExistence(timeout: 3))
    }

    func testCompletingTimelineBlockPreservesReadingPosition() throws {
        for appearance in ["Light", "Dark"] {
            try exerciseTimelineCompletion(appearance: appearance)
        }
    }

    func testAppearanceChangesWhileBackgroundedPreserveThePlan() throws {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let originalAppearance = device.appearance
        defer { device.appearance = originalAppearance }
        device.appearance = .dark

        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        app.swipeLeft()
        let eight = app.staticTexts["8 AM"]
        let hourHeight = app.staticTexts["9 AM"].frame.midY - eight.frame.midY
        eight.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 140, dy: hourHeight / 4)).press(forDuration: 0.7)
        let title = app.textFields["item-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Theme switch block\n")
        let block = app.buttons["Theme switch block, 8:15 AM to 8:45 AM"]
        XCTAssertTrue(block.waitForExistence(timeout: 3))

        for appearance in [XCUIDevice.Appearance.light, .dark] {
            device.press(.home)
            device.appearance = appearance
            app.activate()
            XCTAssertTrue(block.waitForExistence(timeout: 3))
            XCTAssertEqual(app.staticTexts["day-title"].label, "Tomorrow")
            app.buttons["Complete Theme switch block"].tap()
            let reopen = app.buttons["Mark Theme switch block incomplete"]
            XCTAssertTrue(reopen.waitForExistence(timeout: 3))
            reopen.tap()
            block.tap()
            XCTAssertTrue(app.navigationBars["Edit Item"].waitForExistence(timeout: 3))
            app.buttons["Cancel"].tap()
            capture(app, name: "After-background-appearance-\(appearance.rawValue)")
        }
    }

    func testLongPressCreatesScheduledItemOnSelectedDay() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["DAY_PLANNER_TEST_APPEARANCE"] = "Dark"
        let referenceDate = Calendar.current.date(bySettingHour: 9, minute: 30, second: 0, of: .now)!
        app.launchEnvironment["DAY_PLANNER_TEST_DATE"] = String(referenceDate.timeIntervalSince1970)
        app.launch()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        app.swipeLeft()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Tomorrow")

        // An empty day must support creating the very first block directly on the timeline.
        XCTAssertTrue(app.staticTexts["Timeline"].exists)
        XCTAssertFalse(app.staticTexts["timeline-count"].exists)
        XCTAssertFalse(app.staticTexts["day-summary"].exists)
        let title = app.textFields["item-title"]
        let eight = app.staticTexts["8 AM"]
        let hourHeight = app.staticTexts["9 AM"].frame.midY - eight.frame.midY
        let emptyPoint = eight.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 140, dy: hourHeight * 10 / 60))
        emptyPoint.press(forDuration: 0.7)
        XCTAssertTrue(app.navigationBars["New Item"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.datePickers["item-start"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.staticTexts["day-summary"].exists)
        XCTAssertFalse(app.staticTexts["timeline-count"].exists)

        emptyPoint.press(forDuration: 0.7)
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Morning plan\n")
        let morning = app.buttons["Morning plan, 8:15 AM to 8:45 AM"]
        XCTAssertTrue(morning.waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["timeline-count"].label, "1 item")

        // A 30-minute block can be completed directly, without opening its editor.
        let complete = app.buttons["Complete Morning plan"]
        XCTAssertTrue(complete.isHittable)
        complete.tap()
        let reopen = app.buttons["Mark Morning plan incomplete"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Morning plan, 8:15 AM to 8:45 AM, completed"].exists)
        XCTAssertFalse(app.navigationBars["Edit Item"].exists)
        reopen.tap()
        XCTAssertTrue(morning.waitForExistence(timeout: 3))

        // Holding without movement must not edit, create, or reschedule anything.
        morning.press(forDuration: 0.7)
        XCTAssertFalse(app.buttons["Edit Item"].exists)
        XCTAssertFalse(app.navigationBars["New Item"].exists)
        XCTAssertTrue(morning.exists)
        morning.tap()
        XCTAssertTrue(app.navigationBars["Edit Item"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()

        app.staticTexts["9 AM"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 140, dy: 0)).press(forDuration: 0.7)
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Existing block\n")
        XCTAssertTrue(app.buttons["Existing block, 9:00 AM to 9:30 AM"].waitForExistence(timeout: 3))

        // A selected start is never silently shifted to avoid an overlap.
        eight.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 140, dy: hourHeight * 50 / 60))
            .press(forDuration: 0.7)
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Overlapping plan\n")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'overlaps with'"))
            .firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["New Item"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertEqual(app.staticTexts["day-summary"].label, "2 planned")

        app.swipeRight()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Today")
        XCTAssertFalse(app.buttons["Morning plan, 8:15 AM to 8:45 AM"].exists)
        XCTAssertFalse(app.staticTexts["day-summary"].exists)
    }

    func testDraggingReschedulesOneBlockAndRejectsConflicts() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["DAY_PLANNER_TEST_APPEARANCE"] = "Dark"
        app.launch()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        app.swipeLeft()
        let eight = app.staticTexts["8 AM"]
        let hourHeight = app.staticTexts["9 AM"].frame.midY - eight.frame.midY
        let point = eight.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 140, dy: hourHeight / 4))
        point.press(forDuration: 0.7)
        let title = app.textFields["item-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Movable block\n")
        app.staticTexts["9 AM"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 140, dy: 0)).press(forDuration: 0.7)
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Fixed block\n")
        // A completed neighbor stays fixed even when the moving block's trailing edge overlaps it.
        let complete = app.buttons["Complete Fixed block"]
        XCTAssertTrue(complete.waitForExistence(timeout: 3))
        complete.tap()
        let fixed = app.buttons["Fixed block, 9:00 AM to 9:30 AM, completed"]
        XCTAssertTrue(fixed.waitForExistence(timeout: 3))

        let original = app.buttons["Movable block, 8:15 AM to 8:45 AM"]
        let pickup = original.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        pickup.press(forDuration: 0.6, thenDragTo: pickup.withOffset(CGVector(dx: 0, dy: hourHeight * 1.5)))
        let moved = app.buttons["Movable block, 9:45 AM to 10:15 AM"]
        XCTAssertTrue(moved.waitForExistence(timeout: 3))
        XCTAssertTrue(fixed.exists)
        XCTAssertFalse(app.navigationBars["Edit Item"].exists)
        XCTAssertEqual(app.staticTexts["day-summary"].label, "2 planned")

        let movedPickup = moved.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        movedPickup.press(forDuration: 0.6, thenDragTo: movedPickup.withOffset(CGVector(dx: 0, dy: -hourHeight)))
        XCTAssertTrue(moved.waitForExistence(timeout: 3))
        XCTAssertTrue(fixed.exists)
        XCTAssertEqual(app.alerts.count, 0)

        // Holding at the viewport edge must scroll the canvas under a stationary finger.
        let initialGridY = eight.frame.minY
        let edge = app.scrollViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.97))
        movedPickup.press(forDuration: 0.6, thenDragTo: edge, withVelocity: .slow, thenHoldForDuration: 1.2)
        XCTAssertLessThan(eight.frame.minY, initialGridY - 50)
        let final = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movable block,'")).firstMatch
        XCTAssertTrue(final.waitForExistence(timeout: 3))
        XCTAssertNotEqual(final.label, "Movable block, 9:45 AM to 10:15 AM")
        XCTAssertTrue(fixed.exists)
        XCTAssertEqual(app.staticTexts["day-summary"].label, "2 planned")
        app.swipeRight()
        XCTAssertEqual(app.staticTexts["day-title"].label, "Today")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movable block,'")).firstMatch.exists)
    }

    func testDraggingBeforeAndAfterAnotherBlockKeepsTheirDurations() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        app.swipeLeft()
        let title = app.textFields["item-title"]
        app.staticTexts["8 AM"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 140, dy: 0)).press(forDuration: 0.7)
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Work")
        app.buttons["item-duration"].tap()
        app.buttons["1 hr"].tap()
        app.buttons["Add"].tap()
        let work = app.buttons["Work, 8:00 AM to 9:00 AM"]
        XCTAssertTrue(work.waitForExistence(timeout: 3))
        app.staticTexts["9 AM"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 140, dy: 4)).press(forDuration: 0.7)
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Gym\n")
        let gym = app.buttons["Gym, 9:00 AM to 9:30 AM"]
        XCTAssertTrue(gym.waitForExistence(timeout: 3))

        let middle = CGVector(dx: 0.65, dy: 0.5)
        gym.coordinate(withNormalizedOffset: middle).press(
            forDuration: 0.6, thenDragTo: work.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.2))
        )
        let earlierGym = app.buttons["Gym, 8:00 AM to 8:30 AM"]
        let laterWork = app.buttons["Work, 8:30 AM to 9:30 AM"]
        XCTAssertTrue(earlierGym.waitForExistence(timeout: 3))
        XCTAssertTrue(laterWork.exists)

        earlierGym.coordinate(withNormalizedOffset: middle).press(
            forDuration: 0.6, thenDragTo: laterWork.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.8))
        )
        XCTAssertTrue(work.waitForExistence(timeout: 3))
        XCTAssertTrue(gym.exists)
        // Clear the top of Work with the finger while the bottom of Gym still overlaps it.
        let hourHeight = app.staticTexts["9 AM"].frame.midY - app.staticTexts["8 AM"].frame.midY
        let topPickup = gym.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.2))
        topPickup.press(forDuration: 0.6, thenDragTo: topPickup.withOffset(CGVector(dx: 0, dy: -hourHeight * 1.25)))
        XCTAssertTrue(app.buttons["Gym, 7:45 AM to 8:15 AM"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Work, 8:15 AM to 9:15 AM"].exists)
        XCTAssertEqual(app.staticTexts["day-summary"].label, "2 planned")
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testEditSheetOmitsExtendWhileNowCardRetainsIt() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        let referenceDate = Calendar.current.date(bySettingHour: 9, minute: 30, second: 0, of: .now)!
        app.launchEnvironment["DAY_PLANNER_TEST_DATE"] = String(referenceDate.timeIntervalSince1970)
        app.launch()

        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        app.buttons["add-item"].tap()
        let title = app.textFields["item-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Current block")
        app.switches["item-scheduled"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["item-duration"].waitForExistence(timeout: 3))
        app.buttons["Add"].tap()

        XCTAssertTrue(app.staticTexts["NOW"].waitForExistence(timeout: 3))
        let extendBy15 = app.buttons["now-extend-15"]
        XCTAssertTrue(extendBy15.waitForExistence(timeout: 3))
        app.buttons["now-edit"].tap()
        XCTAssertTrue(app.navigationBars["Edit Item"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["block-extend"].exists)

        app.buttons["Cancel"].tap()
        XCTAssertTrue(extendBy15.waitForExistence(timeout: 3))
        extendBy15.tap()
        XCTAssertEqual(app.staticTexts["now-remaining"].label, "45 min left")
    }

    private func exerciseTimelineCompletion(appearance: String) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["DAY_PLANNER_TEST_APPEARANCE"] = appearance
        let referenceDate = Calendar.current.date(bySettingHour: 9, minute: 30, second: 0, of: .now)!
        app.launchEnvironment["DAY_PLANNER_TEST_DATE"] = String(referenceDate.timeIntervalSince1970)
        app.launch()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        app.buttons["add-item"].tap()
        let title = app.textFields["item-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Current block\n")
        XCTAssertTrue(app.staticTexts["Current block"].waitForExistence(timeout: 3))
        scrollTo(app.staticTexts["Current block"], in: app)
        app.staticTexts["Current block"].tap()
        let schedule = app.switches["item-scheduled"]
        schedule.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let start = app.datePickers["item-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "9")
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "00")
        app.pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "AM")
        app.navigationBars["Edit Item"].tap()
        app.buttons["item-duration"].tap()
        app.buttons["1 hr"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["NOW"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["now-remaining"].label, "30 min left")
        scrollToTop(in: app)
        let scrollView = app.scrollViews.firstMatch
        scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: scrollView.coordinate(
                withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)
            ))

        // The timeline must remain under the user's finger as the card above it disappears/reappears.
        let complete = try XCTUnwrap(app.buttons.matching(identifier: "Complete Current block")
            .allElementsBoundByIndex.first(where: \.isHittable))
        let originalY = complete.frame.minY
        capture(app, name: "Before-timeline-completion-\(appearance)")
        complete.tap()
        let reopen = app.buttons["Mark Current block incomplete"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["NOW"].exists)
        XCTAssertFalse(app.staticTexts["now-remaining"].exists)
        capture(app, name: "After-timeline-completion-\(appearance)")
        XCTAssertEqual(reopen.frame.minY, originalY, accuracy: 2)
        reopen.tap()
        XCTAssertTrue(app.staticTexts["NOW"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["now-remaining"].label, "30 min left")
        let restored = try XCTUnwrap(app.buttons.matching(identifier: "Complete Current block")
            .allElementsBoundByIndex.first(where: \.isHittable))
        XCTAssertEqual(restored.frame.minY, originalY, accuracy: 2)
    }

    private func exercisePlanner(appearance: String) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launchEnvironment["DAY_PLANNER_TEST_APPEARANCE"] = appearance
        app.launch()
        XCTAssertTrue(app.buttons["add-item"].waitForExistence(timeout: 5))
        let pageIndicator = app.pageIndicators.firstMatch
        XCTAssertTrue(pageIndicator.waitForExistence(timeout: 3))
        let todayPageValue = pageIndicator.value as? String
        let dayTitle = app.staticTexts["day-title"]
        XCTAssertEqual(dayTitle.label, "Today")
        let selectedDate = app.staticTexts["selected-date"]
        let todayDateLabel = selectedDate.label
        let summary = app.staticTexts["day-summary"]
        XCTAssertFalse(summary.exists)
        XCTAssertFalse(app.staticTexts["later-count"].exists)
        XCTAssertTrue(app.staticTexts["Timeline"].exists)
        XCTAssertFalse(app.staticTexts["timeline-count"].exists)
        capture(app, name: "Empty-\(appearance)")

        app.buttons["add-item"].tap()
        let title = app.textFields["item-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Today only\n")
        XCTAssertTrue(app.staticTexts["Today only"].waitForExistence(timeout: 3))
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.keyboards.firstMatch)
        waitForExpectations(timeout: 3)
        XCTAssertFalse(app.navigationBars["New Item"].exists)
        XCTAssertEqual(summary.label, "0 of 1 done")
        XCTAssertEqual(app.staticTexts["later-count"].label, "1 item")
        scrollTo(app.buttons["Complete Today only"], in: app)
        app.buttons["Complete Today only"].tap()
        XCTAssertEqual(summary.label, "1 of 1 done")
        XCTAssertEqual(app.staticTexts["later-count"].label, "1 item")

        app.swipeLeft()
        expectation(for: NSPredicate(format: "label == 'Tomorrow'"), evaluatedWith: dayTitle)
        waitForExpectations(timeout: 3)
        XCTAssertNotEqual(pageIndicator.value as? String, todayPageValue)
        XCTAssertNotEqual(selectedDate.label, todayDateLabel)
        XCTAssertFalse(app.staticTexts["Today only"].exists)
        XCTAssertFalse(summary.exists)

        app.buttons["add-item"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Tomorrow only\n")
        XCTAssertTrue(app.staticTexts["Tomorrow only"].waitForExistence(timeout: 3))
        XCTAssertEqual(summary.label, "1 planned")
        scrollTo(app.staticTexts["Tomorrow only"], in: app)
        app.staticTexts["Tomorrow only"].tap()
        XCTAssertTrue(app.navigationBars["Edit Item"].waitForExistence(timeout: 3))
        let scheduledToggle = app.switches["item-scheduled"]
        scheduledToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["item-duration"].waitForExistence(timeout: 3))
        app.buttons["item-duration"].tap()
        app.buttons["15 min"].tap()
        capture(app, name: "Editor-\(appearance)")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Timeline"].waitForExistence(timeout: 3))
        scrollToTop(in: app)
        XCTAssertEqual(app.staticTexts["timeline-count"].label, "1 item")
        XCTAssertFalse(app.staticTexts["later-count"].exists)
        XCTAssertTrue(app.buttons["Complete Tomorrow only"].exists)
        XCTAssertTrue(app.staticTexts["9 AM"].exists)
        XCTAssertTrue(app.staticTexts["12 PM"].exists)
        capture(app, name: "Planned-\(appearance)")

        app.swipeRight()
        XCTAssertTrue(app.staticTexts["Today only"].waitForExistence(timeout: 3))
        XCTAssertEqual(dayTitle.label, "Today")
        XCTAssertEqual(pageIndicator.value as? String, todayPageValue)
        XCTAssertEqual(selectedDate.label, todayDateLabel)
        XCTAssertEqual(summary.label, "1 of 1 done")
        XCTAssertFalse(app.staticTexts["Tomorrow only"].exists)

        // Cancelling a new draft must not create an item on either day.
        app.buttons["add-item"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.typeText("Discard this draft")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Today only"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Discard this draft"].exists)
        XCTAssertEqual(summary.label, "1 of 1 done")
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if element.isHittable { return }
            app.swipeUp(velocity: .fast)
        }
        XCTAssertTrue(element.isHittable)
    }

    private func scrollToTop(in app: XCUIApplication) {
        let heading = app.staticTexts["day-title"]
        for _ in 0..<5 {
            if heading.isHittable { return }
            app.swipeDown(velocity: .fast)
        }
        XCTAssertTrue(heading.isHittable)
    }
}
