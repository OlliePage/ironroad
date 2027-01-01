import XCTest

/// A workout on a real iPad: its sizes, its turns and its keyboard. The iPhone's is
/// in `IronroadJourneyTests`. The sample routine and its answers come from the app's
/// own fixture.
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

    func testInspectRecordsThenOpenWorkoutChest() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "An iPad has the records on the page itself, and no button for them")
        launch("--ironroad-train-state", "RushDoneRecords")
        XCTAssertTrue(app.buttons["train.finish.details"].waitForExistence(timeout: 12))
        XCTAssertFalse(element("train.finish.records").exists)
        photograph("workout-highlights")
        tap("train.finish.details")
        XCTAssertTrue(element("train.finish.records").waitForExistence(timeout: 4))
        photograph("workout-details")
        tap("train.finish.details.done")
        tap("train.finish.chest")
        XCTAssertTrue(element("phone.outcome.sealed-reward.item.lamp_lesser").waitForExistence(timeout: 5))
        XCTAssertTrue(element("phone.outcome.sealed-reward.item.preservation_potion").exists)
        photograph("workout-loot")
        tap("phone.outcome.reward-done")
        XCTAssertTrue(app.buttons["phone.navigation.train"].waitForExistence(timeout: 5))
    }

    private func startWorkout() {
        // A tap on the tab of the page in front closes it.
        if !element("train.page").exists { tap("phone.navigation.train") }
        tap("chooser.press")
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

    // MARK: - Logging

    private var loggedRows: Int { app.descendants(matching: .any).matching(identifier: "train.row.logged").count }
    private var total: String { app.staticTexts["train.total"].label }

    private func waitForRows(_ count: Int, _ words: String, line: UInt = #line) {
        let isThere = expectation(for: NSPredicate { [self] _, _ in MainActor.assumeIsolated { loggedRows == count } }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [isThere], timeout: 10), .completed, "\(words): \(loggedRows) rows", line: line)
    }

    /// One tap on a count, and nothing else, logs the set in hand.
    private func log(_ count: Int, rows: Int, line: UInt = #line) {
        tap("train.rep.\(count)", line: line)
        waitForRows(rows, "\(count) logged", line: line)
    }

    /// Left while its clock runs, the road stays shut for the rests after it.
    private func keepToTheSets(line: UInt = #line) {
        XCTAssertTrue(element("train.rest-road").waitForExistence(timeout: 10), "The road did not open", line: line)
        tap("train.road.back", line: line)
        XCTAssertTrue(element("train.rest-road").waitForNonExistence(timeout: 10), "The road did not shut", line: line)
    }

    private func exercise(is name: String, line: UInt = #line) {
        if UIDevice.current.userInterfaceIdiom == .phone {
            let words = app.staticTexts["train.exercise.name"], isIt = expectation(for: NSPredicate(format: "label == %@", name), evaluatedWith: words)
            XCTAssertEqual(XCTWaiter.wait(for: [isIt], timeout: 10), .completed, "\(words.label), not \(name)", line: line)
        }
    }

    /// iPad, whose list keeps every exercise in its place.
    func testAFinishedExerciseStaysOpenAfterTheRest() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "On an iPhone they are at the foot of the list")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        startWorkout()
        log(8, rows: 1)
        keepToTheSets()
        for count in 2...6 { log(8, rows: count) }
        // To the very end of it, with the kind of a set open: the page stays.
        for _ in 1...8 { tap("train.rest.less") }
        app.buttons.matching(identifier: "train.block").element(boundBy: 2).tap()
        XCTAssertTrue(element("train.panel.kind").waitForExistence(timeout: 5))
        let over = expectation(for: NSPredicate(format: "label == 'Ready'"), evaluatedWith: app.staticTexts["train.rest"])
        wait(for: [over], timeout: 60)
        XCTAssertFalse(element("train.panel.kind").waitForNonExistence(timeout: 3), "The exercise changed under an open panel")
        tap("train.kind.failure")
        waitForRows(6, "still there")
        tap("train.next-exercise")
        waitForRows(0, "the next exercise")
        app.descendants(matching: .any)["train.exercise.finished"].firstMatch.tap()
        waitForRows(6, "opened again")
        XCTAssertFalse(app.buttons["train.next-exercise"].waitForNonExistence(timeout: 3), "It went on by itself")
        app.buttons.matching(identifier: "train.correct").element(boundBy: 5).tap()
        waitForRows(5, "one open to be put right")
        log(8, rows: 6)
        XCTAssertTrue(app.buttons["train.next-exercise"].waitForExistence(timeout: 5), "The way on did not come back")
    }

    /// `TrainShellTests.windows` has the sizes between; this turns the real iPad.
    func testTheWeightPanelSurvivesANarrowWindow() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        startWorkout()
        log(10, rows: 1)
        keepToTheSets()
        tap("train.weight")
        let field = app.textFields["train.weight.typed"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("62.5")
        photograph("weight-typed")
        for turn in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = turn
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            let isKept = expectation(for: NSPredicate(format: "value == '62.5'"), evaluatedWith: field)
            wait(for: [isKept], timeout: 10)
            waitForRows(1, "turned")
            XCTAssertTrue(element("train.rest-bar").exists, "The rest went as the window turned")
            photograph("weight-turned-\(turn.rawValue)")
        }
        log(5, rows: 2)
        XCTAssertFalse(field.exists)
        XCTAssertTrue(app.staticTexts["62.5"].exists)
    }

    // MARK: - The finish

    private func turnForThisDevice() {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    private func finishOne(answer: String) {
        turnForThisDevice()
        launch("--ironroad-train-answer", answer)
        startWorkout()
        log(10, rows: 1)
        keepToTheSets()
        tap("train.finish")
        XCTAssertTrue(app.buttons["train.finish.save"].waitForExistence(timeout: 10), "Finish did not open its page")
    }

    /// A comma of the house face is a picture, so it is not in what is read back.
    private func words(_ identifier: String, are expected: String, line: UInt = #line) {
        let words = app.staticTexts[identifier].firstMatch
        let isSaid = expectation(for: NSPredicate(format: "exists == true AND label == %@", expected), evaluatedWith: words)
        if XCTWaiter.wait(for: [isSaid], timeout: 15) != .completed {
            XCTFail("\(identifier) says \(words.exists ? words.label : "nothing")", line: line)
        }
    }

    private func isGone(_ identifier: String, line: UInt = #line) {
        XCTAssertTrue(element(identifier).waitForNonExistence(timeout: 10), "\(identifier) is still there", line: line)
    }

    private func done(line: UInt = #line) {
        tap("train.finish.done")
        isGone("train.finish.page", line: line)
        XCTAssertTrue(element("train.page").waitForExistence(timeout: 10), "DONE did not return to TRAIN", line: line)
        XCTAssertFalse(app.buttons["train.bar"].exists, "The bar outlived its workout", line: line)
    }

    /// Turned with a question up, the question is still up and unanswered, and what was saved is saved.
    func testTheFinishSurvivesATurnOfTheIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        finishOne(answer: "none")
        let total = app.staticTexts["train.finish.total"].label
        tap("train.finish.discard")
        for turn in [UIDeviceOrientation.portrait, .landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = turn
            sleep(2)
            XCTAssertTrue(app.staticTexts["Discard 1 set?"].exists, "Turning answered the question")
            XCTAssertEqual(app.staticTexts["train.finish.total"].label, total)
            photograph("finish-turned-\(turn.rawValue)")
        }
        tap("train.discard.keep")
        tap("train.finish.save")
        words("train.finish.note", are: "1 workout not sent yet. It goes when there is signal.")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        words("train.finish.note", are: "1 workout not sent yet. It goes when there is signal.")
        photograph("finish-saved-turned")
        done()
        tap("phone.navigation.adventure-log")
        words("train.unsent.words", are: "Waiting to be sent")
        XCTAssertEqual(app.staticTexts.matching(identifier: "train.unsent.words").count, 1)
    }

    // MARK: - The list, and what is read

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

    /// The routine with a comma in its own name, ticked.
    private func chooseTheLongName(_ name: String) {
        if !element("train.page").exists { tap("phone.navigation.train") }
        app.tickRoutine("shoulders")
        XCTAssertTrue(wordsWithDrawnCommas().contains("Shoulders Arms and a Bit of Core"))
        photograph(name)
        app.tickRoutine("push-a")
    }

    func testChoosingARoutineOnIPadMovesNothing() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        chooseTheLongName("ipad-long-name")
        for id in ["pull-b", "push-a"] { app.tickRoutine(id) }
        // Another routine changes the card beside the list, and moves nothing in the list.
        let rows = { ["push-a", "pull-b", "legs", "shoulders"].map { self.element("chooser.row.routine.\($0)").frame } }
        let stood = rows()
        for (id, name) in [("shoulders", "Shoulders"), ("pull-b", "Pull B"), ("push-a", "Push A")] {
            tap("chooser.row.routine.\(id)")
            XCTAssertTrue(app.staticTexts["train.card.title"].label.hasPrefix(name), name)
            XCTAssertEqual(rows(), stood, "Choosing \(name) moved the list")
            XCTAssertFalse(element("train.workout").exists, "Choosing \(name) started it")
        }
        // And from a routine's own page.
        app.staticTexts["train.card.title"].tap()
        XCTAssertTrue(element("train.routine-page").waitForExistence(timeout: 10))
        XCTAssertTrue(element("train.routine.total").waitForExistence(timeout: 10))
        XCTAssertTrue(wordsWithDrawnCommas().contains("4 sets 80 kg × 8"))
        photograph("ipad-routine")
        tap("train.start")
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
        let card = element("phone.fitness.guide")
        XCTAssertFalse(card.frame.intersects(app.buttons["train.bar"].frame))
        tap("phone.fitness.close")
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        tap("phone.resources.EquipmentWeapon")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["train.bar"].exists)
    }
}
