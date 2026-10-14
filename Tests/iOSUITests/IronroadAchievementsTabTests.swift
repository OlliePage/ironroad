import XCTest

/// Idle Challenges opens the achievement list without an empty encounter page.
@MainActor
final class IronroadAchievementsTabTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "--ironroad-ui-smoke", "--ironroad-diaries-review-shell", "--ironroad-diaries-review-achievements"
        ]
        app.launch()
    }

    override func tearDownWithError() throws {
        if testRun?.hasSucceeded == false {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Failed interaction hierarchy"; tree.lifetime = .keepAlways; add(tree)
        }
        app.terminate()
        app = nil
    }

    func testStrengthStandardsDoNotHaveASeparateSection() {
        let diary = app.descendants(matching: .any).matching(identifier: "notice-board.diary-row.barbell").firstMatch
        XCTAssertTrue(diary.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "strength-standards").firstMatch.exists,
                       "Strength standards belong to ordinary diary tiers, not a separate block")
    }

    func testAllFiveStrengthStandardsRenderAsOrdinaryDiaryTasks() {
        let tasks = [
            ("barbell", "barbell.medium.standard-bench-100pc"),
            ("barbell", "barbell.medium.standard-squat-150pc"),
            ("barbell", "barbell.hard.standard-deadlift-200pc"),
            ("barbell", "barbell.elite.standard-overhead-100pc"),
            ("calisthenics", "calisthenics.hard.standard-pull-ups-10")
        ]
        for (diaryID, taskID) in tasks {
            app.terminate()
            // The existing review route uses the real catalogue, judge, store and
            // diary page. Its scroll target centres the row without fling gestures.
            app.launchEnvironment["IRONROAD_DIARY_REVIEW_PUSH_ID"] = diaryID
            app.launchEnvironment["IRONROAD_DIARY_REVIEW_SCROLL_ID"] = taskID
            app.launch()
            let page = app.descendants(matching: .any)
                .matching(identifier: "notice-board.diary-page.\(diaryID)").firstMatch
            let row = app.descendants(matching: .any)
                .matching(identifier: "notice-board.diary-task.\(taskID)").firstMatch
            XCTAssertTrue(page.waitForExistence(timeout: 10), "Expected the \(diaryID) diary")
            XCTAssertTrue(row.waitForExistence(timeout: 5), "Missing ordinary diary task \(taskID)")
            let fullyVisible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                page.exists && row.exists && row.frame.height > 0
                    && page.frame.insetBy(dx: 0, dy: 8).contains(row.frame)
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [fullyVisible], timeout: 5), .completed,
                           "The whole task should be visible: \(taskID), row \(row.frame), page \(page.frame)")
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "strength-standards").firstMatch.exists)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = taskID
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
    }

    func testTappingAchievementsReturnsFromADiaryPageToTheList() {
        let row = app.descendants(matching: .any).matching(identifier: "notice-board.diary-row.barbell").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the Barbell diary row should be listed")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notice-board.tab-switch").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "event.quiet").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notice-board.tab-switch.visitor").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
        row.tap()

        let page = app.descendants(matching: .any).matching(identifier: "notice-board.diary-page.barbell").firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 5), "tapping the row should open the Barbell diary page")
        XCTAssertFalse(
            app.descendants(matching: .any).matching(identifier: "notice-board.diary-page.back").firstMatch.exists,
            "the diary page has no back button of its own"
        )

        app.buttons["notice-board.achievements.back"].tap()

        XCTAssertTrue(row.waitForExistence(timeout: 5), "tapping Achievements should return to the diary list")
        XCTAssertFalse(page.exists, "the diary page should be closed")
    }
}


/// Actual taps traverse PhoneRootScreen's arrival/accept/farewell actions. The
/// DEBUG fixture only seeds the real store's cache; the shell owns transitions.
@MainActor
final class IronroadVisitorLifecycleUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ mode: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-visitor-qualification"]
        app.launchEnvironment["IRONROAD_VISITOR_QUALIFICATION"] = mode
        app.launch()
    }

    override func tearDownWithError() throws {
        if testRun?.hasSucceeded == false, let app {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.lifetime = .keepAlways; add(shot)
            let tree = XCTAttachment(string: app.debugDescription)
            tree.lifetime = .keepAlways; add(tree)
        }
        app?.terminate()
        app = nil
    }

    func testArrivalAcceptanceSelectsVisitorAndManualReturnRetainsIt() {
        launch("arrival")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.arrival").firstMatch.waitForExistence(timeout: 12))
        app.buttons["event.continue"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.challenge").firstMatch.waitForExistence(timeout: 5))
        app.buttons["event.continue"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.board").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
        app.buttons["phone.navigation.skills"].tap()
        app.buttons["phone.navigation.quests"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.board").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "event.quiet").firstMatch.exists)
    }

    func testSelectedVisitorExpiresBackToAchievementsWithoutRefresh() {
        launch("expiry")
        let visitor = app.buttons["notice-board.tab-switch.visitor"]
        XCTAssertTrue(visitor.waitForExistence(timeout: 10))
        visitor.tap()
        let board = app.descendants(matching: .any).matching(identifier: "event.board").firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertTrue(visitor.waitForNonExistence(timeout: 22))
        XCTAssertFalse(board.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "notice-board.achievements").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "event.quiet").firstMatch.exists)
    }

    func testExpiredGrantedRewardOpensFarewellAndReturnRemovesVisitor() {
        launch("farewell")
        let visitor = app.buttons["notice-board.tab-switch.visitor"]
        XCTAssertTrue(visitor.waitForExistence(timeout: 10))
        visitor.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event.board").firstMatch.waitForExistence(timeout: 5))
        app.buttons["event.continue"].tap()
        let farewell = app.descendants(matching: .any).matching(identifier: "event.farewell").firstMatch
        XCTAssertTrue(farewell.waitForExistence(timeout: 5))
        farewell.buttons["event.continue"].tap()
        XCTAssertTrue(visitor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(farewell.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "notice-board.achievements").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "phone.navigation.quests.visitor-dot").firstMatch.exists)
    }
}
