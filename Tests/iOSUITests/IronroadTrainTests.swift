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

    private func launch(_ more: String...) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-train-fixture"] + more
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
        // A tap on the tab of the page in front closes it.
        if !element("train.page").exists { tap("phone.navigation.train") }
        tap("train.start")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10), "START did not open the workout")
    }

    /// Leaves an iPad on its side for the boards' photographs, which `simctl`
    /// cannot do. Only `TEST_RUNNER_IRONROAD_TURN=1 xcodebuild test` asks for it.
    func testTurnAnIPadOnItsSide() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IRONROAD_TURN"] != nil, "Only before photographing the boards")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        XCTAssertTrue(element("phone.navigation.rail").waitForExistence(timeout: 20))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        app = nil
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

    /// A routine far down the list is chosen into the card at the top, so the
    /// page has to go there, or the tap seems to do nothing.
    func testAChosenRoutineIsBroughtIntoView() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "The iPad has the card beside its list")
        launch("--ironroad-train-first-look")
        tap("phone.navigation.train")
        XCTAssertTrue(app.buttons["train.start"].waitForExistence(timeout: 20))
        app.swipeUp()
        tap("train.routine.shoulders")
        let title = app.staticTexts["train.card.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10) && title.label.hasPrefix("Shoulders"), title.label)
        // The page's own top edge: what has scrolled past it is cut off there.
        let top = element("train.page").frame.minY
        let isInView = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in title.frame.minY >= top }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [isInView], timeout: 5), .completed, "\(title.frame.minY) is above \(top)")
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

    // MARK: - Before a set can be logged

    private func photograph(_ name: String) {
        // The whole screen: the app's own picture of itself is cropped on an iPad on its side.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    /// Every line on the screen, none of which may use the face's own comma: it
    /// reads as a full stop. One that is drawn is a picture, and a line reads
    /// without it.
    private func wordsWithDrawnCommas(line: UInt = #line) -> [String] {
        let words = app.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(words.filter { $0.contains(",") }, [], "These read as if they had a full stop", line: line)
        return words.map { $0.filter { !"\u{2060}\u{FFFC}".contains($0) } }
    }

    /// The routine with a comma in its own name, chosen into the card.
    private func chooseTheLongName(_ name: String) {
        if !element("train.page").exists { tap("phone.navigation.train") }
        XCTAssertTrue(element("train.routine.shoulders").waitForExistence(timeout: 20))
        tap("train.routine.shoulders")
        XCTAssertTrue(wordsWithDrawnCommas().contains("Shoulders Arms and a Bit of Core"))
        photograph(name)
        tap("train.routine.push-a")
    }

    /// Everything the look holds, that it asks nothing, and that Leave is its end.
    private func lookRound(planned: String? = "4 sets 80 kg × 8") {
        XCTAssertEqual(app.staticTexts["train.first-look"].label, "You can log your sets here in the next update. Nothing is saved yet.")
        XCTAssertEqual(app.staticTexts.matching(identifier: "train.first-look").count, 1)
        if let planned { XCTAssertTrue(wordsWithDrawnCommas().contains(planned), "The planned sets are missing") }
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists, "The look asked for a permission")
    }

    private func leaveFor(_ page: String = "train.page") {
        tap("train.leave")
        XCTAssertTrue(element("train.workout").waitForNonExistence(timeout: 10), "Leave did not close the workout")
        XCTAssertFalse(app.alerts.firstMatch.exists, "Leave asked a question")
        XCTAssertTrue(element(page).waitForExistence(timeout: 10), "Leave did not return to TRAIN")
        XCTAssertFalse(app.buttons["train.bar"].exists, "The bar outlived its workout")
    }

    func testAFirstLookIsShrunkOpenedAndLeft() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "The iPad has its own test")
        launch("--ironroad-train-first-look")
        tap("phone.navigation.train")
        XCTAssertTrue(app.buttons["train.start"].waitForExistence(timeout: 20))
        photograph("first-look-iphone-train")
        startWorkout()
        lookRound()
        photograph("first-look-iphone")
        tap("train.shrink")
        tap("phone.navigation.home")
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 10))
        photograph("first-look-iphone-home")
        tap("train.bar")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10))
        // Opened over Home, it still ends on TRAIN.
        leaveFor()
        photograph("first-look-iphone-left")
        // The page underneath is not left dead: START opens it again.
        tap("train.start")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10))
        // Closing the app ends it, and it is not there on coming back.
        app.terminate()
        app.launch()
        tap("phone.navigation.train")
        XCTAssertTrue(app.buttons["train.start"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["train.bar"].exists)
        XCTAssertFalse(element("train.workout").exists)
        chooseTheLongName("first-look-iphone-long-name")
    }

    func testAFirstLookOnIPadIsShrunkOpenedAndLeft() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch("--ironroad-train-first-look")
        chooseTheLongName("first-look-ipad-long-name")
        // Another routine changes the card beside the list, and moves nothing in the list.
        let rows = { ["push-a", "pull-b", "legs", "shoulders"].map { self.element("train.routine.\($0)").frame } }
        let stood = rows()
        for (id, name) in [("shoulders", "Shoulders"), ("pull-b", "Pull B"), ("push-a", "Push A")] {
            tap("train.routine.\(id)")
            XCTAssertTrue(app.staticTexts["train.card.title"].label.hasPrefix(name), name)
            XCTAssertEqual(rows(), stood, "Choosing \(name) moved the list")
            XCTAssertFalse(element("train.workout").exists, "Choosing \(name) started it")
        }
        startWorkout()
        lookRound()
        photograph("first-look-ipad")
        tap("phone.navigation.home")
        XCTAssertTrue(app.buttons["train.bar"].waitForExistence(timeout: 10), "Home opened without the workout's bar")
        photograph("first-look-ipad-home")
        tap("train.bar")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["train.leave"].waitForExistence(timeout: 10))
        photograph("first-look-ipad-upright")
        leaveFor()
        photograph("first-look-ipad-left")
        // And from a routine's own page.
        app.staticTexts["train.card.title"].tap()
        XCTAssertTrue(element("train.routine-page").waitForExistence(timeout: 10))
        // Its exercises cannot be tapped yet, so they stand as they do in the workout, without a frame.
        XCTAssertTrue(element("train.exercise").waitForExistence(timeout: 10), "The exercises look like buttons")
        XCTAssertTrue(wordsWithDrawnCommas().contains("4 sets 80 kg × 8"))
        photograph("first-look-ipad-routine")
        tap("train.start")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10))
        leaveFor("train.routine-page")
    }

    /// The whole look with real routines, on iPhone and iPad:
    /// `tools/qa/check_train.py phone --test IronroadTrainTests/testALookOnThePracticeServer`.
    func testALookOnThePracticeServer() async throws {
        let server = try PracticeServer()
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app, in: self)
        // This server has never read the routines, and nobody asks it to.
        tap("phone.navigation.train")
        tap("train.routine.r-pull-a")
        XCTAssertEqual(app.staticTexts["train.card.title"].label, "Pull A")
        tap("train.start")
        XCTAssertTrue(app.staticTexts["Bent Over Row (Barbell)"].waitForExistence(timeout: 10))
        lookRound(planned: nil)
        photograph("practice-look")
        tap(isPad ? "phone.navigation.train" : "train.shrink")
        // Another routine opens as itself, not as the one still in the bar.
        tap("train.routine.r-legs-a")
        tap("train.start")
        XCTAssertTrue(app.staticTexts["Squat (Barbell)"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Bent Over Row (Barbell)"].exists)
        leaveFor()
        try await server.stop()
        tap("train.start")
        XCTAssertTrue(app.staticTexts["No signal"].waitForExistence(timeout: 20), "START said nothing with the server stopped")
        photograph("practice-no-signal")
        try await server.start()
        tap("train.try-again")
        XCTAssertTrue(app.staticTexts["No signal"].waitForNonExistence(timeout: 20))
        tap("train.start")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10))
        leaveFor()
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
