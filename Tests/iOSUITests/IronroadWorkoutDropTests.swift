import XCTest

/// Real touches on the workout log's drop strip, through the DEBUG demo
/// launch (fixed demo workouts, no server). The strip is the navigation
/// link's sibling inside one List row, which is exactly where a List can
/// swallow a tap or route it to the wrong control.
@MainActor
final class IronroadWorkoutDropTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Smoke mode keeps the app's own connection, notifications and
        // networking out of it; the demo argument replaces the root with the
        // log fed by fixed data.
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-drop-log"]
        app.launch()
    }

    override func tearDownWithError() throws {
        // `hasSucceeded` is not final until the run stops, after tearDown.
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Failed interaction hierarchy"; tree.lifetime = .keepAlways; add(tree)
        }
        app.terminate()
        app = nil
    }

    func testTappingTheDropOpensItAndTheRowStillNavigates() {
        let drop = app.buttons["phone.workout.drop.demo-legs"]
        XCTAssertTrue(drop.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(drop.isHittable)
        XCTAssertFalse(app.buttons["phone.workout.drop.demo-push"].exists,
                       "An already-opened drop must not sit on its row.")
        XCTAssertFalse(app.staticTexts["LESSER LAMP"].exists,
                       "An unopened drop must not reveal what is inside.")
        capture("01-unopened-drop-on-row")

        drop.tap()
        let page = app.descendants(matching: .any).matching(identifier: "phone.adventure-log.drop").firstMatch
        let open = app.buttons["phone.outcome.sealed-reward.open"]
        XCTAssertTrue(page.waitForExistence(timeout: 5), "Tapping the strip must show the drop, not the row.")
        XCTAssertTrue(open.waitForExistence(timeout: 5), "The drop arrives sealed.")
        XCTAssertFalse(app.staticTexts["LESSER LAMP"].exists, "A sealed drop must not name what is inside.")
        XCTAssertFalse(drop.isHittable, "The log under the panel takes no touches.")
        capture("02-sealed-drop-in-panel")

        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertTrue(drop.isHittable, "Looking at a sealed drop does not open it.")

        drop.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(app.staticTexts["LESSER LAMP"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["IRON FRAME FRAGMENT"].exists)
        XCTAssertTrue(app.staticTexts["Added to your inventory."].exists)
        capture("03-opened-drop-in-panel")

        app.buttons["phone.outcome.reward-done"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["phone.workout.drop.demo-legs"].exists,
                       "An opened drop leaves its row.")

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Leg day")).firstMatch
        XCTAssertTrue(row.isHittable)
        row.tap()
        XCTAssertTrue(app.navigationBars["Workout"].waitForExistence(timeout: 5),
                      "The rest of the row must still open the workout.")
    }

    /// A run kept inside a workout has no row of its own, so what it won waits
    /// on the workout's.
    func testAWorkoutsRowOffersTheChestItsRunWon() {
        let drop = app.buttons["phone.workout.drop.demo-full"]
        XCTAssertTrue(drop.waitForExistence(timeout: 10), app.debugDescription)
        drop.tap()
        let open = app.buttons["phone.outcome.sealed-reward.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), "The drop arrives sealed.")
        open.tap()
        XCTAssertTrue(app.staticTexts["MOOR PALETTE FRAGMENT"].waitForExistence(timeout: 5),
                      "The run's chest, not the one its workout already opened.")
        capture("05-run-chest-opened-from-its-workout")
        app.buttons["phone.outcome.reward-done"].tap()
        XCTAssertTrue(drop.waitForNonExistence(timeout: 5), "An opened drop leaves the row.")
    }

    func testGoingBackWhileAChestOpensStillShowsWhatWasInside() {
        app.terminate()
        app.launchArguments.append("--ironroad-demo-drop-delay=5")
        app.launch()
        let drop = app.buttons["phone.workout.drop.demo-legs"]
        XCTAssertTrue(drop.waitForExistence(timeout: 10))
        drop.tap()
        let page = app.descendants(matching: .any).matching(identifier: "phone.adventure-log.drop").firstMatch
        let open = app.buttons["phone.outcome.sealed-reward.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 3), "Back leaves at once.")

        // The server opens the drop all the same, and the row lets go of it, so
        // this is the only time the player is shown what they were given.
        XCTAssertTrue(page.waitForExistence(timeout: 15), "The answer brings the chest back.")
        XCTAssertTrue(app.staticTexts["LESSER LAMP"].waitForExistence(timeout: 5))
        capture("04-opened-after-going-back")
        app.buttons["phone.outcome.reward-done"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertFalse(drop.exists, "An opened drop leaves its row.")
    }

    /// The same, with another chest looked at in the meantime: the first one's
    /// contents wait until that one is put away.
    func testLookingAtAnotherChestDoesNotHideWhatWasInTheFirst() {
        app.terminate()
        app.launchArguments.append("--ironroad-demo-drop-delay=10")
        app.launch()
        let first = app.buttons["phone.workout.drop.demo-legs"]
        let second = app.buttons["phone.workout.drop.demo-full"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        let page = app.descendants(matching: .any).matching(identifier: "phone.adventure-log.drop").firstMatch
        let open = app.buttons["phone.outcome.sealed-reward.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 3))
        second.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5), "The second chest is still shut.")

        XCTAssertTrue(first.waitForNonExistence(timeout: 20), "The first chest's answer takes it off its row.")
        XCTAssertTrue(open.exists, "It does not take the place of the chest on show.")
        app.buttons["phone.panel.back"].tap()
        XCTAssertTrue(app.staticTexts["LESSER LAMP"].waitForExistence(timeout: 5),
                      "The player is never shown what the first chest held.")
        capture("06-first-chest-shown-after-the-second")
        app.buttons["phone.outcome.reward-done"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertTrue(second.exists, "The second chest is still there to open.")
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "workout-drop-\(name)"; shot.lifetime = .keepAlways; add(shot)
    }
}
