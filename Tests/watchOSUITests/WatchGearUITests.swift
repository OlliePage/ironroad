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

    /// On the small Watch the button starts below the fold, where the Watch
    /// calls it hittable all the same.
    private func bringIntoView(_ element: XCUIElement, _ app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 30))
        // Held at the end, so that the page stops where the finger does.
        let finger = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for _ in 0..<6 where element.frame.maxY > app.frame.maxY {
            finger.press(forDuration: 0.05, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: -70)),
                         withVelocity: .slow, thenHoldForDuration: 0.3)
        }
    }

    private func tap(_ element: XCUIElement, _ app: XCUIApplication) {
        bringIntoView(element, app)
        element.tap()
    }

    func testAPieceGoesOnAndComesOffAgain() {
        let app = open("gear-wear")
        XCTAssertTrue(button("Wear", app).waitForExistence(timeout: 30))
        keepPicture("gear-page")
        bringIntoView(button("Wear", app), app)
        keepPicture("gear-wear")
        tap(button("Wear", app), app)
        XCTAssertTrue(button("Take off", app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Equipped"].exists)
        keepPicture("gear-worn")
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
        bringIntoView(button("Drink", app), app)
        keepPicture("gear-drink")
        tap(button("Drink", app), app)
        let note = noteLine(app)
        XCTAssertTrue(note.waitForExistence(timeout: 20))
        XCTAssertEqual(note.label, "You drink the creatine shake. Your next lifting XP is 10% higher.")
        XCTAssertFalse(button("Drink", app).exists)
        // The page is short now, and none of it may stay behind the bar at the top.
        let name = app.staticTexts["CREATINE SHAKE"], bar = app.navigationBars.firstMatch
        let isClear = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in name.frame.minY >= bar.frame.maxY }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [isClear], timeout: 10), .completed, "\(name.frame)")
        keepPicture("gear-drunk")
    }

    /// What came of a tap appears below the button, which on the small Watch is
    /// off the screen: the page has to bring it into view by itself.
    func testWhateverStopsItIsSaidWhereItCanBeSeen() {
        for (state, words) in [("refused", "Needs level 50 in any lifting skill."),
                               ("offline", "No signal. Try again when this Watch is online."),
                               ("unanswered", "No answer yet. Tap to check.")] {
            let app = open("gear-" + state)
            tap(button("Wear", app), app)
            let note = noteLine(app)
            XCTAssertTrue(note.waitForExistence(timeout: 20), state)
            XCTAssertEqual(note.label, words)
            let isInView = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.contains(note.frame) }, object: nil)
            XCTAssertEqual(XCTWaiter().wait(for: [isInView], timeout: 10), .completed, "\(state): \(note.frame)")
            keepPicture("gear-" + state)
            XCTAssertTrue(button("Wear", app).isEnabled, state)
        }
    }

    func testWhileItIsBeingSentTheButtonSaysSoAndCannotBeTapped() {
        let app = open("gear-sending")
        tap(button("Wear", app), app)
        let sending = button("Sending…", app)
        XCTAssertTrue(sending.waitForExistence(timeout: 20))
        XCTAssertFalse(sending.isEnabled)
        keepPicture("gear-sending")
    }

    private func noteLine(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(identifier: "watch.gear.note").firstMatch
    }

    private func keepPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
