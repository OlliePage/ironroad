import XCTest

/// The app on an iPad: the rail, a page beside it, and what stays open when the
/// iPad is turned. `scripts/app_check.py --full` runs these on an iPad.
@MainActor
final class IronroadPadTests: XCTestCase {
    private var app: XCUIApplication!
    private var hasPressed = false

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These need an iPad")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    override func tearDownWithError() throws {
        guard let app else { return }
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Failed interaction"; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ arguments: String...) { launch(arguments) }

    private func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-world"] + arguments
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tab(_ name: String) -> XCUIElement { app.buttons["phone.navigation.\(name)"] }

    /// The iPad's own turning may still be going on after the app's page has its new shape.
    private func canBeTapped(_ button: XCUIElement) -> Bool {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: button)
        return XCTWaiter().wait(for: [ready], timeout: 10) == .completed
    }

    private func turn(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let wide = orientation.isLandscape
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate { app, _ in
            MainActor.assumeIsolated {
                guard let frame = (app as? XCUIApplication)?.frame else { return false }
                return (frame.width > frame.height) == wide
            }
        }, object: app)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 15), .completed, "The app did not turn with the iPad")
    }

    func testTheTabsStandInOneColumnBesideTheirPageHoweverTheIPadIsHeld() {
        launch("--ironroad-demo-skills")
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            turn(orientation)
            let rail = element("phone.navigation.rail")
            XCTAssertTrue(rail.waitForExistence(timeout: 20))
            let page = element("phone.shell.overlay")
            XCTAssertTrue(page.waitForExistence(timeout: 10))
            XCTAssertEqual(rail.frame.minX, app.frame.minX, accuracy: 8)
            XCTAssertGreaterThanOrEqual(page.frame.minX, rail.frame.maxX - 1)
            // The page has the width, not an iPhone's worth of it.
            XCTAssertGreaterThan(page.frame.width, app.frame.width * 0.8)
            let tabs = ["map", "home", "inventory", "skills", "adventure-log", "settings"].map(tab)
            for button in tabs {
                // The open page's outline runs over its tab, which this check takes for something in the way.
                if button.identifier != "phone.navigation.skills" { XCTAssertTrue(canBeTapped(button), button.identifier) }
                XCTAssertEqual(button.frame.midX, rail.frame.midX, accuracy: 2)
            }
            XCTAssertTrue(zip(tabs, tabs.dropFirst()).allSatisfy { $0.frame.minY != $1.frame.minY })
        }
    }

    /// Nothing here reaches Apple or a server (`PhoneSignInReview.swift`).
    func testSigningInWithAppleOnAnIPadAndOut() {
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        func press(_ identifier: String) {
            let target = element(identifier)
            // On the page's own side: the list on the left does not move.
            let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.75))
            let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.4))
            for _ in 0..<6 where !(target.exists && target.isHittable) { low.press(forDuration: 0.05, thenDragTo: high) }
            XCTAssertTrue(canBeTapped(target), identifier)
            target.tap()
        }
        func openConnection() {
            tab("settings").tap()
            XCTAssertTrue(element("phone.settings.connection").waitForExistence(timeout: 10))
            element("phone.settings.connection").tap()
        }
        launch()
        XCTAssertTrue(tab("settings").waitForExistence(timeout: 20))
        openConnection()
        press("phone.settings.developer-disclosure")
        press("phone.settings.sign-in")
        XCTAssertTrue(element("phone.settings.sign-in.words").waitForExistence(timeout: 5))
        capture("iPad, waiting to be let in")
        press("phone.settings.sign-in")
        XCTAssertTrue(element("phone.settings.sign-in").waitForNonExistence(timeout: 10))
        openConnection()
        XCTAssertTrue(element("phone.settings.signed-in").waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.settings.server-url").exists)
        press("phone.settings.sign-out")
        capture("iPad, asked before signing out")
        press("phone.settings.sign-out.confirm")
        XCTAssertTrue(element("phone.settings.signed-in").waitForNonExistence(timeout: 5))
        XCTAssertEqual(element("phone.settings.connection.status").label, "Not connected yet.")
    }

    func testEveryTabOpensItsPageAndTheMapClosesIt() {
        launch("--ironroad-demo-skills")
        XCTAssertTrue(element("pad.skills.screen").waitForExistence(timeout: 20))
        for (name, screen) in [("home", "phone.home.screen"), ("adventure-log", "pad.log.page"),
                               ("settings", "pad.settings"), ("skills", "pad.skills.screen")] {
            tab(name).tap()
            XCTAssertTrue(element(screen).waitForExistence(timeout: 10), screen)
        }
        tab("skills").tap()
        XCTAssertTrue(element("phone.shell.overlay").waitForNonExistence(timeout: 10))
        XCTAssertTrue(element("phone.map.screen").exists)
    }

    // MARK: Keys

    /// A test can send letters and Command, but no arrow, Return or Escape: those are pressed by
    /// hand in the Simulator. The first Command it sends after a launch goes to iPadOS, not to the app.
    private func press(_ key: String) {
        if !hasPressed { app.typeKey("k", modifierFlags: .command); hasPressed = true }
        app.typeKey(key, modifierFlags: .command)
    }

    func testAKeyboardOpensTheTabs() {
        launch("--ironroad-demo-skills")
        XCTAssertTrue(element("pad.skills.screen").waitForExistence(timeout: 20))
        press(",")
        XCTAssertTrue(element("pad.settings").waitForExistence(timeout: 10))
        press("7") // the seventh tab down the rail
        XCTAssertTrue(element("phone.home.screen").waitForExistence(timeout: 10))
    }

    func testCommandFSearchesTheRoutines() {
        launch("--ironroad-xp-forecast-demo=mid", "--ironroad-open=plan/2026-10-08")
        XCTAssertTrue(routine("r-push-a").waitForExistence(timeout: 20))
        press("f")
        let search = element("phone.forecast.picker.search")
        let isTypedIn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: search)
        XCTAssertEqual(XCTWaiter().wait(for: [isTypedIn], timeout: 5), .completed, "The keys did not go to the search field")
        app.typeText("hill")
        XCTAssertTrue(routine("r-push-a").waitForNonExistence(timeout: 5), "The search was not typed into")
        XCTAssertTrue(routine("r-hills").exists)
    }

    // MARK: Dragging

    // The sample server is told to refuse every change. Its refusal is how a
    // test sees that letting go asked for one, since it never keeps any.
    private static let refusingWeek = ["--ironroad-xp-forecast-demo=mid", "--ironroad-xp-forecast-refuses-changes"]

    private func routine(_ id: String) -> XCUIElement { element("phone.forecast.picker.routine.\(id)") }

    private func drag(_ from: XCUIElement, to: XCUIElement) {
        // Picked up as a finger does it: held until it lifts, then let go once it is over the place.
        from.press(forDuration: 1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.6)
    }

    private func assertAsked(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10), message, file: file, line: line)
        alert.buttons.firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), file: file, line: line)
    }

    private func planDay(_ day: Int) -> XCUIElement { element("phone.forecast.plan.day.\(day)") }

    private func paneShows(_ day: String) -> Bool {
        app.staticTexts[day].waitForExistence(timeout: 5)
    }

    func testAPlannedSessionIsDraggedToAnotherDay() {
        launch(Self.refusingWeek + ["--ironroad-open=plan/2026-10-08"])
        let session = element("pad.plan.session.plan-03")
        XCTAssertTrue(session.waitForExistence(timeout: 20))
        drag(session, to: planDay(11))
        assertAsked("Letting go over Sunday did not move the session")
        XCTAssertTrue(paneShows("SUNDAY 11"))
    }

    func testARoutineIsDraggedOntoADay() {
        launch(Self.refusingWeek + ["--ironroad-open=plan/2026-10-08"])
        XCTAssertTrue(routine("r-push-a").waitForExistence(timeout: 20))
        drag(routine("r-push-a"), to: planDay(11))
        assertAsked("Letting go over Sunday did not add the routine")
        XCTAssertTrue(paneShows("SUNDAY 11"))
    }

    func testADayThatIsOverTakesNothing() {
        launch(Self.refusingWeek + ["--ironroad-open=plan/2026-10-08"])
        XCTAssertTrue(routine("r-push-a").waitForExistence(timeout: 20))
        drag(routine("r-push-a"), to: planDay(5))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "A past day asked for a change")
        XCTAssertTrue(paneShows("THURSDAY 8"))
    }

    func testASessionIsDraggedAlongHomesWeek() {
        launch(Self.refusingWeek + ["--ironroad-open=home"])
        let thursday = element("phone.forecast.day.8")
        XCTAssertTrue(thursday.waitForExistence(timeout: 20))
        drag(thursday, to: element("phone.forecast.day.11"))
        assertAsked("Letting go over Sunday did not move the session")
    }

    func testKitIsDraggedOnToTheBodyAndOffAgain() {
        launch("--ironroad-inventory-review", "--ironroad-mixing-review", "--ironroad-kit-review",
               "--ironroad-review-art-slots", "--ironroad-open=kit")
        let cuirass = held("bag:plate_cuirass")
        XCTAssertTrue(cuirass.waitForExistence(timeout: 20))
        cuirass.press(forDuration: 0.1, thenDragTo: element("phone.equipment.slot.body"))
        XCTAssertTrue(cuirass.waitForNonExistence(timeout: 10), "The cuirass is still in the bag")
        XCTAssertTrue(held("bag:strongmans_harness").waitForExistence(timeout: 5), "What it replaced is not in the bag")

        let gap = element("phone.inventory.slot.18")
        let there = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'phone.inventory.slot.18.content.'")).firstMatch
        XCTAssertFalse(there.exists, "The slot the headguard is for is not empty")
        element("phone.equipment.slot.head").press(forDuration: 0.1, thenDragTo: gap)
        XCTAssertTrue(element("phone.inventory.slot.18.content.bag:ironbound_headguard").waitForExistence(timeout: 10),
                      "The headguard did not land where it was let go")
    }

    private func held(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier ENDSWITH %@", ".content.\(id)")).firstMatch
    }

    // MARK: Turning

    func testWhatIsOpenStaysOpenWhenTheIPadIsTurned() {
        launch("--ironroad-open=log/workout/1")
        let open = app.staticTexts["PUSH A"] // as the open workout is headed, not as the list names it
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        turn(.portrait)
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        turn(.landscapeLeft)
        XCTAssertTrue(open.waitForExistence(timeout: 10))
    }
}
