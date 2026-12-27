import XCTest

/// Outings on the real pages, against a Health and a server inside the app
/// (`WatchOutingProof`). There is no signal until the test brings it back.
@MainActor
final class WatchOutingUITests: XCTestCase {
    private static let walk = "watch.outings.kept.00000000-0000-4000-8000-000000000002"
    private static let ride = "watch.outings.kept.00000000-0000-4000-8000-000000000001"

    override func setUp() { continueAfterFailure = false }

    private func open(_ screen: String, _ more: String...) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        app.launchArguments = ["--watch-master-proof", screen, "--watch-outings"] + more
        app.launch()
        return app
    }

    private func element(_ identifier: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func picture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Turns the page until `target` can be touched.
    private func reach(_ target: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<12 where !target.isHittable { app.swipeUp() }
        XCTAssertTrue(target.isHittable)
    }

    /// Drags the page until the whole of `target` is in view, below the title.
    private func show(_ target: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<6 {
            let distance = 66 - target.frame.minY
            // A shorter drag than this does not move the page.
            guard abs(distance) > 12 else { return }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: min(80, max(-80, distance)))),
                       withVelocity: .slow, thenHoldForDuration: 0.4)
        }
    }

    /// The page of a single result.
    private func result(_ app: XCUIApplication) -> XCUIElement { element("watch.outcome.detail", app) }

    func testAnOutingKeptWithoutSignalShowsWhyAndGoesWhenTheServerTakesIt() {
        let app = open("history")
        let look = app.buttons["watch.outings.look"].firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 30))
        picture("history-panel")
        look.tap()

        let walk = element(Self.walk, app), ride = element(Self.ride, app)
        XCTAssertTrue(walk.waitForExistence(timeout: 15))
        XCTAssertTrue(ride.exists)
        XCTAssertTrue(app.staticTexts["Walking"].exists)
        let reasons = app.staticTexts.matching(NSPredicate(format: "label == %@", "Kept on this Watch until there is signal."))
        XCTAssertTrue(reasons.element(boundBy: 1).waitForExistence(timeout: 15))
        XCTAssertEqual(reasons.count, 2)
        // It has been tapped, so History has no more use for the panel.
        XCTAssertTrue(element("watch.outings.panel", app).waitForNonExistence(timeout: 5))
        picture("history-kept")

        // Trying again without signal changes nothing.
        let refresh = app.buttons["watch.workouts.list.refresh"].firstMatch
        reach(refresh, app)
        picture("history-foot-line")
        XCTAssertTrue(element("watch.outings.foot", app).exists)
        refresh.tap()
        XCTAssertFalse(walk.waitForNonExistence(timeout: 4))

        element("outings.signal", app).tap()
        reach(refresh, app)
        refresh.tap()
        XCTAssertTrue(walk.waitForNonExistence(timeout: 45))
        XCTAssertTrue(ride.waitForNonExistence(timeout: 15))
        // The newest of the two opens its result over History, by itself and once.
        XCTAssertTrue(result(app).waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["+212 XP"].exists)
        picture("result")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(result(app).waitForNonExistence(timeout: 10))
        reach(refresh, app)
        refresh.tap()
        XCTAssertFalse(result(app).waitForExistence(timeout: 5))
    }

    /// The Watch reads the oldest unread results, so a new one may be on no page it has.
    func testAnEntryLeadsToAResultThatIsNotAmongTheUnreadOnes() {
        let app = open("entry-result")
        let view = app.buttons["watch.workout.view-result"].firstMatch
        XCTAssertTrue(view.waitForExistence(timeout: 30))
        reach(view, app)
        picture("entry-view-result")
        XCTAssertEqual(view.label, "View result")
        view.tap()
        XCTAssertTrue(result(app).waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["+212 XP"].exists)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(view.waitForExistence(timeout: 10), "It is there for good, read or not.")
    }

    func testAResultOpensOverNoOtherPageAndNotLaterEither() {
        let app = open("settings")
        let look = app.buttons["watch.outings.look"].firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 30))
        element("outings.signal", app).tap()
        reach(look, app)
        look.tap()
        XCTAssertTrue(app.staticTexts["This Watch looks for outings while Ironroad is open."].waitForExistence(timeout: 15))
        XCTAssertFalse(result(app).waitForExistence(timeout: 10))
        app.buttons["BackButton"].firstMatch.tap()
        let history = app.buttons["watch.navigation.adventure-log"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        XCTAssertFalse(result(app).waitForExistence(timeout: 5))
        history.tap()
        XCTAssertTrue(element("watch.outings.foot", app).waitForExistence(timeout: 10))
        XCTAssertFalse(element(Self.walk, app).exists, "The server never took it, so this proves nothing.")
    }

    func testSettingsKeepsThePanel() {
        let app = open("settings")
        let look = app.buttons["watch.outings.look"].firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 30))
        reach(look, app)
        show(element("watch.outings.panel", app), app)
        picture("settings-panel")
        reach(look, app)
        look.tap()
        let found = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Last found: ")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 15))
        XCTAssertTrue(element("watch.outings.panel", app).exists)
        XCTAssertFalse(look.exists)
        show(element("watch.outings.panel", app), app)
        picture("settings-looking")
    }
}
