import XCTest

/// Presses a lamp on the Watch, whose hold has a gesture of its own. The app
/// can be told to stop early in every press, or to draw slowly.
@MainActor
final class WatchLampRitualUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The review bag puts the Lesser Lamp in the first space.
    private func openRitual(freezingEachPressFor freeze: TimeInterval? = nil,
                            drawingEachStepFor slow: TimeInterval? = nil,
                            notSent: String? = nil, environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        app.launchArguments = ["--watch-master-proof", "inventory", "--watch-lamp-ritual-review"]
        app.launchEnvironment = environment
        if let notSent { app.launchEnvironment["IRONROAD_LAMP_REVIEW_NOT_SENT"] = notSent }
        if let freeze { app.launchEnvironment["IRONROAD_LAMP_REVIEW_FREEZE"] = String(freeze) }
        if let slow { app.launchEnvironment["IRONROAD_LAMP_REVIEW_SLOW"] = String(slow) }
        app.launch()
        let slot = app.descendants(matching: .any)["watch.inventory.slot.0"].firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 30))
        slot.tap()
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×\(environment["IRONROAD_LAMP_REVIEW_HELD"] ?? "3")"].waitForExistence(timeout: 10))
        XCTAssertTrue(hold(app).waitForExistence(timeout: 10))
        return app
    }

    private func hold(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["watch.lamp.hold"].firstMatch
    }

    private func reward(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["watch.lamp.reward"].firstMatch
    }

    /// Turns the crown until the card names the skill, one card at a time. How
    /// much of a turn that takes is the system's business, so this finds the
    /// smallest turn that changes the card, and that one cannot skip any.
    private func turnCrown(to skill: String, _ app: XCUIApplication) {
        let card = app.staticTexts.matching(identifier: "watch.lamp.card").firstMatch
        let wanted = app.staticTexts[skill]
        func changesTheCard(_ turn: Double) -> Bool {
            let before = card.label
            XCUIDevice.shared.rotateDigitalCrown(delta: turn)
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: card)
            // The wait looks once a second, so a card that changed late needs a last look.
            return XCTWaiter().wait(for: [changed], timeout: 1.5) == .completed || card.label != before
        }
        var step: Double?
        for turn in [0.02, 0.035, 0.06, 0.1, 0.17, 0.3, 0.5, 0.8] where step == nil && !wanted.exists {
            step = [turn, -turn].first(where: changesTheCard)
        }
        for turn in [step, step.map { -$0 }].compactMap({ $0 }) {
            while !wanted.exists, changesTheCard(turn) {}
        }
        XCTAssertTrue(wanted.waitForExistence(timeout: 5), "The crown did not reach \(skill)")
    }

    /// Holds until the lamp has been sent, for a rub whose answer takes its time.
    private func sendTheLamp(_ app: XCUIApplication) {
        hold(app).press(forDuration: 3)
        XCTAssertTrue(app.staticTexts["Rubbing…"].waitForExistence(timeout: 5), "The lamp was never sent")
    }

    private static let answersOnTap = ["IRONROAD_LAMP_REVIEW_ANSWERS_ON_TAP": "1"]
    private func letTheServerAnswer(_ app: XCUIApplication) {
        let answer = app.buttons["lamp.review.answer"].firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 10), "No lamp is waiting for an answer")
        answer.tap()
    }

    func testAShortPressSpendsNothingAndAFullHoldSpendsTheLamp() {
        let app = openRitual()
        hold(app).press(forDuration: 0.3)
        XCTAssertFalse(reward(app).waitForExistence(timeout: 3))
        hold(app).press(forDuration: 3)
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Quads reached level 28"].exists, "The lamp went to another skill")
    }

    /// There is no signal, so the lamp is kept, and a workout arrives in the
    /// meantime: Hamstrings is now a lamp short of its next level and comes
    /// second. The card has to go on naming the skill the player turned to.
    func testTheCardKeepsItsSkillWhenNewXPBringsAnotherForward() {
        let app = openRitual(notSent: "noSignal", environment: ["IRONROAD_LAMP_REVIEW_NEW_XP": "1"])
        turnCrown(to: "Back 29", app)
        hold(app).press(forDuration: 3)
        let again = app.descendants(matching: .any)["watch.lamp.not-sent"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        again.tap()
        XCTAssertTrue(hold(app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Back 29"].waitForExistence(timeout: 5), "The card names another skill")
        turnCrown(to: "Hamstrings 20", app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "level up!")).firstMatch.exists,
                      "No workout arrived, so nothing could have moved")
    }

    /// The first rub is lost on its way, and Check result sends it again. The
    /// next card has to show the level it reached, not the one it started from.
    func testAfterCheckResultTheNextCardShowsTheLevelReached() {
        let app = openRitual(environment: ["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY": "1"])
        hold(app).press(forDuration: 3)
        let check = app.descendants(matching: .any)["watch.lamp.check-result"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        check.tap()
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
        XCTAssertTrue(another(app).waitForExistence(timeout: 10))
        another(app).tap()
        XCTAssertTrue(hold(app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×2"].exists, "The lamp just used is still counted")
        XCTAssertFalse(app.staticTexts["Quads 27"].exists, "The card promises a level that has been reached")
        turnCrown(to: "Quads 28", app)
    }

    /// Whatever stops a rub, the page says what to do about it and leads back to the lamp.
    func testEveryReasonIsShownWithAWayBackToTheLamp() {
        for (reason, words) in [
            ("noKey", "Open Ironroad on your iPhone once, then try again."),
            ("notPossible", "This Watch can't do that. Use Ironroad on your iPhone."),
            ("changesOff", "Changes from this Watch are off. Turn them on in Ironroad Settings on your iPhone."),
            ("notAllowed", "This Watch can't do that. Use Ironroad on your iPhone."),
            ("noSignal", "No signal. Try again when this Watch is online."),
            ("unreachable", "Can't reach Ironroad. Nothing was sent; try again."),
            ("refused", nil),
        ] as [(String, String?)] {
            let app = openRitual(notSent: reason)
            hold(app).press(forDuration: 3)
            let again = app.descendants(matching: .any)[words == nil ? "watch.lamp.try-again" : "watch.lamp.not-sent"].firstMatch
            XCTAssertTrue(again.waitForExistence(timeout: 10), reason)
            if let words { XCTAssertTrue(app.staticTexts[words].exists, reason) }
            keepPicture("lamp-\(reason)")
            again.tap()
            XCTAssertTrue(hold(app).waitForExistence(timeout: 10), reason)
        }
    }

    /// The first rub got no answer, and Check result cannot get through: it stays
    /// unconfirmed, and the page never says that the lamp is safe.
    func testACheckThatCannotBeSentSaysWhyAndStaysUnconfirmed() {
        let app = openRitual(notSent: "unreachable", environment: ["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY": "1"])
        hold(app).press(forDuration: 3)
        let check = app.descendants(matching: .any)["watch.lamp.check-result"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        keepPicture("lamp-unconfirmed")
        check.tap()
        XCTAssertTrue(app.staticTexts["Can't reach Ironroad. Try again."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["The earlier rub is not confirmed."].exists)
        XCTAssertTrue(check.exists)
        XCTAssertFalse(app.staticTexts["Your lamp is safe and hasn't been rubbed."].exists)
        keepPicture("lamp-check-stopped")
    }

    // MARK: - The page left before the rub is over

    /// Inventory's way back to a rub the player has not heard the end of.
    private func result(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["watch.inventory.lamp-result"].firstMatch
    }

    private func goBack(_ app: XCUIApplication) { app.navigationBars.buttons.firstMatch.tap() }

    /// The answer is lost on its way back, so the bag no longer holds the lamp:
    /// its space has gone, and only the row leads to Check result. It is still
    /// there when the app has been closed in the meantime.
    func testTheLastLampsLostAnswerIsReachedFromInventoryAlsoAfterARestart() {
        let app = openRitual(environment: ["IRONROAD_LAMP_REVIEW_HELD": "1", "IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY": "answer"])
        hold(app).press(forDuration: 3)
        let check = app.descendants(matching: .any)["watch.lamp.check-result"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        XCTAssertFalse(result(app).exists)
        goBack(app)
        XCTAssertTrue(result(app).waitForExistence(timeout: 10), "Nothing leads back to the rub")
        XCTAssertTrue(app.staticTexts["Check result"].exists)
        keepPicture("inventory-lamp-result")
        result(app).tap()
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        keepPicture("lamp-last-one-unconfirmed")
        check.tap()
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Your earlier rub had landed."].exists)
        XCTAssertFalse(another(app).waitForExistence(timeout: 5), "None is left to offer")

        // The same rub, with the app closed before anybody checked it.
        app.launchEnvironment["IRONROAD_LAMP_REVIEW_HELD"] = "1"
        app.launch()
        app.descendants(matching: .any)["watch.inventory.slot.0"].firstMatch.tap()
        XCTAssertTrue(hold(app).waitForExistence(timeout: 30))
        hold(app).press(forDuration: 3)
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        app.terminate()
        app.launchEnvironment = ["IRONROAD_LAMP_REVIEW_HELD": "0", "IRONROAD_LAMP_REVIEW_KEEPS_RUBS": "1"]
        app.launch()
        XCTAssertTrue(result(app).waitForExistence(timeout: 30), "The rub was forgotten")
        result(app).tap()
        XCTAssertTrue(check.waitForExistence(timeout: 10))
    }

    /// The player goes back while the lamp is still being rubbed, and the server
    /// answers only then. Whatever it says waits for them, once.
    func testWhatComesAfterThePageWasLeftWaitsToBeSeen() {
        for reason in [nil, "noSignal"] {
            var environment = Self.answersOnTap
            environment["IRONROAD_LAMP_REVIEW_HELD"] = "1"
            let app = openRitual(notSent: reason, environment: environment)
            sendTheLamp(app)
            goBack(app)
            XCTAssertTrue(result(app).waitForExistence(timeout: 10))
            letTheServerAnswer(app)
            XCTAssertTrue(app.buttons["lamp.review.answer"].firstMatch.waitForNonExistence(timeout: 10))
            XCTAssertFalse(result(app).waitForNonExistence(timeout: 3), "What came of it can no longer be reached")
            result(app).tap()
            let outcome = reason == nil ? reward(app) : app.descendants(matching: .any)["watch.lamp.not-sent"].firstMatch
            XCTAssertTrue(outcome.waitForExistence(timeout: 10), "What came of it was thrown away")
            // Long enough to have been read, and for the ring to be drawn.
            XCTAssertFalse(outcome.waitForNonExistence(timeout: 3))
            keepPicture("lamp-seen-later-" + (reason ?? "reward"))
            goBack(app)
            XCTAssertTrue(app.staticTexts["Inventory"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(result(app).waitForNonExistence(timeout: 5), "It has been read")
        }
    }

    private func keepPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Goes back to the bag and opens a lamp from there: space 0 has the Lesser one, space 1 the Standard one.
    private func goBackAndOpen(space: Int, _ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
        let slot = app.descendants(matching: .any)["watch.inventory.slot.\(space)"].firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 10))
        slot.tap()
    }

    private func another(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["watch.lamp.rub-another"].firstMatch
    }

    /// Back in the bag before the server has answered, the player opens another
    /// lamp. The page has to show the rub under way, not suggest a second one.
    func testALampOpenedDuringARubShowsTheRubUnderWay() {
        let app = openRitual(environment: Self.answersOnTap)
        turnCrown(to: "Chest 30", app)
        sendTheLamp(app)
        goBackAndOpen(space: 1, app)
        XCTAssertTrue(app.staticTexts["Chest 30"].waitForExistence(timeout: 10), "The page names another skill")
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×3"].exists, "The page names another lamp")
        XCTAssertTrue(app.staticTexts["+30 XP"].exists, "The page counts another lamp's XP")
    }

    /// The same lamp opened again: its reward comes to the new page, which has
    /// two more to offer as the first page would have.
    func testALampOpenedAgainDuringItsRubOffersTheNextOne() {
        let app = openRitual(environment: Self.answersOnTap)
        sendTheLamp(app)
        goBackAndOpen(space: 0, app)
        XCTAssertTrue(app.staticTexts["Rubbing…"].waitForExistence(timeout: 10))
        letTheServerAnswer(app)
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
        XCTAssertTrue(another(app).waitForExistence(timeout: 15), "Two are left, and the page offers neither")
        another(app).tap()
        XCTAssertTrue(hold(app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×2"].exists)
    }

    /// On another lamp's page the button leads to that lamp, a dearer one than
    /// the reward is for, so it has to name it.
    func testARewardOnAnotherLampsPageNamesTheLampItOffers() {
        let app = openRitual(environment: ["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY": "1"])
        hold(app).press(forDuration: 3)
        let check = app.descendants(matching: .any)["watch.lamp.check-result"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        goBackAndOpen(space: 1, app)
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        check.tap()
        XCTAssertTrue(reward(app).waitForExistence(timeout: 10))
        XCTAssertTrue(another(app).waitForExistence(timeout: 15), "The page does not lead to its own lamp")
        XCTAssertTrue(app.staticTexts["Use a Standard Lamp"].exists, "The button does not say which lamp it leads to")
        another(app).tap()
        XCTAssertTrue(app.staticTexts["Standard Lamp ×3"].waitForExistence(timeout: 10))
    }

    /// The page was opened again while its lamp was being rubbed, and then there
    /// turns out to be no signal. Trying again has to be about the same skill.
    func testTryAgainOnAPageOpenedDuringTheRubKeepsItsSkill() {
        let app = openRitual(notSent: "noSignal", environment: Self.answersOnTap)
        turnCrown(to: "Chest 30", app)
        sendTheLamp(app)
        goBackAndOpen(space: 0, app)
        XCTAssertTrue(app.staticTexts["Rubbing…"].waitForExistence(timeout: 10))
        letTheServerAnswer(app)
        let again = app.descendants(matching: .any)["watch.lamp.not-sent"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        again.tap()
        XCTAssertTrue(hold(app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Chest 30"].waitForExistence(timeout: 5), "The card names another skill")
    }

    /// On another lamp's page the failure is still about the lamp that was rubbed,
    /// and the button says which one it leads to.
    func testAFailedRubOnAnotherLampsPageNamesBothLamps() {
        let app = openRitual(notSent: "noSignal", environment: Self.answersOnTap)
        sendTheLamp(app)
        goBackAndOpen(space: 1, app)
        XCTAssertTrue(app.staticTexts["Rubbing…"].waitForExistence(timeout: 10))
        letTheServerAnswer(app)
        let again = app.descendants(matching: .any)["watch.lamp.not-sent"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×3"].exists, "The title names a lamp that was not rubbed")
        XCTAssertTrue(app.staticTexts["Use a Standard Lamp"].exists, "The button does not say which lamp it leads to")
        again.tap()
        XCTAssertTrue(app.staticTexts["Standard Lamp ×3"].waitForExistence(timeout: 10))
    }

    /// The count and the levels on the page are from before the rub until they
    /// have been read again, so the next lamp is not offered before then.
    func testTheNextLampIsOfferedOnlyOnceTheBagHasBeenReadAgain() {
        let app = openRitual(environment: ["IRONROAD_LAMP_REVIEW_READ_SECONDS": "40"])
        hold(app).press(forDuration: 3)
        XCTAssertTrue(reward(app).waitForExistence(timeout: 15))
        XCTAssertFalse(another(app).waitForExistence(timeout: 5), "The page offers a lamp it has not counted")
        XCTAssertTrue(another(app).waitForExistence(timeout: 90))
        another(app).tap()
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×2"].waitForExistence(timeout: 10))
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
        XCTAssertTrue(froze(app), "The app never stood still, so this proves nothing")
    }

    /// The finger lifts while the app stands still, so the app hears of it only
    /// after a second has gone by.
    func testATapDuringAFreezeSpendsNothing() {
        let app = openRitual(freezingEachPressFor: 1.2)
        hold(app).press(forDuration: 0.6)
        XCTAssertFalse(reward(app).waitForExistence(timeout: 4))
        XCTAssertTrue(hold(app).exists, "The lamp was spent by a tap")
        XCTAssertTrue(froze(app), "The app never stood still, so this proves nothing")
    }

    private func froze(_ app: XCUIApplication) -> Bool { app.staticTexts["lamp.review.froze"].exists }
}
