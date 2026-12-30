import XCTest

/// The Watch as a player uses it, on the shipping pages. Each journey has a server of its own inside the app
/// (`WatchBoxProof`, `WatchOutingProof` and the lamp review in `WatchWorkoutHub`).
@MainActor
final class WatchJourneyTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
    private var back: XCUIElement { app.navigationBars.buttons.firstMatch }

    override func setUp() { continueAfterFailure = false }
    override func tearDown() { app.terminate() }

    private func open(_ screen: String, _ more: String..., environment: [String: String] = [:]) {
        app.launchArguments = ["--watch-master-proof", screen] + more
        app.launchEnvironment = environment
        app.launch()
    }

    private func thing(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func see(_ element: XCUIElement, _ words: String, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), words, line: line)
    }

    private func isGone(_ element: XCUIElement, _ words: String, line: UInt = #line) {
        XCTAssertTrue(element.waitForNonExistence(timeout: 20), words, line: line)
    }

    /// Turns the page until all of `element` is in view, clear of the title, and taps it. Where it stands says so:
    /// XCTest calls the spaces of the inventory out of reach, and taps them all the same.
    private func tap(_ element: XCUIElement, line: UInt = #line) {
        see(element, "\(element) is not on the page", line: line)
        let page = app.frame
        var stood: CGFloat?
        for _ in 0..<15 {
            let place = element.frame
            if place.minY >= page.height * 0.2 && place.maxY <= page.height || place.minY == stood { break }
            stood = place.minY
            let gap = place.midY - page.midY
            // Slow, and held at the end: a swipe runs on, past what it was looking for.
            let half = min(0.22, max(0.07, abs(gap) / page.height / 2)) * (gap > 0 ? 1 : -1)
            app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.55 + half))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.55 - half)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(page.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)), "\(element) cannot be reached", line: line)
        element.tap()
    }

    // MARK: - Boxes and gear

    private func gear(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'watch.gear.button' AND label == %@", title)).firstMatch
    }

    func testTrainChestReturnsToRoutines() {
        open("train", "--ironroad-train-state", "WatchSaved")
        tap(thing("watch.train.done"))
        tap(thing("watch.box.chest"))
        let name = thing("watch.box.result")
        see(name, "The saved workout did not show its rewards")
        XCTAssertEqual(name.label, "Lesser Lamp ×2")
        tap(thing("watch.box.select.lamp_greater"))
        XCTAssertEqual(name.label, "Greater Lamp")
        tap(thing("watch.box.select.lamp_standard"))
        XCTAssertEqual(name.label, "Standard Lamp")
        tap(thing("watch.box.done"))
        see(thing("watch.train.routines"), "Done should go straight to Routines")
        XCTAssertFalse(thing("watch.box.inventory").exists)
    }

    func testBoxesAreOpenedAndGearIsChanged() {
        let chest = thing("watch.box.chest"), hood = thing("watch.box.gear.leather_hood"), next = thing("watch.box.next")
        let result = thing("watch.outcome.detail"), action = thing("watch.outcome.action")

        // From a workout's result to the box, and the hood in it goes on.
        open("box")
        see(result, "The result did not open")
        tap(action)
        see(chest, "The result does not lead to its box")
        XCTAssertFalse(hood.exists, "A shut chest must not name what is in it")
        tap(chest)
        tap(hood)
        tap(gear("Wear"))
        see(gear("Take off"), "The hood did not go on")
        back.tap()
        tap(thing("watch.box.inventory"))

        // A shake is drunk, once.
        tap(thing("watch.inventory.slot.0"))
        tap(gear("Drink"))
        see(thing("watch.gear.note"), "Nothing says what the shake did")
        XCTAssertFalse(gear("Drink").exists, "The last shake can be drunk again")
        back.tap()

        // Off again, from the row that goes with it. The page stays.
        tap(thing("watch.inventory.equipment"))
        tap(thing("watch.equipment.slot.head"))
        tap(thing("watch.equipment.worn.head"))
        tap(gear("Take off"))
        see(gear("Wear"), "The hood did not come off, or its page went with it")

        // A walk in History: the question, both boxes one after the other, then the result.
        open("entry", "--watch-outings")
        let same = thing("watch.question.same"), offer = thing("watch.workout.box"), view = thing("watch.workout.view-result")
        tap(same)
        isGone(same, "The question is still asked")
        tap(offer)
        tap(chest)
        see(hood, "The walk's own box did not open")
        tap(next)
        see(chest, "The next box did not come")
        XCTAssertFalse(hood.exists)
        tap(chest)
        see(thing("watch.box.inventory"), "The second box did not open")
        XCTAssertFalse(next.exists, "A third box is offered")
        back.tap()
        see(view, "The way back does not lead to the walk")
        XCTAssertFalse(offer.exists, "A box still waits on the walk")
        tap(view)
        see(result, "The walk does not lead to its result")
        app.buttons["Close"].firstMatch.tap()
        isGone(result, "The result did not close")

        // And levels won lead to the skills.
        open("celebration-outcome")
        see(result, "The result did not open")
        tap(action)
        see(thing("watch.skills.screen"), "View levels does not lead to the skills")
        isGone(result, "The result stayed over the skills")
    }

    // MARK: - A lamp and an outing

    private var hold: XCUIElement { thing("watch.lamp.hold") }

    func testALampIsRubbedAndAnOutingIsLogged() {
        let card = app.staticTexts.matching(identifier: "watch.lamp.card").firstMatch
        let notSent = thing("watch.lamp.not-sent"), check = thing("watch.lamp.check-result"), row = thing("watch.inventory.lamp-result")

        // A busy Watch: every step of a hold is slow to draw. There is no signal for the first rub, a workout
        // lands meanwhile, and the answer to the second rub is lost.
        open("inventory", "--watch-lamp-ritual-review", environment: [
            "IRONROAD_LAMP_REVIEW_SLOW": "0.05", "IRONROAD_LAMP_REVIEW_NOT_SENT": "noSignal",
            "IRONROAD_LAMP_REVIEW_SIGNAL_RETURNS": "1", "IRONROAD_LAMP_REVIEW_NEW_XP": "1",
            "IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY": "1",
        ])
        tap(thing("watch.inventory.slot.0"))
        see(hold, "The lamp did not open")
        hold.press(forDuration: 0.3)
        XCTAssertFalse(notSent.waitForExistence(timeout: 2), "A short press rubbed the lamp")
        let finger = hold.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        finger.press(forDuration: 0.3, thenDragTo: finger.withOffset(.init(dx: 0, dy: -100)), withVelocity: .fast, thenHoldForDuration: 3)
        XCTAssertFalse(notSent.waitForExistence(timeout: 2), "A finger that had left the button rubbed the lamp")

        // The crown turns to another skill, which the card then keeps.
        let first = card.label
        for _ in 0..<4 where card.label == first { XCUIDevice.shared.rotateDigitalCrown(delta: 0.3) }
        let chosen = card.label
        XCTAssertNotEqual(chosen, first, "The crown did not turn to another skill")
        hold.press(forDuration: 4)
        see(notSent, "Without a signal nothing said so")
        notSent.tap()
        see(hold, "There is no way back to the lamp")
        XCTAssertEqual(card.label, chosen, "The card names another skill")

        // Rubbing along the button is a hold like any other.
        finger.press(forDuration: 0.3, thenDragTo: finger.withOffset(.init(dx: 50, dy: 0)), withVelocity: .fast, thenHoldForDuration: 4)
        see(check, "The lost answer cannot be asked for")
        back.tap()
        see(row, "Nothing leads back to the rub")

        // Closed and opened: the rub is still asked about, on any lamp's page, and has cost one lamp.
        open("inventory", "--watch-lamp-ritual-review", environment: ["IRONROAD_LAMP_REVIEW_KEEPS_RUBS": "1"])
        see(row, "The rub was forgotten")
        tap(thing("watch.inventory.slot.1"))
        see(check, "Another lamp could be rubbed over the one in doubt")
        check.tap()
        see(thing("watch.lamp.reward"), "The reward did not come")
        let skill = String(chosen.prefix { !$0.isNumber })
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", skill)).firstMatch.exists,
                      "The lamp went to another skill than \(chosen)")
        let another = thing("watch.lamp.rub-another")
        see(another, "The page does not lead on to its own lamp")
        another.tap()
        see(hold, "The next lamp did not come")
        back.tap()
        isGone(row, "What has been read is still announced")
        tap(thing("watch.inventory.slot.0"))
        see(app.staticTexts["Lesser Lamp ×2"], "The rub did not cost one lamp")

        // Two outings, kept while there is no signal.
        let walk = thing("watch.outings.kept.00000000-0000-4000-8000-000000000002")
        let ride = thing("watch.outings.kept.00000000-0000-4000-8000-000000000001")
        let refresh = thing("watch.workouts.list.refresh"), result = thing("watch.outcome.detail")
        open("history", "--watch-outings")
        tap(thing("watch.outings.look"))
        see(walk, "The walk was not found")
        see(ride, "The ride was not found")
        tap(refresh)
        XCTAssertFalse(walk.waitForNonExistence(timeout: 3), "An outing the server never had is gone")
        // Then sent, and the newest opens its result by itself, once.
        thing("outings.signal").tap()
        tap(refresh)
        isGone(walk, "The walk was not sent")
        isGone(ride, "The ride was not sent")
        see(result, "The walk's result did not open")
        app.buttons["Close"].firstMatch.tap()
        isGone(result, "The result did not close")
        tap(refresh)
        XCTAssertFalse(result.waitForExistence(timeout: 4), "The result opened again")
    }
}
