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

    // MARK: - Kept on the device

    /// iPhone and iPad.
    func testAWorkoutIsThereAfterTheAppIsClosed() throws {
        launch()
        startWorkout()
        app.terminate()
        app.launchArguments.append("--ironroad-train-keeps")
        app.launch()
        // Nothing opens over the player: it is one tap away.
        tap("train.bar")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10), "The workout did not come back")
        XCTAssertFalse(element("train.draft-problem").exists)
    }

    func testWhatIsWrongWithAKeptWorkoutIsSaid() throws {
        launch("--ironroad-train-draft", "newer")
        tap("phone.navigation.train")
        tap("train.start")
        let words = app.staticTexts["train.draft-problem"]
        XCTAssertTrue(words.waitForExistence(timeout: 10))
        XCTAssertTrue(words.label.hasPrefix("Update Ironroad to finish the workout already on this iP"), words.label)
        XCTAssertFalse(element("train.workout").exists, "START began a workout over one it cannot open")
        photograph("draft-newer")
        app.terminate()

        launch("--ironroad-train-draft", "damaged")
        tap("phone.navigation.train")
        XCTAssertTrue(words.waitForExistence(timeout: 10))
        photograph("draft-damaged")
        tap("train.start")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10), "A damaged workout stopped the next one")
        XCTAssertFalse(words.exists)
        app.terminate()

        launch("--ironroad-train-draft", "unwritable")
        startWorkout()
        XCTAssertTrue(words.waitForExistence(timeout: 10))
        photograph("draft-unwritable")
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

    private func exercise(is name: String, line: UInt = #line) {
        if UIDevice.current.userInterfaceIdiom == .phone {
            let words = app.staticTexts["train.exercise.name"], isIt = expectation(for: NSPredicate(format: "label == %@", name), evaluatedWith: words)
            XCTAssertEqual(XCTWaiter.wait(for: [isIt], timeout: 10), .completed, "\(words.label), not \(name)", line: line)
        }
    }

    private func reopen() {
        app.terminate()
        if !app.launchArguments.contains("--ironroad-train-keeps") { app.launchArguments.append("--ironroad-train-keeps") }
        app.launch()
        tap("train.bar")
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10), "The workout did not come back")
    }

    /// The whole of a routine with one exercise of every sort in it.
    func testASetIsOneTap() throws {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        launch()
        startWorkout()

        // Two warm-ups and a set, and the last of them taken back.
        for count in 1...3 { log(8, rows: count) }
        XCTAssertTrue(element("train.rest-bar").exists, "No rest began")
        let afterTwo = "\(total)"
        tap("train.undo")
        waitForRows(2, "undo")
        XCTAssertFalse(element("train.rest-bar").exists, "The rest outlived its set")
        let isLess = expectation(for: NSPredicate { [self] _, _ in MainActor.assumeIsolated { total != afterTwo } }, evaluatedWith: nil)
        wait(for: [isLess], timeout: 10)

        // To failure, and the next one heavier.
        let inHand = app.buttons.matching(identifier: "train.block").element(boundBy: 2)
        inHand.tap()
        tap("train.kind.failure")
        XCTAssertTrue(element("train.panel.kind").waitForNonExistence(timeout: 5))
        XCTAssertEqual(inHand.label, "F")
        log(8, rows: 3)
        tap("train.weight")
        XCTAssertTrue(app.buttons["train.weight.more"].waitForExistence(timeout: 5))
        tap("train.weight.more")
        let heavier = expectation(for: NSPredicate(format: "label CONTAINS '82.5'"), evaluatedWith: app.buttons["train.weight"])
        wait(for: [heavier], timeout: 5)
        photograph("weight-open")
        for count in 4...6 { log(8, rows: count) }

        // On to the superset: a set of one, then of the other, with no rest between.
        tap("train.next-exercise")
        exercise(is: "Lateral Raise")
        log(15, rows: 0)
        exercise(is: "Rope Pushdown")
        XCTAssertFalse(element("train.rest-bar").exists, "A rest came between the two of a superset")
        log(12, rows: 1)
        exercise(is: "Lateral Raise")
        XCTAssertTrue(element("train.rest-bar").waitForExistence(timeout: 5))
        for round in 2...3 {
            tap("train.rep.15")
            exercise(is: "Rope Pushdown")
            tap("train.rep.12")
            if round == 2 { exercise(is: "Lateral Raise") }
        }

        // A hold is logged by its seconds.
        tap("train.next-exercise")
        exercise(is: "Plank")
        for count in 1...3 { log(45, rows: count) }

        // A run by its clock, through a closed app.
        tap("train.next-exercise")
        exercise(is: "Sprints")
        tap("train.start-now")
        XCTAssertTrue(app.buttons["train.done"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("train.rest-bar").exists, "The rest went on under the run")
        reopen()
        XCTAssertTrue(app.buttons["train.done"].waitForExistence(timeout: 5), "The run's clock stopped with the app")
        app.buttons["train.done"].doubleTap()
        waitForRows(1, "DONE twice")
        photograph("sprint-logged")
        // Or by a time that is typed.
        app.buttons["train.time"].tap()
        let typed = app.textFields["train.typed"]
        XCTAssertTrue(typed.waitForExistence(timeout: 5))
        typed.typeText("135")
        photograph("time-typed")
        tap("train.done")
        waitForRows(2, "1:35 typed")
        XCTAssertTrue(app.staticTexts["1:35"].exists)

        // Left for the Log and come back to, and closed and opened: all as it was.
        let before = "\(total)"
        if UIDevice.current.userInterfaceIdiom == .phone { tap("train.shrink") }
        tap("phone.navigation.adventure-log")
        tap("train.bar")
        waitForRows(2, "back from the Log")
        XCTAssertEqual(total, before)
        reopen()
        waitForRows(2, "opened again")
        XCTAssertEqual(total, before)
    }

    /// iPhone and iPad: only a tap on a count logs, and only a choice changes a set.
    func testLookingChangesNothing() throws {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        launch()
        startWorkout()
        let before = "\(total)", aim = app.buttons["train.rep.10"]
        XCTAssertTrue(aim.waitForExistence(timeout: 10))
        // Slowly, from one cell to another: a tap that wanders is not one.
        let start = aim.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -170, dy: 0)))
        waitForRows(0, "a swipe")
        XCTAssertEqual(total, before)
        XCTAssertLessThan(aim.frame.midX, element("train.set").frame.midX - 60, "The strip did not move")
        // Another weight leaves it where it was swiped to.
        let place = aim.frame.midX
        tap("train.weight")
        tap("train.weight.more")
        XCTAssertEqual(aim.frame.midX, place, accuracy: 1)
        app.buttons["train.weight"].tap()
        XCTAssertTrue(app.buttons["train.weight.more"].waitForNonExistence(timeout: 5), "The weight did not close")
        // So does a tap on nothing, and the new weight stays.
        tap("train.weight")
        XCTAssertTrue(app.buttons["train.weight.more"].waitForExistence(timeout: 5))
        let chosen = app.buttons["train.weight"].label
        element("train.total").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["train.weight.more"].waitForNonExistence(timeout: 5), "A tap outside did not close the weight")
        XCTAssertEqual(app.buttons["train.weight"].label, chosen)

        let block = app.buttons.matching(identifier: "train.block").element(boundBy: 0), mark = block.label
        block.tap()
        XCTAssertTrue(element("train.panel.kind").waitForExistence(timeout: 5))
        photograph("kind-open")
        element("train.panel.scrim").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
        XCTAssertTrue(element("train.panel.kind").waitForNonExistence(timeout: 5), "The dark did not close the kinds")
        XCTAssertEqual(block.label, mark)

        // Another exercise and back: the half done one waits as it was.
        log(10, rows: 1)
        app.descendants(matching: .any).matching(identifier: "train.exercise").element(boundBy: 1).tap()
        waitForRows(0, "another exercise")
        XCTAssertTrue(element("train.rest-bar").exists, "The rest stopped as another exercise was opened")
        app.descendants(matching: .any).matching(identifier: "train.exercise").element(boundBy: 0).tap()
        waitForRows(1, "back again")
    }

    /// The exercise that comes next opens as the rest ends, with nobody touching it.
    func testTheNextExerciseOpensByItself() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "The same on both")
        launch()
        startWorkout()
        for count in 1...6 { log(8, rows: count) }
        let next = app.buttons["train.next-exercise"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(next.frame.maxY, element("train.rest-bar").frame.minY, "The rest clock covers the button")
        photograph("next-exercise")
        for _ in 1...7 { tap("train.rest.less") }
        XCTAssertTrue(next.exists)
        XCTAssertTrue(next.waitForNonExistence(timeout: 50), "The next exercise did not open as the rest ended")
        waitForRows(0, "the next exercise")
    }

    /// iPhone and iPad.
    func testOneMoreSetAfterTheLast() throws {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-train-state", UIDevice.current.userInterfaceIdiom == .pad ? "PadSetsAllDone" : "SetsAllDone"]
        app.launch()
        waitForRows(3, "all done")
        XCTAssertEqual(app.buttons.matching(identifier: "train.finish").count, 1, "FINISH is there twice")
        XCTAssertFalse(element("train.rest-bar").exists)
        tap("train.add-set")
        XCTAssertTrue(app.buttons["train.weight"].waitForExistence(timeout: 5), "No panel for the added set")
        XCTAssertTrue(app.buttons["train.finish"].waitForExistence(timeout: 5))
    }

    /// `TrainShellTests.windows` has the sizes between; this turns the real iPad.
    func testTheWeightPanelSurvivesANarrowWindow() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        startWorkout()
        log(10, rows: 1)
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

    /// The real alert on the real Lock Screen's way in: asked for by the first
    /// rest, there when it ends, and one tap from the workout.
    func testARestThatEndsWhileAwayBringsTheWorkoutBack() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "The same on both")
        launch("--ironroad-train-alerts")
        startWorkout()
        tap("train.rep.10")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard"), allow = springboard.buttons["Allow"]
        // Only the first run on a device is asked.
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        // From two and a half minutes to three quarters of one.
        for _ in 1...7 { tap("train.rest.less") }
        tap("train.shrink")
        XCUIDevice.shared.press(.home)
        let alert = springboard.staticTexts["Rest is over"]
        XCTAssertTrue(alert.waitForExistence(timeout: 60), "No alert when the rest ended")
        photograph("rest-is-over")
        alert.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(element("train.workout").waitForExistence(timeout: 10), "The alert did not open the workout")
        XCTAssertFalse(element("phone.outcome.inbox").exists)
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

    /// Closed and opened again, with what was on the disk.
    private func comeBack(_ more: String...) {
        app.terminate()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world", "--ironroad-train-fixture", "--ironroad-train-keeps"] + more
        app.launch()
    }

    func testAFinishedWorkoutIsGoneOnWithAndThenSaved() throws {
        finishOne(answer: "pending")
        photograph("finish")
        let total = app.staticTexts["train.finish.total"].label
        tap("train.finish.keep-going")
        waitForRows(1, "gone on with")
        log(5, rows: 2)
        tap("train.finish")
        XCTAssertTrue(app.buttons["train.finish.save"].waitForExistence(timeout: 10))
        XCTAssertNotEqual(app.staticTexts["train.finish.total"].label, total)
        // The app may close on this page too.
        comeBack("--ironroad-train-answer", "pending")
        tap("train.bar")
        tap("train.finish.save")
        words("train.finish.caption", are: "XP on its way")
        words("train.finish.saved", are: "Saved")
        photograph("finish-waiting")
        done()
    }

    func testDiscardAsksOnlyWhenThereIsSomethingToLose() throws {
        turnForThisDevice()
        launch()
        startWorkout()
        tap("train.finish")
        XCTAssertTrue(app.buttons["train.finish.discard"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["train.finish.save"].exists, "There is nothing to save")
        photograph("finish-empty")
        tap("train.finish.discard")
        isGone("train.finish.page")
        XCTAssertFalse(app.buttons["train.bar"].exists)
        tap("train.start")
        log(10, rows: 1)
        tap("train.finish")
        tap("train.finish.discard")
        XCTAssertTrue(app.staticTexts["Discard 1 set?"].waitForExistence(timeout: 5))
        photograph("finish-discard")
        tap("train.discard.keep")
        isGone("train.panel.discard")
        XCTAssertTrue(app.buttons["train.finish.save"].exists)
        tap("train.finish.discard")
        tap("train.discard.discard")
        isGone("train.finish.page")
        XCTAssertTrue(element("train.page").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["train.bar"].exists)
        // It is nowhere on the disk either.
        comeBack()
        XCTAssertTrue(app.buttons["phone.navigation.train"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["train.bar"].waitForExistence(timeout: 3))
    }

    func testAWorkoutWithNoSignalWaitsInTheLogAndThenGoes() throws {
        finishOne(answer: "none")
        tap("train.finish.save")
        words("train.finish.saved", are: "Saved on this \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")")
        words("train.finish.note", are: "Sends when there is signal")
        photograph("finish-no-signal")
        done()
        tap("phone.navigation.adventure-log")
        words("train.unsent.words", are: "Waiting to be sent")
        XCTAssertFalse(app.buttons["train.unsent.remove"].exists, "One that only waits cannot be removed")
        photograph("log-waiting")
        comeBack("--ironroad-train-answer", "none")
        tap("phone.navigation.adventure-log")
        words("train.unsent.words", are: "Waiting to be sent")
        comeBack("--ironroad-train-answer", "pending")
        tap("phone.navigation.adventure-log")
        isGone("train.unsent.words")
    }

    func testOneAlreadyInTheLogIsAskedAbout() throws {
        finishOne(answer: "there")
        tap("train.finish.save")
        XCTAssertTrue(app.buttons["train.there.keep-one"].waitForExistence(timeout: 15))
        photograph("finish-twice")
        // Beside the question, which puts it away and settles nothing.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        isGone("train.panel.there")
        tap("train.finish.save")
        tap("train.there.keep-both")
        words("train.finish.saved", are: "Saved")
        done()

        // Closed on the question, it is asked on TRAIN and in the Log.
        finishOne(answer: "there")
        tap("train.finish.save")
        XCTAssertTrue(app.buttons["train.there.keep-one"].waitForExistence(timeout: 15))
        comeBack("--ironroad-train-answer", "there")
        tap("phone.navigation.train")
        words("train.unsent.words", are: "Already in your Log")
        photograph("train-asks")
        tap("phone.navigation.adventure-log")
        // TRAIN stays under the Log with the same row. The Log's is the later of the two,
        // and is touched by its place: an iPad on its side says that neither can be.
        let keepOne = app.buttons.matching(identifier: "train.unsent.keep-one").element(boundBy: 1)
        XCTAssertTrue(keepOne.waitForExistence(timeout: 10), "The Log does not ask")
        photograph("log-asks")
        keepOne.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        isGone("train.unsent.words")
    }

    func testOneTheServerWillNotTakeIsKeptUntilItIsRemoved() throws {
        finishOne(answer: "refused")
        tap("train.finish.save")
        words("train.finish.note", are: "Ironroad could not take this workout so it has no XP.")
        photograph("finish-refused")
        done()
        tap("phone.navigation.adventure-log")
        words("train.unsent.words", are: "Ironroad could not take this workout so it has no XP.")
        photograph("log-refused")
        tap("train.unsent.remove")
        words("train.unsent.words", are: "It can't be brought back.")
        tap("train.unsent.keep")
        tap("train.unsent.remove")
        tap("train.unsent.remove-now")
        isGone("train.unsent.words")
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
