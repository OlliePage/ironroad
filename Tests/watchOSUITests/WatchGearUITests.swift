import XCTest

/// Puts a piece on and takes it off from the Watch, and drinks a shake, on a
/// server that keeps what is held and worn.
@MainActor
final class WatchGearUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func open(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        app.launchArguments = ["--watch-master-proof", screen]
        app.launch()
        return app
    }

    private func button(_ title: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'watch.gear.button' AND label == %@", title)).firstMatch
    }

    /// Brings it into view first: on the small Watch the button starts below the fold.
    private func tap(_ element: XCUIElement, _ app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 30))
        for _ in 0..<6 where !element.isHittable { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
        element.tap()
    }

    func testAPieceGoesOnAndComesOffAgain() {
        let app = open("gear-wear")
        tap(button("Wear", app), app)
        XCTAssertTrue(button("Take off", app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Equipped"].exists)
        tap(button("Take off", app), app)
        XCTAssertTrue(button("Wear", app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["1 in inventory"].exists)
    }

    /// The row that opened the page goes when its piece is taken off. The page stays.
    func testAPieceOpenedFromEquipmentComesOffAndItsPageStays() {
        let app = open("gear-equipment")
        let slot = app.buttons["watch.equipment.slot.head"].firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 30))
        slot.tap()
        tap(app.buttons["watch.equipment.worn.head"].firstMatch, app)
        tap(button("Take off", app), app)
        XCTAssertTrue(button("Wear", app).waitForExistence(timeout: 20))
    }

    func testAShakeIsDrunkAndItsPageSaysWhatItDid() {
        let app = open("gear-drink")
        tap(button("Drink", app), app)
        let note = app.staticTexts.matching(identifier: "watch.gear.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 20))
        XCTAssertEqual(note.label, "You drink the creatine shake. Your next lifting XP is 10% higher.")
        XCTAssertFalse(button("Drink", app).exists)
    }
}
