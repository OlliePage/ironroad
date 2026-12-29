import XCTest

/// The Lock Screen's panel with the app closed, which only a real press can
/// show: iOS starts the app unseen, and without this test's launch arguments.
@MainActor
final class IronroadTrainPanelTests: XCTestCase {
    private let app = XCUIApplication(), system = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws { app.terminate() }

    /// `tools/qa/check_train.py phone --routine r-legs-a --panel --test IronroadTrainPanelTests/testLogSetWithTheAppClosed`.
    func testLogSetWithTheAppClosed() throws {
        let server = try PracticeServer()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app)
        tap(app, "phone.navigation.train")
        see(app, "chooser.press", 20)
        app.routineRow("r-legs-a").tap()
        tap(app, "chooser.press")
        allowHealth()
        tap(app, "train.rep.8")
        let allow = system.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        see(app, "train.rest-road")
        photographTheIsland()
        app.terminate()

        // The warm-up is done, so the panel has the first of the four sets.
        pullDownTheLockScreen()
        see(system, "train.panel.log")
        seeOnPanel("Set 1 of 4")
        photograph("panel-before")
        // Each of these starts the app again by itself. The time first, while there is plenty of it.
        // When the rest ends, and not what is left of it: that goes on falling while the app starts.
        let before = restEnds()
        element(system, "train.panel.rest").tap()
        let isLonger = expectation(for: NSPredicate { [self] _, _ in restEnds() > before + 10 }, evaluatedWith: nil)
        wait(for: [isLonger], timeout: Self.coldStart)
        photograph("panel-after-15")
        // The set is six at 97.5 kg.
        for (button, words) in [("more", "× 7"), ("fewer", "× 6"), ("fewer", "× 5"), ("more", "× 6")] {
            app.terminate()
            element(system, "train.panel." + button).tap()
            seeOnPanel(words)
        }
        app.terminate()
        // The second lands on the button of the set after, which the first has just put there.
        let logSet = element(system, "train.panel.log").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        logSet.tap()
        logSet.tap()
        seeOnPanel("Set 2 of 4")
        photograph("panel-after")

