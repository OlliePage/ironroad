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
        see(app, "train.start", 20)
        if !element(app, "train.card.title").label.hasPrefix("Legs A") { tap(app, "train.routine.r-legs-a") }
        tap(app, "train.start")
        tap(app, "train.rep.8")
        let allow = system.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        see(app, "train.rest-road")
        app.terminate()

        // The warm-up is done, so the panel has the first of the four sets.
        pullDownTheLockScreen()
        see(system, "train.panel.log")
        XCTAssertTrue(system.staticTexts.matching(Self.says("Set 1 of 4")).firstMatch.exists, "It does not show the next set")
        photograph("panel-before")
        // The second lands on the button of the set after, which the first has just put there.
        let logSet = element(system, "train.panel.log").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        logSet.tap()
        logSet.tap()
        XCTAssertTrue(system.staticTexts.matching(Self.says("Set 2 of 4")).firstMatch.waitForExistence(timeout: 15), "It does not show the set after")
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

    // MARK: - Steps

    /// No test can lock an iPhone. This is the same cover with the same panels on it.
    private func pullDownTheLockScreen() {
        system.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.002))
            .press(forDuration: 0.1, thenDragTo: system.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.9)))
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
