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

    func testTappingAchievementsReturnsFromADiaryPageToTheList() {
        let row = app.descendants(matching: .any)["notice-board.diary-row.barbell"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the Barbell diary row should be listed")
        XCTAssertFalse(app.descendants(matching: .any)["notice-board.tab-switch"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["event.quiet"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["notice-board.tab-switch.visitor"].exists)
        XCTAssertFalse((app.buttons["phone.navigation.quests"].value as? String ?? "").contains("Visitor waiting"))
        row.tap()

        let page = app.descendants(matching: .any)["notice-board.diary-page.barbell"]
        XCTAssertTrue(page.waitForExistence(timeout: 5), "tapping the row should open the Barbell diary page")
        XCTAssertFalse(
            app.descendants(matching: .any)["notice-board.diary-page.back"].exists,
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
        XCTAssertTrue(app.descendants(matching: .any)["event.arrival"].waitForExistence(timeout: 12))
        app.buttons["event.continue"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["event.challenge"].waitForExistence(timeout: 5))
        app.buttons["event.continue"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["event.board"].waitForExistence(timeout: 5))
        XCTAssertTrue((app.buttons["phone.navigation.quests"].value as? String ?? "").contains("Visitor waiting"))
        app.buttons["phone.navigation.skills"].tap()
        app.buttons["phone.navigation.quests"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["event.board"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["event.quiet"].exists)
    }

    func testSelectedVisitorExpiresBackToAchievementsWithoutRefresh() {
        launch("expiry")
        let visitor = app.buttons["notice-board.tab-switch.visitor"]
        XCTAssertTrue(visitor.waitForExistence(timeout: 10))
        visitor.tap()
        let board = app.descendants(matching: .any)["event.board"]
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertTrue(visitor.waitForNonExistence(timeout: 22))
        XCTAssertFalse(board.exists)
        XCTAssertTrue(app.descendants(matching: .any)["notice-board.achievements"].exists)
        XCTAssertFalse((app.buttons["phone.navigation.quests"].value as? String ?? "").contains("Visitor waiting"))
        XCTAssertFalse(app.descendants(matching: .any)["event.quiet"].exists)
    }

    func testExpiredGrantedRewardOpensFarewellAndReturnRemovesVisitor() {
        launch("farewell")
        let visitor = app.buttons["notice-board.tab-switch.visitor"]
        XCTAssertTrue(visitor.waitForExistence(timeout: 10))
        visitor.tap()
        XCTAssertTrue(app.descendants(matching: .any)["event.board"].waitForExistence(timeout: 5))
        app.buttons["event.continue"].tap()
        let farewell = app.descendants(matching: .any)["event.farewell"]
        XCTAssertTrue(farewell.waitForExistence(timeout: 5))
        farewell.buttons["event.continue"].tap()
        XCTAssertTrue(visitor.waitForNonExistence(timeout: 5))
        XCTAssertTrue(farewell.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["notice-board.achievements"].exists)
        XCTAssertFalse((app.buttons["phone.navigation.quests"].value as? String ?? "").contains("Visitor waiting"))
    }
}
