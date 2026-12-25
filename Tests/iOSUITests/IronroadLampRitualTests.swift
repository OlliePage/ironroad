import XCTest

final class IronroadLampRitualTests: XCTestCase {
    private func launch(freezingEachPressFor freeze: TimeInterval? = nil,
                        drawingEachStepFor slow: TimeInterval? = nil,
                        environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review",
                               "--ironroad-demo-inventory"]
        app.launchEnvironment = environment
        if let freeze { app.launchEnvironment["IRONROAD_LAMP_REVIEW_FREEZE"] = String(freeze) }
        if let slow { app.launchEnvironment["IRONROAD_LAMP_REVIEW_SLOW"] = String(slow) }
        app.launch()
        return app
    }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// Review launches clear the saved slot order, so the review inventory's
    /// Lesser Lamp is always slot 2.
    private func lesserLampSlot(_ app: XCUIApplication) -> XCUIElement {
        let slot = app.descendants(matching: .any).matching(identifier: "phone.inventory.slot.2").firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 10))
        return slot
    }

    /// Opens the ritual from slot 2 and stops the test unless it is the Lesser
    /// Lamp's, so a moved slot can never rub a different lamp.
    private func openRitual(_ app: XCUIApplication) {
        lesserLampSlot(app).tap()
        app.buttons["phone.inventory.menu.rub"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Lesser Lamp"].waitForExistence(timeout: 2),
                      "Slot 2 opened another item's ritual, not the Lesser Lamp: the review slot order was not reset")
    }

    /// The app counts at most a fifth of a second for each frame it draws, so
    /// a busy Mac that draws few of them needs a longer press.
    private static let fullHold: TimeInterval = 3

    func testEarlyReleaseSpendsNothingAndAFullHoldShowsTheResult() {
        let app = launch()
        openRitual(app)
        let tile = app.buttons["phone.lamp.ritual.skill.quads"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        hold.press(forDuration: 0.3)
        // The reveal comes first and plays for three seconds, so the result alone would come too late.
        XCTAssertFalse(app.descendants(matching: .any)["phone.lamp.ritual.reveal"].waitForExistence(timeout: 2))
        hold.press(forDuration: Self.fullHold)
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
    }

    private func froze(_ app: XCUIApplication) -> Bool { app.staticTexts["lamp.review.froze"].exists }

    /// The app stops early in the press, for most of a second. The finger stays
    /// down, so the lamp is still rubbed, only a little later.
    func testAHoldThroughAFreezeStillRubsTheLamp() {
        let app = launch(freezingEachPressFor: 0.9)
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        hold.press(forDuration: Self.fullHold + 1)
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        XCTAssertTrue(froze(app), "The app never stood still, so this proves nothing")
    }

    /// The finger lifts while the app stands still, so the app hears of it only
    /// after a second has gone by.
    func testATapDuringAFreezeSpendsNothing() {
        let app = launch(freezingEachPressFor: 1.2)
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        hold.press(forDuration: 0.6)
        XCTAssertFalse(app.descendants(matching: .any)["phone.lamp.ritual.reveal"].waitForExistence(timeout: 2))
        XCTAssertTrue(hold.exists, "The lamp was spent by a tap")
        XCTAssertTrue(froze(app), "The app never stood still, so this proves nothing")
    }

    /// Each step of the hold takes three frames to draw, as in an app that is hot
    /// or busy. It must still hear the finger lift.
    func testAShortPressInASlowAppSpendsNothingAndAFullHoldStillDoes() {
        let app = launch(drawingEachStepFor: 0.05)
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        hold.press(forDuration: 0.3)
        XCTAssertFalse(app.descendants(matching: .any)["phone.lamp.ritual.reveal"].waitForExistence(timeout: 2))
        XCTAssertTrue(hold.exists, "The lamp was spent by a short press")
        hold.press(forDuration: Self.fullHold + 1)
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
    }

    /// Sliding the finger away is how a player changes their mind mid-hold.
    func testSlidingOffTheButtonSpendsNothing() {
        let app = launch()
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        let finger = hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        finger.press(forDuration: 0.3, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: -300)),
                     withVelocity: .fast, thenHoldForDuration: Self.fullHold)
        XCTAssertFalse(app.descendants(matching: .any)["phone.lamp.ritual.reveal"].waitForExistence(timeout: 2))
        XCTAssertTrue(hold.exists, "The lamp was spent by a finger that had left the button")
        // The next press starts afresh.
        hold.press(forDuration: Self.fullHold)
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
    }

    /// "Rub" invites a finger to move along the button. While it stays on the
    /// button that is a hold like any other, and lifting it early still cancels.
    func testRubbingAlongTheButtonIsStillAHold() {
        let app = launch()
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        let finger = hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let along = finger.withOffset(CGVector(dx: 100, dy: 0))
        finger.press(forDuration: 0.3, thenDragTo: along, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertFalse(app.descendants(matching: .any)["phone.lamp.ritual.reveal"].waitForExistence(timeout: 2))
        XCTAssertTrue(hold.exists, "The lamp was spent by a short rub")
        finger.press(forDuration: 0.3, thenDragTo: along, withVelocity: .fast, thenHoldForDuration: Self.fullHold)
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
    }

    /// The other skills' rows are hidden behind the drawer, not gone. If a touch
    /// beside the button chose one of them, the next full hold would spend the
    /// lamp on a skill the player never picked.
    func testTouchesOnTheDrawerNeverChooseTheSkillHiddenBehindIt() {
        continueAfterFailure = true
        let app = launch()
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.chest"].tap()
        let drawer = app.descendants(matching: .any)["phone.lamp.ritual.drawer"]
        let skill = app.staticTexts["phone.lamp.ritual.drawer.skill"]
        XCTAssertTrue(skill.waitForExistence(timeout: 5))
        XCTAssertEqual(skill.label, "Chest")
        let height = drawer.frame.height
        // The button is 51 points high and ends 16 above the drawer's lower edge.
        for (place, x, up) in [("in the top right corner", 0.95, height - 26), ("beside the skill's name", 0.75, height - 56),
                               ("just above the button", 0.5, 77), ("just below the button", 0.5, 8)] {
            let chosen = skill.label
            drawer.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 1)).withOffset(CGVector(dx: 0, dy: -up)).tap()
            XCTAssertEqual(skill.label, chosen, "A touch \(place) changed the skill")
        }
        // The grid goes on below the drawer, under the home bar.
        let chosen = skill.label
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: -15)).tap()
        XCTAssertEqual(skill.label, chosen, "A touch under the home bar changed the skill")
    }

    /// Chest is two Lesser Lamps short of 99, so three do not fit. The drawer
    /// has to say so, and its button must not fill up for nothing.
    func testASkillThatCannotTakeTheLampsSaysSoAndItsButtonRests() {
        // Two halves, the words and the button, and each should report for itself.
        continueAfterFailure = true
        // The app marks a press that its button takes, by the short freeze ordered here.
        let app = launch(freezingEachPressFor: 0.1, environment: ["IRONROAD_LAMP_REVIEW_NEAR_99": "1"])
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.chest"].tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        app.buttons["phone.lamp.ritual.quantity.3"].tap()
        XCTAssertTrue(app.staticTexts["Level 98 · only 2 can be rubbed here"].waitForExistence(timeout: 4))
        hold.press(forDuration: Self.fullHold)
        XCTAssertFalse(app.descendants(matching: .any)["phone.lamp.ritual.reveal"].waitForExistence(timeout: 2))
        XCTAssertFalse(froze(app), "The button took the press, so it filled up for nothing")
        app.buttons["phone.lamp.ritual.quantity.2"].tap()
        hold.press(forDuration: Self.fullHold)
        XCTAssertTrue(froze(app), "Nothing marks a press, so the check above proves nothing")
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Chest level 99!"].exists)
        XCTAssertTrue(app.staticTexts["Level 99"].waitForExistence(timeout: 8), "The bar with the new level never came")
        XCTAssertFalse(app.staticTexts["Level 100"].exists, "There is no level 100")
    }

    /// The same with the number picked first. The skill's tile has to open all the
    /// same, or nothing on the page says why it does not react.
    func testANumberPickedFirstStillSaysHowManyLampsFit() {
        let app = launch(environment: ["IRONROAD_LAMP_REVIEW_NEAR_99": "1"])
        openRitual(app)
        let three = app.buttons["phone.lamp.ritual.quantity.3"]
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        three.tap()
        app.buttons["phone.lamp.ritual.skill.chest"].tap()
        XCTAssertTrue(app.staticTexts["Level 98 · only 2 can be rubbed here"].waitForExistence(timeout: 5))
    }

    /// On a short iPhone the chosen row lies behind the drawer, so its handle is
    /// the way back to the other skills.
    func testTheDrawersHandleGoesBackToTheSkills() {
        let app = launch()
        openRitual(app)
        let drawer = app.descendants(matching: .any)["phone.lamp.ritual.drawer"]
        let handle = drawer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 12))
        for pulls in [false, true] {
            app.buttons["phone.lamp.ritual.skill.chest"].tap()
            XCTAssertTrue(drawer.waitForExistence(timeout: 5))
            if pulls {
                handle.press(forDuration: 0.1, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: 90)))
            } else {
                handle.tap()
            }
            XCTAssertTrue(app.staticTexts["Where should the light go?"].waitForExistence(timeout: 4),
                          pulls ? "Pulling the handle down left the drawer open" : "Tapping the handle left the drawer open")
            XCTAssertFalse(drawer.exists)
        }
    }

    func testMenuKeepsRubExamineCancel() {
        let app = launch()
        lesserLampSlot(app).tap()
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
        // The reveal starts when the hold is full and plays for three seconds.
        // A longer press would eat into it, and a tap skips it only while it plays.
        app.descendants(matching: .any)["phone.lamp.ritual.hold"].press(forDuration: 1.6)
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.reveal"].waitForExistence(timeout: 8))
        // On a busy Mac it can be over before the finger lands, so the tap goes to the page, not to it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Quads level 28!"].exists)
        let again = app.buttons["phone.lamp.ritual.rub-another"]
        XCTAssertTrue(again.waitForExistence(timeout: 4))
        again.tap()
        // Rub another re-selects the skill, so the drawer's gain line states the quantity it will spend.
        let oneLamp = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "One Lesser Lamp:")).firstMatch
        XCTAssertTrue(oneLamp.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "2 Lesser Lamps")).firstMatch.exists)
        assertItsRowIsOnShow("quads", app)
    }

    /// With a skill chosen only one row of the grid shows, just under the number chips.
    private func assertItsRowIsOnShow(_ skill: String, _ app: XCUIApplication, line: UInt = #line) {
        let row = app.buttons["phone.lamp.ritual.skill.\(skill)"]
        XCTAssertTrue(row.waitForExistence(timeout: 2), "The grid came back without the chosen skill's row", line: line)
        // About 45 when the row is where it belongs. The rows are 114 apart.
        let gap = row.frame.minY - app.buttons["phone.lamp.ritual.quantity.1"].frame.maxY
        XCTAssertTrue((30..<70).contains(gap), "Another skill's row is on show: this one starts at \(gap)", line: line)
    }

    /// The same for the last row of the grid, which is not there yet when the
    /// page comes back.
    func testUseAnotherLampComesBackToARowFurtherDown() {
        let app = launch()
        openRitual(app)
        let tile = app.buttons["phone.lamp.ritual.skill.prayer"]
        XCTAssertTrue(app.buttons["phone.lamp.ritual.skill.quads"].waitForExistence(timeout: 5))
        // The grid makes a row only when it comes near the screen.
        for _ in 0..<4 where !tile.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65)))
        }
        tile.tap()
        app.descendants(matching: .any)["phone.lamp.ritual.hold"].press(forDuration: Self.fullHold)
        let again = app.buttons["phone.lamp.ritual.rub-another"]
        XCTAssertTrue(again.waitForExistence(timeout: 12))
        again.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.drawer"].waitForExistence(timeout: 4))
        assertItsRowIsOnShow("prayer", app)
    }

    func testALostReplyKeepsCheckResultAcrossReopenAndCheckingShowsTheQuietDuplicateResult() {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review",
                               "--ironroad-demo-inventory"]
        app.launchEnvironment["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY"] = "1"
        app.launch()
        openRitual(app)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.descendants(matching: .any)["phone.lamp.ritual.hold"].press(forDuration: Self.fullHold)
        let check = app.buttons["phone.lamp.ritual.check-result"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["phone.lamp.ritual.skill.quads"].exists)
        app.buttons["phone.lamp.ritual.done"].tap()
        openRitual(app)
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        check.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Quads is now level 28"].exists)
        XCTAssertTrue(app.staticTexts["Your earlier rub had landed."].exists)
        XCTAssertFalse(app.staticTexts["Quads level 28!"].exists)
    }
}
