import XCTest

/// A workout logged here: it is started, made small, and is still going. The
/// sample routine and its answers come from the app's own fixture.
@MainActor
final class IronroadTrainTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        guard let app else { return }
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .portrait }
    }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-train-fixture"]
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tap(_ identifier: String, line: UInt = #line) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 20), identifier, line: line)
        button.tap()
    }

    private func startWorkout() {
        tap("phone.navigation.train")
        tap("train.start")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10), "START did not open the workout")
    }

    func testAWorkoutShrinksAndComesBack() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "The iPad has its own test")
        launch()
        startWorkout()
        tap("train.shrink")
        XCTAssertTrue(element("train.workout").waitForNonExistence(timeout: 10), "The workout did not shrink")
        for (tab, page) in [("home", "phone.home.screen"), ("adventure-log", "phone.adventure-log.screen")] {
            tap("phone.navigation.\(tab)")
            XCTAssertTrue(element(page).waitForExistence(timeout: 10), page)
            XCTAssertTrue(app.buttons["train.bar"].exists, "No bar on \(tab)")
        }
        tap("train.bar")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10), "The bar did not bring the workout back")
        // The whole screen is the workout's: a touch where a tab stands does not reach it.
        app.buttons["phone.navigation.home"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(app.buttons["train.bar"].waitForExistence(timeout: 2), "A touch went through the workout to the tab under it")
    }

    func testLiftingStaysInsideThePage() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        startWorkout()
        let rail = element("phone.navigation.rail")
        XCTAssertTrue(rail.exists)
        XCTAssertGreaterThanOrEqual(element("train.workout").frame.minX, rail.frame.maxX - 1)
        // The first key only wakes the simulator's keyboard.
        app.typeKey("k", modifierFlags: .command)
        app.typeKey("9", modifierFlags: .command)
        XCTAssertTrue(app.buttons["train.bar"].waitForExistence(timeout: 10), "The Log opened without the workout's bar")
        XCTAssertFalse(element("train.workout").exists)
        XCTAssertGreaterThanOrEqual(app.buttons["train.bar"].frame.minX, rail.frame.maxX - 1)
        tap("train.bar")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10))
    }

    func testThePowerCardIsNotOpenedUnderTheWorkout() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only an iPad shows the figures over a workout")
        app = XCUIApplication()
        // Only a board's launch has figures: the other one is not connected.
        app.launchArguments = ["--ironroad-train-state", "PadTrainPortrait"]
        app.launch()
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 20))
        tap("phone.resources.EquipmentWeapon")
        XCTAssertTrue(element("phone.fitness.guide").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["train.bar"].waitForExistence(timeout: 10), "The workout lies on top of the card")
    }
}
