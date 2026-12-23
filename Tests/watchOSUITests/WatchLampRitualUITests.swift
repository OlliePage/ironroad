import XCTest

/// Presses a lamp on the Watch, whose hold has a gesture of its own. The app
/// can be told to stop 0.3 seconds into every press, or to draw slowly.
@MainActor
final class WatchLampRitualUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The review bag puts the Lesser Lamp in the first space.
    private func openRitual(freezingEachPressFor freeze: TimeInterval? = nil,
                            drawingEachStepFor slow: TimeInterval? = nil) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        app.launchArguments = ["--watch-master-proof", "inventory", "--watch-lamp-ritual-review"]
        if let freeze { app.launchEnvironment["IRONROAD_LAMP_REVIEW_FREEZE"] = String(freeze) }
        if let slow { app.launchEnvironment["IRONROAD_LAMP_REVIEW_SLOW"] = String(slow) }
        app.launch()
        let slot = app.descendants(matching: .any)["watch.inventory.slot.0"].firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 30))
        slot.tap()
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×3"].waitForExistence(timeout: 10))
        XCTAssertTrue(hold(app).waitForExistence(timeout: 10))
        return app
    }

    private func hold(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["watch.lamp.hold"].firstMatch
    }

    private func reward(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["watch.lamp.reward"].firstMatch
    }

    func testAShortPressSpendsNothingAndAFullHoldSpendsTheLamp() {
        let app = openRitual()
        hold(app).press(forDuration: 0.3)
        XCTAssertFalse(reward(app).waitForExistence(timeout: 3))
        hold(app).press(forDuration: 3)
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
    }

    /// Each step of the hold takes three frames to draw, as in an app that is hot
    /// or busy. It must still hear the finger lift.
    func testAShortPressInASlowAppSpendsNothingAndAFullHoldStillDoes() {
        let app = openRitual(drawingEachStepFor: 0.05)
        hold(app).press(forDuration: 0.3)
        XCTAssertFalse(reward(app).waitForExistence(timeout: 3))
        XCTAssertTrue(hold(app).exists, "The lamp was spent by a short press")
        hold(app).press(forDuration: 4)
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
    }

    /// Sliding the finger away is how a player changes their mind mid-hold.
    func testSlidingOffTheButtonSpendsNothing() {
        let app = openRitual()
        let finger = hold(app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        finger.press(forDuration: 0.3, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: -100)),
                     withVelocity: .fast, thenHoldForDuration: 3)
        XCTAssertFalse(reward(app).waitForExistence(timeout: 3))
        XCTAssertTrue(hold(app).exists, "The lamp was spent by a finger that had left the button")
        // The next press starts afresh.
        hold(app).press(forDuration: 3)
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
    }

    /// "Rub" invites a finger to move along the button. While it stays on the
    /// button that is a hold like any other, and lifting it early still cancels.
    func testRubbingAlongTheButtonIsStillAHold() {
        let app = openRitual()
        let finger = hold(app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let along = finger.withOffset(CGVector(dx: 50, dy: 0))
        finger.press(forDuration: 0.3, thenDragTo: along, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertFalse(reward(app).waitForExistence(timeout: 3))
        XCTAssertTrue(hold(app).exists, "The lamp was spent by a short rub")
        finger.press(forDuration: 0.3, thenDragTo: along, withVelocity: .fast, thenHoldForDuration: 3)
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
    }

    /// The finger stays down, so the lamp is still rubbed, only a little later.
    func testAHoldThroughAFreezeStillSpendsTheLamp() {
        let app = openRitual(freezingEachPressFor: 0.9)
        hold(app).press(forDuration: 4)
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
    }

    /// The finger lifts while the app stands still, so the app hears of it only
    /// after a second has gone by.
    func testATapDuringAFreezeSpendsNothing() {
        let app = openRitual(freezingEachPressFor: 1.2)
        hold(app).press(forDuration: 0.6)
        XCTAssertFalse(reward(app).waitForExistence(timeout: 4))
        XCTAssertTrue(hold(app).exists, "The lamp was spent by a tap")
    }
}
