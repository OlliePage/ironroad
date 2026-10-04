import XCTest

final class IronroadLampRitualTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review",
                               "--ironroad-demo-inventory"]
        app.launch()
        return app
    }

    private func openRitual(_ app: XCUIApplication) {
        let slot = app.descendants(matching: .any).matching(identifier: "phone.inventory.slot.2").firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 10))
        slot.tap()
        app.buttons["phone.inventory.menu.rub"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual"].waitForExistence(timeout: 5))
    }

    func testEarlyReleaseSpendsNothingAndAFullHoldShowsTheResult() {
        let app = launch()
        openRitual(app)
        let tile = app.buttons["phone.lamp.ritual.skill.quads"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        hold.press(forDuration: 0.3)
        XCTAssertFalse(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 2))
        hold.press(forDuration: 1.4)
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
    }

    func testMenuKeepsRubExamineCancel() {
        let app = launch()
        let slot = app.descendants(matching: .any).matching(identifier: "phone.inventory.slot.2").firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 10))
        slot.tap()
        XCTAssertTrue(app.buttons["phone.inventory.menu.rub"].exists)
        XCTAssertTrue(app.buttons["phone.inventory.menu.examine"].exists)
        XCTAssertTrue(app.buttons["phone.inventory.menu.cancel"].exists)
        XCTAssertFalse(app.buttons["phone.inventory.menu.drop"].exists)
    }

    func testResultOffersRubAnotherWhichReturnsToTheChooserAtQuantityOne() {
        let app = launch()
        openRitual(app)
        app.buttons["phone.lamp.ritual.quantity.2"].tap()
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.descendants(matching: .any)["phone.lamp.ritual.hold"].press(forDuration: 1.4)
        let reveal = app.descendants(matching: .any)["phone.lamp.ritual.reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 8))
        reveal.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Quads level 28!"].exists)
        let again = app.buttons["phone.lamp.ritual.rub-another"]
        XCTAssertTrue(again.waitForExistence(timeout: 4))
        again.tap()
        // Rub another re-selects the skill, so the drawer's gain line states the quantity it will spend.
        let oneLamp = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "One Lesser Lamp:")).firstMatch
        XCTAssertTrue(oneLamp.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "2 Lesser Lamps")).firstMatch.exists)
    }

    func testALostReplyKeepsCheckResultAcrossReopenAndCheckingShowsTheQuietDuplicateResult() {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review",
                               "--ironroad-demo-inventory"]
        app.launchEnvironment["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY"] = "1"
        app.launch()
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.descendants(matching: .any)["phone.lamp.ritual.hold"].press(forDuration: 1.4)
        let check = app.buttons["phone.lamp.ritual.check-result"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["phone.lamp.ritual.skill.quads"].exists)
        app.buttons["phone.lamp.ritual.done"].tap()
        openRitual(app)
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        check.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Quads, now level 28"].exists)
        XCTAssertTrue(app.staticTexts["Your earlier rub had landed."].exists)
        XCTAssertFalse(app.staticTexts["Quads level 28!"].exists)
    }
}