        app.launch()
        tap(app, "train.bar")
        see(app, "train.rest-road")
        tap(app, "train.road.back")
        see(app, "train.rest-bar")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "train.row.logged").count, 2, "Two quick presses are one set")

        tap(app, "train.finish")
        // What has only just come up takes no tap for half a second.
        see(app, "train.finish.save")
        Thread.sleep(forTimeInterval: 1)
        tap(app, "train.finish.save")
        XCTAssertTrue(element(app, "train.finish.save").waitForNonExistence(timeout: 40), "It was not saved")
        XCUIDevice.shared.press(.home)
        pullDownTheLockScreen()
        XCTAssertTrue(element(system, "train.panel.log").waitForNonExistence(timeout: 10), "The panel is still there")
    }

    /// While a hold goes on the panel shows the set after it, whose buttons do
    /// nothing yet. Its rest stands still, and begins by itself as the hold ends.
    func testAHoldOnTheLockScreen() {
        _ = open("LockHold", seconds: 0)
        tap(app, "train.hold.start")
        // Five seconds to get into place, and then forty-five.
        let over = Date() + 50
        lock()
        see(system, "train.panel.log")
        photograph("hold-before")
        let before = panelWords()
        XCTAssertTrue(before.contains("1:30"), "The rest does not stand still: \(before)")
        for button in ["rest", "fewer", "more", "log"] {
            element(system, "train.panel." + button).tap()
            wait(until: Date() + 1.5)
            XCTAssertEqual(panelWords(), before, button)
        }
        app.terminate()
        wait(until: over + 5)
        photograph("hold-over")
        let left = secondsLeft()
        XCTAssertTrue((70..<90).contains(left), "\(left) seconds are left, five after the hold: \(panelWords())")
    }

    /// Nobody is there to redraw it at the end of the rest.
    func testARestRunsOutWithNoApp() {
        // Ninety-six seconds are left at the board's moment, which was eighty before the launch.
        let end = open("LockScreen", seconds: -80) + 96
        lock()
        app.terminate()
        photograph("rest-before")
        XCTAssertGreaterThan(secondsLeft(), 0)
        wait(until: end + 3)
        photograph("rest-over")
        XCTAssertTrue(system.staticTexts.matching(Self.isClock).firstMatch.exists, "No clock: \(panelWords())")
        XCTAssertEqual(secondsLeft(), 0, "\(panelWords())")
        XCTAssertTrue(element(system, "train.panel.log").exists)
    }

    /// A real run, by the iPhone's own GPS and Apple Health: the panel keeps up with it, and says so when the app has gone.
    /// Run it with `TEST_RUNNER_IRONROAD_MOVES=1` and the Simulator going at three metres a second:
    /// `xcrun simctl location <UDID> start --speed=3 --interval=1 0.001,0.001 0.05,0.001`.
    func testARunWithTheScreenLocked() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IRONROAD_MOVES"] != nil, "Only while the Simulator moves.")
        app.launchArguments = ["--ironroad-home-first", "--ironroad-train-fixture", "--ironroad-train-records-runs"]
        app.launch()
        tap(app, "phone.navigation.train")
        tap(app, "chooser.exercises")
        tap(app, "train.exercises.running.outdoor")
        tap(app, "train.run.start")
        allowHealth()
        let place = system.buttons["Allow While Using App"].firstMatch
        if place.waitForExistence(timeout: 15) { place.tap() }
        see(app, "train.run.distance", 60)
        lock()
        let far = system.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+\\.[0-9]{2} km")).firstMatch
        XCTAssertTrue(far.waitForExistence(timeout: 20), "The panel does not say how far")
        func metres() -> Double { (Double(far.label.dropLast(3)) ?? 0) * 1_000 }
        let from = (metres: metres(), at: Date())
        photograph("run-begun")
        for _ in 1...4 {
            wait(until: Date() + 15)
            let gone = metres() - from.metres, due = 3 * Date().timeIntervalSince(from.at)
            print("On the panel \(gone) m, on the road \(due) m")
            XCTAssertEqual(gone, due, accuracy: 25)
        }
        photograph("run-going")
        app.terminate()
        let closed = Date()
        XCTAssertTrue(system.staticTexts["Open Ironroad to carry on"].waitForExistence(timeout: 240), "It says nothing of the app having gone")
        print("It said so \(Int(Date().timeIntervalSince(closed))) seconds after the app was closed")
        photograph("run-closed")
        XCTAssertTrue(far.exists, "How far you came has gone")
    }

    /// The contract's photographs, which `train_contract.py capture` cannot take of a locked iPhone. Run it with
    /// `TEST_RUNNER_IRONROAD_LOCK_PHOTOS=<folder>`: one of each `Lock` board there.
    func testPhotographTheLockScreen() throws {
        let folder = try photographs()
        // Apple's two questions stand over the panel until they are answered.
        _ = open("LockScreen", seconds: 0)
        lock()
        wait(until: Date() + 2)
        for name in ["LockScreen", "LockRestOver", "LockNoRest", "LockAllDone", "LockWaiting", "LockHold", "LockLongName", "LockBodyWeight",
                     "LockRecord", "LockRecordNext", "RunLock", "RunLockBehind", "RunLockPlain", "RunLockNoHeart", "RunLockPause", "RunLockClock"] {
            let drawn = open(name, seconds: 10)
            lock()
            // The empty bar comes some seconds after the rest is over.
            wait(until: name == "LockRestOver" ? drawn + 5 : drawn)
            try save(name, in: folder)
        }
        // A run in the Dynamic Island, small and then held open.
        _ = open("RunLock", seconds: 0)
        XCUIDevice.shared.press(.home)
        wait(until: Date() + 2)
        try save("RunIsland", in: folder)
        holdTheIsland()
        try save("RunIslandOpen", in: folder)
    }

    /// Nobody writes to the panel once the app is closed, and two minutes later it says so. The home button would
    /// open an iPhone that is still lit, so the picture is taken first.
    func testPhotographThePanelOfAClosedApp() throws {
        let folder = try photographs()
        _ = open("RunLock", seconds: 0)
        lock()
        app.terminate()
        XCTAssertTrue(system.staticTexts["Open Ironroad to carry on"].waitForExistence(timeout: 240), "It says nothing of the app having gone")
        try save("RunLockOld", in: folder)
        for _ in 1...2 {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
            wait(until: Date() + 1)
        }
        try save("RunLockOld-lit", in: folder)
    }

    private func photographs() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["IRONROAD_LOCK_PHOTOS"], !path.isEmpty else {
            throw XCTSkip("Only for photographs, with TEST_RUNNER_IRONROAD_LOCK_PHOTOS.")
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// The moment at which the board's figures are true.
    private func open(_ board: String, seconds: Double) -> Date {
        app.launchArguments = ["--ironroad-train-state", board, "--ironroad-train-moment", String(Int(seconds * 1_000))]
        let asked = Date()
        app.launch()
        return asked + seconds + 1
    }

    private func wait(until moment: Date) { Thread.sleep(forTimeInterval: max(0, moment.timeIntervalSinceNow)) }

    /// Locked, and lit as a player looks at it. XCTest keeps its lock button to itself. Dimmed, the
    /// simulator draws a still picture of some minutes ahead, so the home button lights it.
    private func lock() {
        for _ in 1...2 {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
            wait(until: Date() + 1)
        }
        XCUIDevice.shared.press(.home)
        // The system asks once whether Ironroad may have a panel there.
        for answer in ["Allow", "Always Allow"] {
            let allow = system.buttons[answer].firstMatch
            if allow.waitForExistence(timeout: 1) { allow.tap() }
        }
    }

    private func save(_ name: String, in folder: URL) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
    }

    // MARK: - Steps

    /// The first START asks whether lifts may be saved to Apple Health, over the workout.
    private func allowHealth() {
        let all = app.cells["UIA.Health.AuthSheet.AllCategoryButton"].firstMatch
        // On a busy Mac it is slow to come, and then takes the tap meant for the set.
        guard all.waitForExistence(timeout: 20) else { return }
        photograph("health-sheet")
        all.tap()
        let allow = app.buttons["UIA.Health.Allow.Button"].firstMatch
        for _ in 0..<3 where !allow.isHittable { app.swipeUp() }
        allow.tap()
        XCTAssertTrue(allow.waitForNonExistence(timeout: 10), "Health's question is still there")
    }

    /// Small, and held open, with the app behind the Home Screen. Only looked at: nothing here is asserted.
    private func photographTheIsland() {
        XCUIDevice.shared.press(.home)
        wait(until: Date() + 2)
        photograph("island")
        holdTheIsland()
        photograph("island-open")
        XCUIDevice.shared.press(.home)
        wait(until: Date() + 1)
    }

    private func holdTheIsland() {
        system.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.036)).press(forDuration: 1.2)
        wait(until: Date() + 1)
    }

    /// No test can lock an iPhone. This is the same cover with the same panels on it.
    private func pullDownTheLockScreen() {
        system.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.002))
            .press(forDuration: 0.1, thenDragTo: system.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.9)))
    }

    private func seeOnPanel(_ words: String, line: UInt = #line) {
        XCTAssertTrue(system.staticTexts.matching(Self.says(words)).firstMatch.waitForExistence(timeout: Self.coldStart), "The panel does not say \(words)", line: line)
    }

    private func panelWords() -> [String] {
        let words = ["Set ", " kg", " XP"].map { NSPredicate(format: "label CONTAINS %@", $0) } + [Self.isClock]
        return system.staticTexts.matching(NSCompoundPredicate(orPredicateWithSubpredicates: words)).allElementsBoundByIndex.map(\.label)
    }

    /// The iPhone's own clock has two figures before its colon. One that runs may be read out as minutes and seconds.
    private static let isClock = NSPredicate(format: "label MATCHES %@ OR label CONTAINS 'minute' OR label CONTAINS 'second'", "[0-9]:[0-9]{2}")

    /// A press starts the app from nothing. That took 14 seconds on a Mac with other builds going.
    private static let coldStart: TimeInterval = 40

    private func restEnds() -> Date { Date() + TimeInterval(secondsLeft()) }

    private func secondsLeft() -> Int {
        let clock = system.staticTexts.matching(Self.isClock).firstMatch
        guard clock.exists else { return 0 }
        let label = clock.label, figures = label.split { !$0.isNumber }.compactMap { Int($0) }
        return figures.count == 2 ? figures[0] * 60 + figures[1] : (figures.first ?? 0) * (label.contains("minute") ? 60 : 1)
    }

    private static func says(_ words: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@", words) }

    private func element(_ place: XCUIApplication, _ identifier: String) -> XCUIElement {
        place.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func see(_ place: XCUIApplication, _ identifier: String, _ seconds: TimeInterval = 10, line: UInt = #line) {
        XCTAssertTrue(element(place, identifier).waitForExistence(timeout: seconds), "\(identifier) did not come", line: line)
    }

    private func tap(_ place: XCUIApplication, _ identifier: String, line: UInt = #line) {
        see(place, identifier, line: line)
        element(place, identifier).tap()
    }

    private func photograph(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
