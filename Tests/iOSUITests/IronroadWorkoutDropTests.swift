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
        XCTAssertFalse(element(labelBeginningWith: "Lesser Lamp").exists,
                       "An unopened drop must not reveal what is inside.")
        capture("01-unopened-drop-on-row")

        drop.tap()
        let result = app.descendants(matching: .any).matching(identifier: "phone.workout.drop.result").firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), "Tapping the strip must open the drop, not the row.")
        XCTAssertTrue(element(labelBeginningWith: "Lesser Lamp").waitForExistence(timeout: 5))
        XCTAssertTrue(element(labelBeginningWith: "Iron Frame Fragment").exists)
        XCTAssertTrue(app.staticTexts["Added to your inventory."].exists)
        capture("02-opened-drop-sheet")

        app.buttons["phone.workout.drop.result.done"].tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["phone.workout.drop.demo-legs"].exists,
                       "An opened drop leaves its row.")

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Leg day")).firstMatch
        XCTAssertTrue(row.isHittable)
        row.tap()
        XCTAssertTrue(app.navigationBars["Workout"].waitForExistence(timeout: 5),
                      "The rest of the row must still open the workout.")
    }

    private func element(labelBeginningWith prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "workout-drop-\(name)"; shot.lifetime = .keepAlways; add(shot)
    }
}
