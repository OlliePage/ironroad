import XCTest

@MainActor
final class IronroadWorkoutLoopTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // The isolated smoke profile has no connection or saved workouts.
        // The demo argument opens Skills in the same shell used normally.
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-skills"]
        app.launch()
    }

    override func tearDownWithError() throws {
        // `hasSucceeded` is not final until the run stops, after tearDown.
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Workout loop failure"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        app = nil
    }

    func testEmptyWorkoutLoopUsesTheSameNineTabShell() {
        XCTAssertTrue(element("phone.root").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.skills.screen").isHittable)
        XCTAssertTrue(app.staticTexts["Total level: 15"].exists)
        let tabs = ["skills", "quests", "inventory", "worn-equipment",
                    "map", "home", "adventure-log", "settings", "wiki"]
        XCTAssertEqual(app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "phone.navigation.")).count, tabs.count)
        for tab in tabs {
            XCTAssertTrue(app.buttons["phone.navigation." + tab].isHittable,
                          "The \(tab) tab must remain reachable before the first workout.")
        }
        XCTAssertTrue(element("phone.shell.overlay").exists)
        XCTAssertFalse(element("phone.outcome.banner").exists)
        XCTAssertFalse(element("phone.outcome.level-up.dialog").exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Empty workout loop in the shared nine-tab shell"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testBodyWeightRemainsReachableWithoutAConnection() {
        app.buttons["phone.navigation.settings"].tap()
        XCTAssertTrue(element("phone.settings.screen").waitForExistence(timeout: 5))
        let bodyWeight = app.buttons["phone.settings.body-mass"]
        XCTAssertTrue(bodyWeight.waitForExistence(timeout: 5))
        XCTAssertTrue(bodyWeight.isHittable)
        bodyWeight.tap()
        let form = element("phone.body-mass.screen")
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Waiting for your recorded weight."].exists)
        let kilograms = app.textFields["phone.body-mass.kilograms"]
        XCTAssertTrue(kilograms.waitForExistence(timeout: 5))
        kilograms.tap()
        kilograms.typeText("82.4")
        let done = app.buttons["phone.body-mass.keyboard-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        reveal(element("phone.body-mass.measured-at"), in: form)
        let save = app.buttons["phone.body-mass.save"]
        reveal(save, in: form)
        XCTAssertFalse(save.isEnabled, "A weight cannot be submitted before there is a connection.")
        XCTAssertFalse(element("phone.body-mass.save-status").exists)
        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(element("phone.settings.screen").isHittable)
    }

    func testDiagnosticsBelongInSettingsAndSkillsStayImmersive() {
        app.buttons["phone.navigation.adventure-log"].tap()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.workout.read-status").exists)
        XCTAssertFalse(element("phone.workout.source-status").exists)
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.staticTexts["Total level: 15"].exists)
        XCTAssertFalse(element("phone.workout.last-updated").exists)
        XCTAssertFalse(element("phone.workout.unconnected-sources").exists)
        app.buttons["phone.navigation.settings"].tap()
        let diagnostics = app.buttons["phone.settings.workout-diagnostics"]
        reveal(diagnostics, in: element("phone.settings.screen"))
        diagnostics.tap()
        XCTAssertTrue(element("phone.workout.source-status").waitForExistence(timeout: 5))
    }

    func testNotificationTrayIsReachableFromHomeAndLogAtZero() {
        for tab in ["home", "adventure-log"] {
            app.buttons["phone.navigation." + tab].tap()
            let bell = app.buttons["phone.notifications.bell"]
            XCTAssertTrue(bell.waitForExistence(timeout: 5))
            bell.tap()
            let mark = app.buttons["phone.notifications.mark-all-read"]
            XCTAssertTrue(mark.waitForExistence(timeout: 5))
            XCTAssertFalse(mark.isEnabled)
            XCTAssertFalse(app.buttons["phone.notifications.clear-all"].isEnabled)
            XCTAssertTrue(app.staticTexts["All clear"].exists)
            bell.tap()
            XCTAssertTrue(mark.waitForNonExistence(timeout: 5))
        }
    }

    private func reveal(_ control: XCUIElement, in screen: XCUIElement) {
        for _ in 0..<8 where !control.exists || !control.isHittable { screen.swipeUp() }
        XCTAssertTrue(control.exists && control.isHittable)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
