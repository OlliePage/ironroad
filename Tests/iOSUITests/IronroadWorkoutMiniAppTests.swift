import XCTest

@MainActor
final class IronroadWorkoutMiniAppTests: XCTestCase {
    private var app: XCUIApplication!
    private var preferenceSuite: String!

    override func setUpWithError() throws {
        continueAfterFailure = false
        preferenceSuite = "uk.co.ollie.ironroad.ui-smoke.experience.\(UUID().uuidString)"
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-workouts"]
        app.launchEnvironment["IRONROAD_UI_EXPERIENCE_SUITE"] = preferenceSuite
        app.launch()
    }

    override func tearDownWithError() throws {
        if testRun?.hasSucceeded == false {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Workout mini-app failure"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        app = nil
    }

    func testWorkoutsStartsAtStatsAndKeepsThreeDestinationsReachable() {
        XCTAssertTrue(element("phone.workout.root").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.skills.screen").isHittable)
        XCTAssertTrue(app.staticTexts["TOTAL LEVEL 15"].exists)
        XCTAssertFalse(element("phone.map.screen").exists)
        XCTAssertFalse(app.buttons["phone.skills.open-worn-equipment"].exists)
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(element("phone.skills.screen").isHittable)
        app.buttons["phone.navigation.adventure-log"].tap()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["NO WORKOUTS YET"].exists)
        app.buttons["phone.navigation.settings"].tap()
        XCTAssertTrue(element("phone.settings.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(app.segmentedControls["phone.settings.experience"].exists)
        XCTAssertFalse(app.staticTexts["Energy"].exists)
        app.buttons["phone.settings.close"].tap()
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 5))
        app.buttons["phone.skills.chest"].tap()
        XCTAssertTrue(element("phone.skill.chest.detail").waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("phone.skills.screen").isHittable)
    }

    func testExperienceChoicePersistsWithoutSavingAConnection() {
        app.buttons["phone.navigation.settings"].tap()
        let picker = app.segmentedControls["phone.settings.experience"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.buttons["Journey"].tap()
        XCTAssertTrue(element("phone.map.screen").waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["--ironroad-ui-smoke"]
        app.launch()
        XCTAssertTrue(element("phone.map.screen").waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.workout.root").exists)
        app.buttons["phone.navigation.settings"].tap()
        app.segmentedControls["phone.settings.experience"].buttons["Workouts"].tap()
        XCTAssertTrue(element("phone.workout.root").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.skills.screen").isHittable)
        app.terminate()
        app.launch()
        XCTAssertTrue(element("phone.workout.root").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.skills.screen").isHittable)
    }

    func testWorkoutsExplainsSourceStatusSeparatelyFromStatsReads() {
        app.buttons["phone.navigation.adventure-log"].tap()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.workout.source-status").waitForExistence(timeout: 5),
                      "Workouts must explain Hevy source status independently of the phone's successful progress reads.")
        XCTAssertTrue(app.staticTexts["Connect Ironroad in Settings to read source status."].exists)
        XCTAssertFalse(app.staticTexts["Hevy check complete"].exists)
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.staticTexts["TOTAL LEVEL 15"].exists)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
