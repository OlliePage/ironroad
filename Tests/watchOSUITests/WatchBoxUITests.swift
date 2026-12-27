import XCTest

/// What the player settles on the Watch itself: a loot box, from a workout's result and from its entry in
/// History, and "Same activity?". The server is `WatchBoxProof`; the key check and the routes are the real ones.
@MainActor
final class WatchBoxUITests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
    private var action: XCUIElement { app.buttons["watch.outcome.action"] }
    private var chest: XCUIElement { app.buttons["watch.box.chest"] }
    private var back: XCUIElement { app.navigationBars.buttons.firstMatch }

    override func setUp() { continueAfterFailure = false }

    private func launch(_ screen: String) {
        app.launchArguments = ["--watch-master-proof", screen]
        app.launch()
    }

    private func scroll(to element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<40 where !isInView(element) { drag(up: element.frame.midY > app.frame.midY) }
        XCTAssertTrue(element.isHittable, "\(element) cannot be reached", file: file, line: line)
    }

    /// Whole, and clear of the page's title.
    private func isInView(_ element: XCUIElement) -> Bool {
        element.isHittable && element.frame.minY >= app.frame.height * 0.25 && element.frame.maxY <= app.frame.height
    }

    /// Slow and short: a swipe runs on, and past what it was looking for.
    private func drag(up: Bool) {
        let low = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.7))
        let high = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        (up ? low : high).press(forDuration: 0.05, thenDragTo: up ? high : low, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// Moves the page up by a little at a time until the top of `element` is just under the page's title, so that a
    /// picture shows what follows it.
    private func bringToTheTop(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<40 where element.frame.minY > app.frame.height * 0.4 { drag(up: true) }
        XCTAssertTrue(element.exists, "\(element) cannot be reached", file: file, line: line)
    }

    private func attachPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func words(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func waitForWords(_ words: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(self.words(words).waitForExistence(timeout: 15), "\"\(words)\" is not on the page", file: file, line: line)
    }

    private func isOnThePage(_ words: String) -> Bool { self.words(words).exists }

    /// From a result whose box waits to the page with the chest.
    private func goToTheChest(_ screen: String) {
        launch(screen)
        XCTAssertTrue(app.descendants(matching: .any)["watch.outcome.detail"].waitForExistence(timeout: 30))
        scroll(to: action)
        attachPicture("\(screen)-result")
        XCTAssertEqual(action.label, "Open loot")
        action.tap()
        XCTAssertTrue(chest.waitForExistence(timeout: 10), "The button should lead to the chest")
    }

    // MARK: - From a result

    func testAResultShowsWhatWasInItsOpenedBoxAndLeadsToTheInventory() {
        launch("box-outcome")
        XCTAssertTrue(app.descendants(matching: .any)["watch.outcome.detail"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×2"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Leather Hood"].exists)
        XCTAssertFalse(isOnThePage("Sealed"))
        // They may be spent by now: only that they went there is certain.
        bringToTheTop(words("Already opened. These went to your inventory."))
        attachPicture("box-opened-elsewhere-words")
        scroll(to: action)
        attachPicture("box-opened-elsewhere")
        XCTAssertEqual(action.label, "View inventory")
        action.tap()
        XCTAssertTrue(app.descendants(matching: .any)["watch.inventory"].waitForExistence(timeout: 10))
    }

    func testAResultMakesNoClaimAboutABoxItCannotLookUp() {
        launch("box-unlisted")
        waitForWords("Push workout brought a loot box.")
        attachPicture("box-unlisted")
        XCTAssertFalse(isOnThePage("is waiting"))
        scroll(to: action)
        attachPicture("box-unlisted-end")
        XCTAssertEqual(action.label, "Open loot")
    }

    func testABoxOpensOnTheWatchAndItsResultShowsWhatWasInIt() {
        goToTheChest("box-shut")
        waitForWords("Sealed. Tap to open.")
        attachPicture("box-shut")
        XCTAssertFalse(isOnThePage("Leather Hood"), "A shut chest must not name what is in it")
        chest.tap()
        waitForWords("Lesser Lamp ×2")
        waitForWords("Leather Hood")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'NEW'")).count, 1)
        attachPicture("box-opened")
        scroll(to: app.buttons["watch.box.inventory"])
        attachPicture("box-opened-end")
        XCTAssertFalse(app.buttons["watch.box.next"].exists, "A result has one box at most")
        // A piece of gear has a page of its own.
        let gear = app.buttons["watch.box.gear.leather_hood"]
        scroll(to: gear)
        gear.tap()
        XCTAssertTrue(app.staticTexts["watch.bag-item.state"].waitForExistence(timeout: 10))
        attachPicture("box-gear")
        back.tap()
        XCTAssertTrue(app.buttons["watch.box.inventory"].waitForExistence(timeout: 10))
        back.tap()
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Lesser Lamp ×2"].exists)
        scroll(to: action)
        attachPicture("box-result-afterwards")
        XCTAssertEqual(action.label, "View inventory")
    }

    func testAChestThatIsStillOpeningSaysSo() {
        goToTheChest("box-slow")
        chest.tap()
        waitForWords("Opening…")
        attachPicture("box-opening")
    }

    func testABoxStaysShutWithoutASignal() {
        goToTheChest("box-offline")
        chest.tap()
        waitForWords("No signal. Try again when this Watch is online.")
        attachPicture("box-failed")
        XCTAssertTrue(chest.isHittable)
        XCTAssertFalse(isOnThePage("Leather Hood"))
    }

    func testTheButtonUnderALongListCanBeReached() {
        goToTheChest("box-long")
        chest.tap()
        waitForWords("Stack-Pin Dirk")
        attachPicture("box-everyday-items")
        let inventory = app.buttons["watch.box.inventory"]
        scroll(to: inventory)
        attachPicture("box-everyday-items-end")
        inventory.tap()
        XCTAssertTrue(app.descendants(matching: .any)["watch.inventory"].waitForExistence(timeout: 10))
    }

    // MARK: - From History

    func testAnEntryOffersItsBoxesOneAfterAnother() {
        launch("entry-boxes")
        let offer = app.buttons["watch.workout.box"]
        XCTAssertTrue(offer.waitForExistence(timeout: 30))
        scroll(to: offer)
        attachPicture("entry-offers-its-box")
        offer.tap()
        XCTAssertTrue(chest.waitForExistence(timeout: 10))
        chest.tap()
        waitForWords("Leather Hood")
        let next = app.buttons["watch.box.next"]
        scroll(to: next)
        attachPicture("entry-next-box")
        next.tap()
        XCTAssertTrue(chest.waitForExistence(timeout: 10))
        XCTAssertFalse(isOnThePage("Leather Hood"))
        chest.tap()
        waitForWords("Lesser Lamp")
        XCTAssertFalse(app.buttons["watch.box.next"].exists)
        back.tap()
        XCTAssertTrue(app.descendants(matching: .any)["watch.workout.equipment-finds"].waitForExistence(timeout: 10))
        XCTAssertFalse(offer.exists, "Nothing waits on the entry any more")
    }

    func testAnsweringSameActivitySettlesTheEntry() {
        launch("question")
        let same = app.buttons["watch.question.same"], separate = app.buttons["watch.question.separate"]
        XCTAssertTrue(same.waitForExistence(timeout: 30))
        bringToTheTop(app.staticTexts["Same activity?"])
        attachPicture("question")
        XCTAssertEqual([same.label, separate.label], ["Same", "Separate"])
        bringToTheTop(same)
        attachPicture("question-end")
        same.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: same)
        wait(for: [gone], timeout: 15)
        XCTAssertFalse(isOnThePage("Same activity?"))
        attachPicture("question-answered")
    }

    func testAQuestionStaysOpenWithoutASignal() {
        launch("question-offline")
        let separate = app.buttons["watch.question.separate"]
        XCTAssertTrue(separate.waitForExistence(timeout: 30))
        scroll(to: separate)
        separate.tap()
        waitForWords("No signal. Try again when this Watch is online.")
        let message = app.staticTexts["watch.question.message"]
        scroll(to: message)
        attachPicture("question-no-signal")
        XCTAssertTrue(separate.exists && separate.isEnabled)
        // Gone with the page: by the next visit there may be signal again.
        let finds = app.descendants(matching: .any)["watch.workout.equipment-finds"].firstMatch
        scroll(to: finds)
        finds.tap()
        XCTAssertTrue(separate.waitForNonExistence(timeout: 10))
        back.tap()
        XCTAssertTrue(separate.waitForExistence(timeout: 10))
        XCTAssertFalse(message.exists)
    }
}
