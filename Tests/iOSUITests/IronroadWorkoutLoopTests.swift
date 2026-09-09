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
        if testRun?.hasSucceeded == false {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Workout loop failure"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        app = nil
    }

    func testEmptyWorkoutLoopUsesTheSameEightTabShell() {
        XCTAssertTrue(element("phone.root").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.skills.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.skills.screen").isHittable)
        XCTAssertTrue(app.staticTexts["TOTAL LEVEL 15"].exists)
        let tabs = ["skills", "quests", "inventory", "worn-equipment",
                    "map", "home", "adventure-log", "settings"]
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
        shot.name = "Empty workout loop in the shared eight-tab shell"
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
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("phone.settings.screen").isHittable)
    }

    func testAdventureLogSeparatesSourceStatusFromLocalProgressReads() {
        app.buttons["phone.navigation.adventure-log"].tap()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@", "ADVENTURE LOG, 0 entries")).firstMatch.exists)
        XCTAssertTrue(element("phone.workout.read-status").exists)
        XCTAssertTrue(app.staticTexts["Waiting for your workout progress."].exists)
        XCTAssertFalse(element("phone.workout.last-updated").exists)
        XCTAssertTrue(element("phone.workout.source-status").waitForExistence(timeout: 5),
                      "The log must explain Hevy status separately from the phone's progress reads.")
        XCTAssertTrue(app.staticTexts["Connect Ironroad in Settings to read source status."].exists)
        XCTAssertFalse(app.staticTexts["Hevy check complete"].exists)
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.staticTexts["TOTAL LEVEL 15"].exists)
    }

    func testOutcomeInboxIsReachableFromHomeAndLogAtZero() {
        app.buttons["phone.navigation.adventure-log"].tap()
        let log = element("phone.adventure-log.screen")
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        let logInbox = app.buttons["phone.adventure-log.outcomes"]
        reveal(logInbox, in: log)
        XCTAssertEqual(logInbox.value as? String, "0 unseen results")
        app.buttons["phone.navigation.home"].tap()
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 5))
        let homeInbox = app.buttons["phone.home.outcomes"]
        XCTAssertTrue(homeInbox.waitForExistence(timeout: 5))
        XCTAssertEqual(homeInbox.value as? String, "0 unseen results")
        homeInbox.tap()
        XCTAssertTrue(element("phone.outcome.inbox").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Add an HTTPS server address and read key in Settings."]
            .waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.outcome.detail").exists)
        // The empty inbox remains a useful path to the existing log, even
        // before connection setup can read any server results.
        app.navigationBars["Workout Updates"].buttons["Adventure Log"].tap()
        XCTAssertTrue(element("phone.outcome.inbox").waitForNonExistence(timeout: 5))
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        reveal(logInbox, in: log)
        logInbox.tap()
        XCTAssertTrue(element("phone.outcome.inbox").waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.outcome.detail").exists)
        app.navigationBars["Workout Updates"].buttons["Close"].tap()
        XCTAssertTrue(element("phone.outcome.inbox").waitForNonExistence(timeout: 5))
        XCTAssertTrue(log.isHittable)
    }

    private func reveal(_ control: XCUIElement, in screen: XCUIElement) {
        for _ in 0..<8 where !control.exists || !control.isHittable { screen.swipeUp() }
        XCTAssertTrue(control.exists && control.isHittable)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
