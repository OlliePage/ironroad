import XCTest

/// A run from the tile on TRAIN to the chest. It goes by itself, faster than
/// anybody runs, so a kilometre takes seconds (`RunProof`).
@MainActor
final class TrainRunTests: XCTestCase {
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

    private func photograph(_ name: String) {
        let shot = app.screenshot()
        if let folder = ProcessInfo.processInfo.environment["TRAIN_PHOTOS"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
        let kept = XCTAttachment(screenshot: shot)
        (kept.name, kept.lifetime) = (name, .keepAlways)
        add(kept)
    }

    private func element(_ identifier: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: identifier).firstMatch }

    private func tap(_ identifier: String, line: UInt = #line) {
        let buttons = app.buttons.matching(identifier: identifier)
        XCTAssertTrue(buttons.firstMatch.waitForExistence(timeout: 20), identifier, line: line)
        // A page that was left stays behind the one in front, and the list is on both Home and TRAIN.
        (buttons.count > 1 ? buttons.allElementsBoundByIndex.first(where: \.isHittable) ?? buttons.firstMatch : buttons.firstMatch).tap()
    }

    private func see(_ identifier: String, line: UInt = #line) {
        XCTAssertTrue(element(identifier).waitForExistence(timeout: 20), identifier, line: line)
    }

