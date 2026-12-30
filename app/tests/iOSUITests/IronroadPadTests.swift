import XCTest

/// The iPad as a player uses it, in two journeys. `tools/scripts/app_check.py --full` runs the first; the second plays
/// against a real server: `tools/qa/check_train.py phone --routine r-legs-a --test IronroadPadTests/testAWholeLift`.
@MainActor
final class IronroadPadTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    override func tearDownWithError() throws {
        app?.terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world"] + arguments
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func see(_ element: XCUIElement, _ words: String, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), words, line: line)
    }

    private func isGone(_ element: XCUIElement, _ words: String, line: UInt = #line) {
        XCTAssertTrue(element.waitForNonExistence(timeout: 20), words, line: line)
    }

    private func isTrue(_ words: String, within seconds: TimeInterval = 15, line: UInt = #line,
                        _ condition: @escaping @MainActor () -> Bool) {
        let isIt = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in MainActor.assumeIsolated { condition() } }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [isIt], timeout: seconds), .completed, words, line: line)
    }

    private func tap(_ identifier: String, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        see(button, identifier, line: line)
        button.tap()
    }

    private func turn(_ orientation: UIDeviceOrientation, line: UInt = #line) {
        XCUIDevice.shared.orientation = orientation
        isTrue("The app did not turn with the iPad", line: line) { [app] in
            (app!.frame.width > app!.frame.height) == orientation.isLandscape
        }
    }

    // MARK: - Every page, turned and dragged on

    private func routine(_ id: String) -> XCUIElement { element("chooser.row.routine.\(id)") }

    /// Picked up as a finger does it: held until it lifts, then let go once it is over the place.
    private func drag(_ from: XCUIElement, to: XCUIElement, line: UInt = #line) {
        see(from, "\(from)", line: line)
        from.press(forDuration: 1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.6)
    }

    /// The sample server refuses every change to the week. Its refusal shows that letting go asked for one.
    private func wasAsked(_ words: String, line: UInt = #line) {
        let alert = app.alerts.firstMatch
        see(alert, words, line: line)
        alert.buttons.firstMatch.tap()
        isGone(alert, "The refusal stayed", line: line)
    }

    func testEveryPageOpensTurnsAndTakesADrag() {
        // The week: today is Wednesday 7, and the page is open on Thursday 8.
        launch("--ironroad-xp-forecast-demo=mid", "--ironroad-xp-forecast-refuses-changes",
               "--ironroad-open=plan/2026-10-08", "--ironroad-open=log/workout/1")
        drag(routine("r-push-a"), to: element("phone.forecast.plan.day.5"))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "A day that is over took a routine")
        drag(element("pad.plan.session.plan-03"), to: element("phone.forecast.plan.day.11"))
        wasAsked("Letting go over Sunday did not move the session")
        drag(routine("r-push-a"), to: element("phone.forecast.plan.day.11"))
        wasAsked("Letting go over Sunday did not add the routine")
        tap("pad.plan.back")
        // The first way out of a week with something in it plays its forecast.
        let forecast = app.buttons["phone.forecast.reveal.continue"].firstMatch
        see(forecast, "The first forecast did not play")
        isTrue("The first forecast does not end") { forecast.isEnabled }
        forecast.tap()
        isGone(forecast, "The first forecast stayed")
        drag(element("phone.forecast.day.8"), to: element("phone.forecast.day.11"))
        wasAsked("Letting go over Sunday on Home did not move the session")

        // The tabs, and a workout that stays open however the iPad is held.
        tap("phone.navigation.adventure-log")
        see(element("pad.log.page"), "The Log did not open")
        let workout = app.staticTexts["PUSH A"] // as the open workout is headed, not as the list names it
        see(workout, "The workout did not open")
        turn(.portrait)
        see(workout, "The workout closed as the iPad was turned")
        // The iPad's own turning may still be going on after the page has its new shape.
        // XCTest takes the open page's outline for something in the way of some tabs, Skills among them, so ask another.
        let settled = app.buttons["phone.navigation.inventory"]
        isTrue("The tabs cannot be tapped in portrait") { settled.isHittable }
        tap("phone.navigation.skills")
        see(element("pad.skills.screen"), "Skills did not open in portrait")
        turn(.landscapeLeft)
        see(element("pad.skills.screen"), "Skills closed as the iPad was turned")
        // A keyboard opens the pages too. The first Command after a launch goes to iPadOS, not to the app.
        app.typeKey("k", modifierFlags: .command)
        app.typeKey(",", modifierFlags: .command)
        see(element("pad.settings"), "Command-comma did not open Settings")
        tap("phone.navigation.home")
        see(element("phone.home.screen"), "Home did not open")
        tap("phone.navigation.home")
        isGone(element("phone.shell.overlay"), "The open page's own tab did not close it")
        see(element("phone.map.screen"), "The map is not behind the pages")

        // Kit goes on to the body, and off it into the space it is let go over.
        launch("--ironroad-inventory-review", "--ironroad-mixing-review", "--ironroad-kit-review",
               "--ironroad-review-art-slots", "--ironroad-open=kit")
        func held(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "identifier ENDSWITH %@", ".content.\(id)")).firstMatch
        }
        let cuirass = held("bag:plate_cuirass")
        see(cuirass, "The bag did not open")
        cuirass.press(forDuration: 0.1, thenDragTo: element("phone.equipment.slot.body"))
        isGone(cuirass, "The cuirass is still in the bag")
        see(held("bag:strongmans_harness"), "What it replaced is not in the bag")
        element("phone.equipment.slot.head").press(forDuration: 0.1, thenDragTo: element("phone.inventory.slot.18"))
        see(element("phone.inventory.slot.18.content.bag:ironbound_headguard"), "The headguard did not land where it was let go")

        // In with Apple, and out. Nothing here reaches Apple or a server.
        launch()
        openConnection()
        press("phone.settings.sign-in")
        see(element("phone.settings.sign-in.words"), "Nothing says that it is waiting to be let in")
        press("phone.settings.sign-in")
        isGone(element("phone.settings.sign-in"), "Signing in did not finish")
        openConnection()
        see(element("phone.settings.signed-in"), "The player is not signed in")
        XCTAssertFalse(element("phone.settings.server-url").exists, "The address can be changed under a signed-in player")
        press("phone.settings.sign-out")
        press("phone.settings.sign-out.confirm")
        isGone(element("phone.settings.signed-in"), "The player is still signed in")
    }

    private func openConnection() {
        tap("phone.navigation.settings")
        see(element("phone.settings.connectors"), "Settings did not open")
        element("phone.settings.connectors").tap()
        see(element("phone.settings.connection"), "Connectors did not open")
        element("phone.settings.connection").tap()
    }

    /// Drags the page's own side, as the list on the left does not move, until the control can be tapped.
    private func press(_ identifier: String, line: UInt = #line) {
        let target = element(identifier)
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.75))
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.4))
        for _ in 0..<6 where !(target.exists && target.isHittable) { low.press(forDuration: 0.05, thenDragTo: high) }
        isTrue("\(identifier) cannot be tapped", line: line) { target.exists && target.isHittable }
        target.tap()
    }

    // MARK: - A lift, on the practice server

    /// One tap on a count logs the set in hand.
    private func log(_ count: Int, rows: Int, line: UInt = #line) {
        tap("train.rep.\(count)", line: line)
        waitForRows(rows, line: line)
    }

    /// Left while its clock runs, the road stays shut for the rests after it.
    private func keepToTheSets(line: UInt = #line) {
        see(element("train.rest-road"), "The road did not open")
        tap("train.road.back", line: line)
        isTrue("The road did not shut", line: line) { [app] in !app!.buttons["train.road.back"].exists }
    }

    private func waitForRows(_ count: Int, line: UInt = #line) {
        isTrue("There are not \(count) sets logged", line: line) { [app] in
            app!.descendants(matching: .any).matching(identifier: "train.row.logged").count == count
        }
    }

    func testAWholeLift() async throws {
        let server = try PracticeServer()
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-home-first"]
        app.launch()
        try server.connect(app, in: self)
        turn(.landscapeLeft)
        tap("phone.navigation.train")
        app.tickRoutine("r-legs-a")
        tap("chooser.press")
        see(element("train.workout"), "START did not open the workout")

        log(8, rows: 1)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"] // the first rest asks for alerts
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        keepToTheSets()
        for row in 2...4 { log(6, rows: row) }
        // A weight typed and not yet logged is kept as the iPad is turned.
        tap("train.weight")
        let weight = app.textFields["train.weight.typed"]
        see(weight, "No weight can be typed")
        weight.tap()
        weight.typeText("62.5")
        for way in [UIDeviceOrientation.portrait, .landscapeLeft] {
            turn(way)
            isTrue("The typed weight was lost as the iPad was turned") { weight.exists && weight.value as? String == "62.5" }
        }
        log(7, rows: 5)

        // Closed half-way and opened again, it goes on where it was.
        app.terminate()
        app.launch()
        tap("train.bar")
        waitForRows(5)
        tap("train.next-exercise")
        for round in 1...3 {
            log(8, rows: round - 1)
            log(12, rows: round)
        }

        // The finish counts up, and then asks for the figures of its own instant.
        tap("train.finish")
        see(app.buttons["train.finish.save"], "Finish did not open its page")
        let total = Figure(words: app.staticTexts["train.finish.total"])
        isTrue("The total did not come to rest", within: 40) { total.hasStood(for: 6) }
        let shown = try XCTUnwrap(Int(total.last.filter(\.isNumber)))
        tap("train.finish.save")
        // It pours where the finish stood. A tap goes to its end, and the chest waits there or in the Log.
        let ending = app.buttons.matching(NSPredicate(format: "identifier IN {'train.finish.chest', 'train.finish.done'}")).firstMatch
        XCTAssertTrue(ending.waitForExistence(timeout: 50), "The pour did not end")
        isTrue("It was not paid what was shown") { [app] in Int(app!.staticTexts["train.finish.total"].label.filter(\.isNumber)) == shown }
        if ending.identifier == "train.finish.chest" {
            tap("train.finish.chest")
            tap("phone.outcome.reward-done")
        } else {
            tap("train.finish.done")
        }
        see(element("train.page"), "Closing the finish did not return to TRAIN")
        XCTAssertFalse(app.buttons["train.bar"].exists, "The bar outlived its workout")

        // Paid once, what was shown. Hevy's own copy of it is paid nothing and is not in the Log.
        try await server.check(ironroad: 1, hevy: 0, shown: shown)
        try await server.sendHevysCopy()
        try await server.check(ironroad: 1, hevy: 0, shown: shown)
        tap("phone.navigation.adventure-log")
        let logged = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'phone.workout.row.ironroad-'"))
        see(logged.firstMatch, "It is not in the Log")
        XCTAssertEqual(logged.count, 1)
    }
}

/// A figure that counts up on the screen, and how long it has stood still.
@MainActor
private final class Figure {
    private let words: XCUIElement
    private(set) var last = ""
    private var since = Date()

    init(words: XCUIElement) { self.words = words }

    func hasStood(for seconds: TimeInterval) -> Bool {
        if words.label != last { (last, since) = (words.label, Date()) }
        return Date().timeIntervalSince(since) >= seconds
    }
}