    private func openRun(_ exercise: String = "running.outdoor", _ more: String...) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-train-fixture", "--ironroad-train-run", "90"] + more
        app.launch()
        if !element("train.page").waitForExistence(timeout: 20) { tap("phone.navigation.train") }
        photograph("01 Train")
        tap("chooser.exercises")
        photograph("01b Exercises")
        tap("train.exercises.\(exercise)")
        see("train.run.setup")
    }

    /// From the finish to TRAIN: who won the race over the pour, the forge from its first blow, the chest.
    /// With `racesAgain` it leaves for the same race.
    private func collect(racesAgain: Bool = false) {
        tap("train.finish.save")
        if racesAgain {
            // Finish was pressed on the way, so the ghost ran on and won.
            see("train.run.race.title")
            XCTAssertTrue(element("train.run.race.title").label.hasPrefix("You stopped at "), element("train.run.race.title").label)
        }
        XCTAssertTrue(app.buttons["train.run.forge"].waitForExistence(timeout: 40), "The XP did not end on the forge")
        XCTAssertEqual(element("train.finish.caption").label, "XP")
        photograph("06 Poured")
        app.buttons["train.run.forge"].tap()
        sleep(3)
        photograph("07 Forge")
        tap("phone.forge.skip")
        XCTAssertTrue(app.buttons["train.finish.chest"].waitForExistence(timeout: 10), "No chest after the forge")
        photograph("08 Forged")
        if racesAgain {
            // The chest is kept in the Log.
            tap("train.run.race.again")
            see("train.run.setup")
            XCTAssertTrue(element("train.target.figure").label.hasPrefix("5 "), "The next race is not as far")
            photograph("09 The same race")
            tap("train.run.close")
        } else {
            tap("train.finish.chest")
            // Its server is not there, so the chest stays shut and the page lets go.
            tap("train.finish.done")
        }
        see("train.page")
        XCTAssertFalse(element("train.run.done").exists)
    }

    func testARunFromTheTileToTheChest() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        openRun()
        if !element("train.target.figure").exists { tap("train.target.distance") }
        let far = element("train.target.figure")
        for _ in 0..<40 where !far.label.hasPrefix("5 ") { app.buttons[(Double(far.label.prefix { $0 != " " }) ?? 0) < 5 ? "train.target.more" : "train.target.less"].tap() }
        XCTAssertTrue(far.label.hasPrefix("5 "), "Set to \(far.label)")
        photograph("02 How far")
        tap("train.run.start")
        see("train.run.looking")
        // It opens as whoever was here last left it.
        if element("train.run.show-road").waitForExistence(timeout: 10) { tap("train.run.show-road") }
        see("train.run.distance")
        let aKilometre = expectation(for: NSPredicate { [app] _, _ in
            (Double(app?.descendants(matching: .any).matching(identifier: "train.run.distance").firstMatch.label ?? "") ?? 0) > 1.2
        }, evaluatedWith: nil)
        wait(for: [aKilometre], timeout: 60)
        photograph("03 Numbers")
        tap("train.run.pause")
        see("train.run.paused-for")
        let stood = element("train.run.distance").label
        sleep(2)
        XCTAssertEqual(element("train.run.distance").label, stood, "A paused run went on")
        photograph("04 Paused")
        tap("train.run.resume")
        // The run before is there to race, so the page is the race's.
        see("train.run.race")
        // Finish is a pause, and Keep going is the same run.
        tap("train.run.finish")
        tap("train.finish.keep-going")
        see("train.run.race")
        XCTAssertGreaterThanOrEqual(Double(element("train.run.distance").label) ?? 0, Double(stood) ?? 99)
        tap("train.run.finish")
        see("train.run.both-times")
        sleep(5)
        photograph("05 Finish")
        tap("train.finish.discard")
        see("train.panel.discard")
        photograph("05b Discard")
        app.buttons["Keep it"].tap()
        collect(racesAgain: true)
    }

    /// Two medals from START, a third while it is held, and one won at the end.
    func testMedalsRunAlongAndOneIsWon() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        openRun("running.outdoor", "--ironroad-train-medal", "silver")
        // All of it stands over START without scrolling, with a pace open as well.
        tap("train.run.with.setPace")
        see("train.run.pace.faster")
        let medal = element("train.run.medal.gold.off")
        XCTAssertTrue(medal.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(medal.frame.maxY, app.buttons["train.run.start"].frame.minY, "The medals are under START")
        photograph("19 A pace open")
        tap("train.run.with.lastTime")
        photograph("20 Medals off")
        tap("train.run.medal.gold.off")
        tap("train.run.medal.bronze.off")
        see("train.run.medal.gold.on")
        see("train.run.medal.silver.off")
        photograph("21 Two medals on")
        tap("train.run.start")
        if element("train.run.show-road").waitForExistence(timeout: 10) { tap("train.run.show-road") }
        see("train.run.road")
        sleep(8)
        photograph("22 On the road")
        // The same run on its map, with the same three ways to look at it.
        tap("train.view.map")
        see("train.run.map")
        sleep(3)
        photograph("22 On the map")
        tap("train.run.show-figures")
        see("train.run.medal-gap.gold")
        XCTAssertFalse(element("train.run.medal-gap.silver").exists, "Silver was not switched on")
        photograph("23 In numbers")
        tap("train.run.show-road")
        tap("train.run.pause")
        see("train.run.medal.bronze.on")
        tap("train.run.medal.silver.off")
        see("train.run.medal.silver.on")
        photograph("24 Paused, silver on")
        tap("train.run.resume")
        tap("train.run.show-figures")
        see("train.run.medal-gap.silver")
        tap("train.run.finish")
        tap("train.finish.save")
        see("train.medal.climb")
        sleep(3)
        photograph("25 On the steps")
        XCTAssertTrue(app.buttons["train.run.forge"].waitForExistence(timeout: 40), "The climb held up the XP")
        photograph("26 With its medal")
    }

    func testARunOnAnIPadHasItsDistanceTyped() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        openRun()
        photograph("02 How far")
        tap("train.run.start")
        see("train.run.clock")
        XCTAssertFalse(element("train.run.distance").exists, "An iPad cannot say how far it is")
        sleep(6)
        photograph("03 Clock")
        tap("train.run.pause")
        see("train.run.paused")
        photograph("04 Paused")
        tap("train.run.finish")
        let field = app.textFields["train.run.typed"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let before = element("train.finish.total").label
        field.tap()
        field.typeText("3.00\n")
        XCTAssertNotEqual(element("train.finish.total").label, before, "The XP did not follow what was typed")
        XCTAssertEqual(field.value as? String, "3.00")
        sleep(4)
        photograph("05 Finish")
        collect()
    }

    /// On either device nothing measures a row, so the river goes by the clock and the metres are typed.
    func testARowHasItsMetresTyped() throws {
        openRun("rowing.indoor")
        photograph("30 How far to row")
        tap("train.run.start")
        if app.buttons["train.run.show-road"].waitForExistence(timeout: 10) { app.buttons["train.run.show-road"].tap() }
        see("train.run.road")
        XCTAssertFalse(element("train.run.distance").exists, "Nothing can say how far it is")
        sleep(3)
        photograph("31 On the river")
        tap("train.run.finish")
        let field = app.textFields["train.run.typed"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let before = element("train.finish.total").label
        field.tap()
        field.typeText("3000\n")
        // The number keys have no return on iPhone, so the name above the field is touched.
        if app.keyboards.firstMatch.exists { element("train.run.name").tap() }
        XCTAssertEqual(field.value as? String, "3000")
        XCTAssertNotEqual(element("train.finish.total").label, before, "The XP did not follow what was typed")
        photograph("32 A row's finish")
        collect()
    }

    /// On either device a gym's bike that says nothing has a clock, and is told how far and how hard at the end.
    func testARideOnAGymsBikeHasItsDistanceAndWattsTyped() throws {
        openRun("cycling.indoor")
        XCTAssertEqual(element("train.run.kind").label, "Gym bike")
        photograph("50 How far to ride")
        tap("train.run.start")
        if app.buttons["train.run.show-road"].waitForExistence(timeout: 10) { app.buttons["train.run.show-road"].tap() }
        see("train.run.road")
        XCTAssertFalse(element("train.run.distance").exists, "Nothing can say how far it is")
        sleep(3)
        photograph("51 On the bicycle")
        tap("train.run.finish")
        type(["train.run.typed": "12.5", "train.run.typed-watts": "185"])
        photograph("52 A ride's finish")
        collect()
    }

    /// The same bike with a heart to hear: a ride picked from History is on the road, it runs on and wins when you stop, and the next race is against it again.
    /// The recorder is the app's own (`HeartRaceTrial`).
    func testARideIsRacedByHeartRate() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        openRun("cycling.indoor", "--ironroad-heart-race")
        see("train.run.hearts.lastTime")
        tap("train.run.hearts.picked")
        see("train.run.hearts.history")
        sleep(1)
        photograph("53 Rides to race")
        app.buttons.matching(identifier: "train.run.hearts.history.row").element(boundBy: 2).tap()
        XCTAssertTrue(element("train.run.hearts.history").waitForNonExistence(timeout: 5))
        photograph("54 Whose heart to race")
        tap("train.run.start")
        see("train.run.heart-race")
        see("train.run.road")
        sleep(25)
        photograph("55 Raced by heart rate")
        XCTAssertTrue(element("train.run.heart-race.gap").label.contains("+"), element("train.run.heart-race.gap").label)
        tap("train.run.finish")
        tap("train.finish.save")
        see("train.run.race.title")
        XCTAssertTrue(element("train.run.race.title").label.hasPrefix("You stopped at "), element("train.run.race.title").label)
        photograph("56 Stopped short")
        tap("train.run.race.again")
        see("train.run.hearts.picked")
        photograph("57 The same heart again")
    }

    /// The first ride there has been: there is a speed to ride against, and it is told in km/h.
    func testARideOutdoorsAgainstASpeed() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        openRun("cycling.outdoor")
        see("train.run.with.no-rides")
        for _ in 0..<5 where !app.buttons["train.run.pace.faster"].isHittable { app.swipeUp() }
        tap("train.run.pace.faster")
        photograph("53 An outdoor ride")
        tap("train.run.start")
        if app.buttons["train.run.show-road"].waitForExistence(timeout: 10) { app.buttons["train.run.show-road"].tap() }
        see("train.run.road")
        see("train.run.distance")
        sleep(6)
        photograph("54 On the road")
        tap("train.run.pause")
        see("train.run.paused-for")
        photograph("55 Paused on the bicycle")
        tap("train.run.finish")
        XCTAssertEqual(element("train.run.name").label, "Outdoor cycle")
        XCTAssertFalse(app.textFields["train.run.typed-watts"].exists, "The road is paid by how far it was")
        collect()
    }

    /// A swim has no distance until it is typed in metres, and Save waits for it.
    func testASwimHasItsMetresTyped() throws {
        openRun("swimming.indoor")
        tap("train.target.none")
        photograph("40 A swim")
        tap("train.run.start")
        see("train.run.clock")
        sleep(3)
        photograph("41 Its clock")
        tap("train.run.finish")
        let field = app.textFields["train.run.typed"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["train.finish.save"].isEnabled, "It can be saved without a distance")
        XCTAssertFalse(element("train.finish.total").exists, "It shows XP without a distance")
        photograph("42 A swim with no distance")
        field.tap()
        field.typeText("400\n")
        if app.keyboards.firstMatch.exists { element("train.run.name").tap() }
        XCTAssertEqual(field.value as? String, "400")
        XCTAssertTrue(app.buttons["train.finish.save"].isEnabled, "It cannot be saved with one")
        photograph("43 A swim's finish")
        collect()
    }

    // MARK: - With the real recorder and a real server

    /// Recorded by the iPhone's own GPS and Apple Health, closed on the way, saved with
    /// no signal, and paid when there is some again. The Simulator runs at 4 m/s:
    /// `tools/qa/check_train.py phone --routine r-legs-a --walking --test TrainRunTests/testARealRunIsKeptAndPaid`.
    func testARealRunIsKeptAndPaid() async throws {
        let server = try PracticeServer()
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app)
        tap("phone.navigation.train")
        tap("chooser.exercises")
        tap("train.exercises.running.outdoor")
        tap("train.run.start")
        allow()
        // Health opens Settings at Passcode, once, on an iPhone that has none. A Simulator has none.
        if XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 5) { app.activate() }
        let far = element("train.run.distance")
        XCTAssertTrue(far.waitForExistence(timeout: 60), "It never found where it is")
        reach(0.06)
        photograph("real-1 going")

        tap("train.run.pause")
        see("train.run.paused-for")
        let held = Double(far.label) ?? 0
        sleep(6)
        XCTAssertEqual(Double(far.label) ?? 0, held, accuracy: 0.011, "It went on while it was held")
        tap("train.run.resume")
        reach(held + 0.05)

        // Closed on the way and opened again, it is still going.
        let before = Double(far.label) ?? 0
        app.terminate()
        app.launch()
        XCTAssertTrue(far.waitForExistence(timeout: 30), "The run did not come back")
        XCTAssertGreaterThanOrEqual(Double(far.label) ?? 0, before - 0.02)
        // Run far enough to give the chest a chance, and at least 50 m since reopening.
        reach(max(before + 0.05, 0.31))
        photograph("real-2 opened again")

        try await server.stop()
        tap("train.run.finish")
        see("train.finish.save")
        sleep(5)
        photograph("real-3 finish")
        tap("train.finish.save")
        XCTAssertTrue(element("train.finish.saved").waitForExistence(timeout: 90), "It does not say it is kept")
        XCTAssertEqual(element("train.finish.caption").label, "XP waiting")
        photograph("real-4 no signal")

        try await server.start()
        XCUIDevice.shared.press(.home)
        app.activate()
        let paid = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'XP'"), object: element("train.finish.caption"))
        XCTAssertEqual(XCTWaiter.wait(for: [paid], timeout: 90), .completed, "It was not paid when the signal came back")
        photograph("real-5 paid")
        try await isOnEveryPage(of: server, expectsForge: true)
    }

    /// A treadmill run by time, put in today from the week, is what TRAIN then opens at, already
    /// set. Taken out again, TRAIN opens on the routines, and on a lift planned the same way. Run as the one before, on an iPhone.
    func testARunPlannedForTodayIsWhatTrainOpensAt() throws {
        let server = try PracticeServer()
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app)
        func plan(_ identifier: String) {
            see(identifier)
            app.bringIntoView(identifier)
            tap(identifier)
        }
        plan("phone.home.forecast.toggle")
        plan("phone.home.forecast.set-up")
        plan("phone.forecast.plan.add")
        tap("chooser.exercises")
        photograph("plan-1 Exercises")
        tap("train.exercises.running.indoor")
        tap("train.target.time")
        let minutes = element("train.target.figure").label
        XCTAssertTrue(element("train.run.worth").waitForExistence(timeout: 20), "It does not say what it would pay")
        photograph("plan-2 the run")
        tap("train.run.start")
        see("phone.forecast.plan.change")
        photograph("plan-3 its day")

        tap("phone.navigation.train")
        // It is the first week planned, so its forecast plays on the way out.
        let forecast = app.buttons["phone.forecast.reveal.continue"].firstMatch
        XCTAssertTrue(forecast.waitForExistence(timeout: 20), "The first forecast did not play")
        for _ in 0..<20 where !forecast.isEnabled { _ = forecast.waitForNonExistence(timeout: 1) }
        forecast.tap()
        see("train.exercises.planned")
        photograph("plan-4 TRAIN")
        tap("train.exercises.running.indoor")
        see("train.run.setup")
        XCTAssertEqual(element("train.target.figure").label, minutes)
        tap("train.run.close")

        // Home is as it was left, at the week.
        tap("phone.navigation.home")
        plan("phone.forecast.plan.change")
        tap("train.run.remove")
        XCTAssertTrue(element("phone.forecast.plan.change").waitForNonExistence(timeout: 20), "It is still in the day")
        tap("phone.navigation.train")
        see("chooser.press")

        // One lift from the list of every exercise goes in at once, and START is on it.
        tap("phone.navigation.home")
        plan("phone.forecast.plan.add")
        tap("chooser.exercises")
        plan("train.exercises.all")
        see("train.list.search")
        element("train.list.equipment.barbell").tap()
        element("train.list.search").tap()
        element("train.list.search").typeText("Bench\n")
        photograph("plan-5 every exercise")
        // There are several, and any will do.
        see("train.list.exercise")
        element("train.list.exercise").tap()
        see("phone.forecast.plan.remove")
        photograph("plan-6 the lift in its day")
        tap("phone.navigation.train")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chooser.row.plan.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "TRAIN does not have the lift")
        see("chooser.reason")
        photograph("plan-7 TRAIN has the lift")
        XCTAssertTrue(app.buttons["chooser.press"].firstMatch.isEnabled)
    }

    /// A scripted finish goes through the ordinary Save action. The phone opens rewards
    /// from the saved result, while the landscape iPad shows them alongside the race.
    func testSavingARivalRowReachesWorkoutRewards() {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-train-state", pad ? "PadRow" : "Row",
                               pad ? "--ironroad-rival-loss" : "--ironroad-rival-win", "--ironroad-race-plays"]
        app.launch()
        if pad { XCUIDevice.shared.orientation = .landscapeLeft }
        see("train.run.rook.finish")
        let save = app.buttons["train.finish.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
        if !pad { tap("train.run.rook.rewards") }
        see("train.finish.total")
    }

    /// On a machine that is not there (`ScriptedMachineLink`), rowed by itself at 4 m/s. Its link goes a minute after
    /// it is joined and is back half a minute later, and the app is closed and opened in between.
    /// `tools/qa/check_train.py phone --routine r-legs-a --test TrainRunTests/testARowOnAMachineIsKeptAndPaid`.
    func testARowOnAMachineIsKeptAndPaid() async throws {
        let server = try startRow(on: "drop30")
        rowTo(20)
        photograph("row-1 on the river")
        XCTAssertTrue(app.staticTexts["Reconnecting"].firstMatch.waitForExistence(timeout: 90), "It does not say that the link is gone")
        let before = metres
        photograph("row-2 the link is gone")
        // As a player closes it, which keeps the row as it stands.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.wait(for: .runningBackgroundSuspended, timeout: 5), "It is still in front")
        app.terminate()
        app.launch()
        XCTAssertTrue(element("train.run.distance").waitForExistence(timeout: 30), "The row did not come back")
        XCTAssertGreaterThanOrEqual(metres, before)
        // What was rowed meanwhile is on the machine, and all of it counts.
        rowTo(before + 125)
        photograph("row-3 joined again")

        tap("train.run.finish")
        see("train.finish.save")
        XCTAssertFalse(app.textFields["train.run.typed"].exists, "The machine said how far, and it asks")
        photograph("row-4 finish")
        tap("train.finish.save")
        let paid = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'XP'"), object: element("train.finish.caption"))
        XCTAssertEqual(XCTWaiter.wait(for: [paid], timeout: 90), .completed, "It was not paid")
        photograph("row-5 paid")
        try await isOnEveryPage(of: server)
    }

    /// A gym's bike that says nothing is paid by the watts typed at the end, so it is ridden for a minute.
    /// `tools/qa/check_train.py phone --routine r-legs-a --test TrainRunTests/testARideOnAGymsBikeIsKeptAndPaid`.
    func testARideOnAGymsBikeIsKeptAndPaid() async throws {
        let server = try PracticeServer()
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app)
        tap("phone.navigation.train")
        tap("chooser.exercises")
        tap("train.exercises.cycling.indoor")
        tap("train.run.start")
        allow(location: false)
        if XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 5) { app.activate() }
        see("train.run.finish")
        sleep(60)
        tap("train.run.finish")
        type(["train.run.typed": "0.6", "train.run.typed-watts": "185"])
        photograph("ride-1 finish")
        tap("train.finish.save")
        try await isOnEveryPage(of: server, does: "cycling.easy.ride")
    }

    /// From its XP to the forge, the chest if it won one, Home, the Log and Skills: it is there once, with
    /// what was poured, and the server has paid that. `task` is the diary's that it does, where it surely does one.
    private func isOnEveryPage(of server: PracticeServer, does task: String? = nil, expectsForge: Bool = false) async throws {
        // The action appears once the last skill has been paid.
        let endings = NSPredicate(format: "identifier IN {'train.run.forge', 'train.finish.chest', 'train.finish.done'}")
        let next = app.buttons.matching(endings).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 60), "The pour did not end")
        XCTAssertEqual(element("train.finish.caption").label, "XP")
        let shown = try XCTUnwrap(Int(element("train.finish.total").label.filter(\.isNumber)))
        XCTAssertGreaterThan(shown, 0)
        if expectsForge { XCTAssertEqual(next.identifier, "train.run.forge") }
        if next.identifier == "train.run.forge" {
            next.tap()
            see("phone.forge.screen")
            // The first blow falls by itself after a run.
            let advance = app.buttons["phone.forge.advance"]
            XCTAssertTrue(advance.wait(for: \.label, toEqual: "View rewards", timeout: 30), "The forge did not finish")
            if expectsForge { photograph("paid-forge View rewards") }
            advance.tap()
            XCTAssertTrue(element("phone.forge.screen").waitForNonExistence(timeout: 10), "The forge stayed open")
            XCTAssertTrue(next.waitForExistence(timeout: 10), "Nothing came after the forge")
            XCTAssertNotEqual(next.identifier, "train.run.forge")
        }
        let openedChest = next.identifier == "train.finish.chest"
        if openedChest {
            next.tap()
            see("phone.outcome.reward-done")
            XCTAssertEqual(app.buttons["phone.outcome.reward-done"].label, "DONE")
            if expectsForge { photograph("paid-chest Rewards") }
            tap("phone.outcome.reward-done")
        } else {
            tap("train.finish.done")
        }
        XCTAssertTrue(element("train.run.done").waitForNonExistence(timeout: 10), "The finish stayed open")
        see("train.page")
        if let task {
            see("phone.diary.celebration.row.\(task)")
            photograph("paid-0 the diary has it")
        }
        closeTheDiary(within: 10)

        tap("phone.navigation.home")
        XCTAssertTrue(app.homeSays(shown), "Home does not have its \(shown) XP")
        photograph("paid-1 Home")
        closeTheDiary(within: 1)
        tap("phone.navigation.adventure-log")
        let logged = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'phone.workout.row.activity-health-'"))
        XCTAssertTrue(logged.firstMatch.waitForExistence(timeout: 40), "It is not in the Log")
        XCTAssertEqual(logged.count, 1)
        let row = logged.firstMatch.label.filter { $0 != "," }
        XCTAssertTrue(row.contains("+\(shown)"), "\(shown) was poured: \(row)")
        photograph("paid-2 the Log")
        try await server.check(outings: 1, shown: shown, level: app.totalLevel(), chestOpened: openedChest)
    }

    /// What was just done may do a diary's task. Its card comes over the page once the diaries have been read.
    private func closeTheDiary(within seconds: TimeInterval) {
        guard app.buttons["phone.diary.celebration.close"].firstMatch.waitForExistence(timeout: seconds) else { return }
        tap("phone.diary.celebration.close")
        XCTAssertTrue(element("phone.diary.celebration").waitForNonExistence(timeout: 10), "The diary's card is still there")
    }

    /// Into each field its words. The number keys have no return on iPhone, so the name above the fields is touched.
    private func type(_ words: KeyValuePairs<String, String>) {
        for (identifier, words) in words {
            let field = app.textFields[identifier]
            XCTAssertTrue(field.waitForExistence(timeout: 10), identifier)
            field.tap()
            field.typeText(words + "\n")
            if app.keyboards.firstMatch.exists { element("train.run.name").tap() }
            XCTAssertEqual(field.value as? String, words)
        }
    }

    /// Somebody left 2,000 m on the machine, and the player says nothing about them. Run as the one before.
    func testTheLastPersonsMetresAreNotMine() async throws {
        try startRow(on: "leftover") {
            self.see("train.run.machine.already")
            self.photograph("row-6 somebody's metres")
        }
        rowTo(4)
        XCTAssertLessThan(metres, 1_000, "Somebody else's metres are counted")
        photograph("row-7 from nothing")
        tap("train.run.finish")
        tap("train.finish.discard")
        see("train.panel.discard")
        tap("train.discard.discard")
        XCTAssertTrue(element("train.run.finish").waitForNonExistence(timeout: 10), "The row is still there")
    }

    /// A belt at 10 km/h, joined from START's own question. Run as the two before it.
    func testATreadmillRunIsKeptAndPaid() async throws {
        try startRow(on: "treadmill", "running.indoor", joinsAtStart: true)
        reach(0.05)
        photograph("treadmill-1 on the road")
        tap("train.run.pause")
        see("train.run.resume")
        let held = element("train.run.distance").label
        // The belt runs on without the player.
        sleep(5)
        XCTAssertEqual(element("train.run.distance").label, held)
        photograph("treadmill-2 held")
        tap("train.run.resume")
        reach((Double(held) ?? 0) + 0.02)
        tap("train.run.finish")
        see("train.finish.save")
        XCTAssertFalse(app.textFields["train.run.typed"].exists, "The machine said how far, and it asks")
        photograph("treadmill-3 finish")
        tap("train.finish.save")
        let paid = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'XP'"), object: element("train.finish.caption"))
        XCTAssertEqual(XCTWaiter.wait(for: [paid], timeout: 90), .completed, "It was not paid")
        photograph("treadmill-4 paid")
    }

    /// From the list of ten to the road or the river, on a machine that is joined.
    @discardableResult
    private func startRow(on script: String, _ exercise: String = "rowing.indoor", joinsAtStart: Bool = false,
                          beforeStart: () -> Void = {}) throws -> PracticeServer {
        let server = try PracticeServer()
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app)
        app.terminate()
        app.launchArguments = ["--ironroad-home-first", "--ironroad-machine=\(script)"]
        app.launch()
        tap("phone.navigation.train")
        tap("chooser.exercises")
        tap("train.exercises.\(exercise)")
        if joinsAtStart {
            let near = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'is near'"), object: element("train.run.machine.state"))
            XCTAssertEqual(XCTWaiter.wait(for: [near], timeout: 20), .completed, "The page has found no machine")
            tap("train.run.start")
            see("train.start.without")
            photograph("row-0 START asks")
            tap("train.start.join")
        } else {
            tap("train.run.machine")
            let machine = app.buttons["train.machines.row"].firstMatch
            XCTAssertTrue(machine.waitForExistence(timeout: 20), "No machine is in the list")
            photograph("row-0 machines")
            machine.tap()
            XCTAssertTrue(element("train.panel.machines").waitForNonExistence(timeout: 20), "The list is still open")
            beforeStart()
            tap("train.run.start")
        }
        allow(location: false)
        if XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 5) { app.activate() }
        XCTAssertTrue(element("train.run.distance").waitForExistence(timeout: 30), "The machine's distance is not there")
        return server
    }

    /// "1,234" on the page.
    private var metres: Int { Int(element("train.run.distance").label.filter(\.isNumber)) ?? 0 }

    private func rowTo(_ far: Int, line: UInt = #line) {
        let end = Date().addingTimeInterval(120)
        while Date() < end {
            if metres >= far { return }
            sleep(1)
        }
        XCTFail("It did not reach \(far) m", line: line)
    }

    private func reach(_ kilometres: Double, line: UInt = #line) {
        let far = element("train.run.distance"), end = Date().addingTimeInterval(90)
        while Date() < end {
            if (Double(far.label) ?? 0) >= kilometres { return }
            sleep(1)
        }
        XCTFail("It did not reach \(kilometres) km: \(far.exists ? far.label : "no distance")", line: line)
    }

    /// Apple's own questions before the first run: what goes in Health, then where it is, which a row on a machine is not asked.
    private func allow(location: Bool = true) {
        let all = app.cells["UIA.Health.AuthSheet.AllCategoryButton"].firstMatch
        if all.waitForExistence(timeout: 15) {
            photograph("real-0 Health")
            all.tap()
            for _ in 0..<3 {
                let next = app.buttons["UIA.Health.Allow.Button"].firstMatch
                // Below everything a run asks for, and iOS does not say it is there until it is in view.
                for _ in 0..<8 where !next.isHittable { app.swipeUp() }
                guard next.exists else { break }
                next.tap()
                if !next.waitForNonExistence(timeout: 5) { continue }
                guard app.buttons["UIA.Health.Allow.Button"].firstMatch.waitForExistence(timeout: 3) else { break }
            }
            // Reading as well brings a page of its own: how much to share. ALLOW is shut until it is answered.
            let everything = app.staticTexts["All Recorded Data and Future Data"].firstMatch
            if everything.waitForExistence(timeout: 5) {
                everything.tap()
                app.buttons["Allow"].firstMatch.tap()
                XCTAssertTrue(everything.waitForNonExistence(timeout: 10), "Health's question is still there")
            }
        }
        guard location else { return }
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allows = system.buttons["Allow While Using App"].firstMatch
        if allows.waitForExistence(timeout: 15) { allows.tap() }
    }
}
