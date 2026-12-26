import XCTest

/// Walks the first run Ollie approved on 26 December 2026 and keeps a picture
/// of every screen. Apple, Hevy and the server are stand-ins; the screens and
/// the rules between them are the app's own.
@MainActor
final class IronroadFirstRunTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    func testWholeFirstRunFromGateToFirstSession() {
        launch()
        expect("gate")
        primary.tap()

        expect("levelUp")
        XCTAssertFalse(element("phone.firstRun.levelUp.parchment").exists)
        for _ in 0..<3 { app.buttons["phone.firstRun.lift"].tap() }
        XCTAssertTrue(element("phone.firstRun.levelUp.parchment").waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["phone.firstRun.level"].label, "17")
        capture("levelUp-done")
        primary.tap()

        expect("loot")
        primary.tap()

        expect("rest")
        XCTAssertEqual(app.staticTexts["phone.firstRun.energy"].label, "18")
        app.buttons["phone.firstRun.sleep"].tap()
        expectLabel("100", of: "phone.firstRun.energy")
        capture("rest-done")
        primary.tap()

        expect("signIn")
        app.buttons["phone.firstRun.apple"].tap()

        expect("waiting")
        XCTAssertTrue(app.staticTexts["OTTER"].exists)
        app.buttons["phone.firstRun.let-in"].tap()

        expect("weight")
        XCTAssertEqual(app.staticTexts["phone.firstRun.kilograms"].label, "78.0")
        app.buttons["phone.firstRun.weight.heavier"].tap()
        XCTAssertEqual(app.staticTexts["phone.firstRun.kilograms"].label, "78.5")
        primary.tap()

        expect("hevy")
        app.buttons["phone.firstRun.hevy.paste"].tap()
        XCTAssertTrue(element("phone.firstRun.hevy.connected").waitForExistence(timeout: 5))
        capture("hevy-connected")
        primary.tap()

        expect("health")
        app.buttons["phone.firstRun.health.activity.off"].tap()
        XCTAssertTrue(app.buttons["phone.firstRun.health.activity.on"].waitForExistence(timeout: 3))
        capture("health-chosen")
        primary.tap()

        expect("alerts")
        primary.tap()

        expect("firstSession")
        primary.tap()
        XCTAssertTrue(element("phone.firstRun.finished").waitForExistence(timeout: 5))
    }

    /// Without Hevy Pro no lift can arrive, so there is no level-up alert to
    /// offer and no session to show.
    func testNoHevyProGoesToHealthAndThenTheGame() {
        launch(step: "hevy")
        expect("hevy")
        app.buttons["phone.firstRun.hevy.no-pro"].tap()
        expect("noHevyPro")
        app.buttons["phone.firstRun.hevy.back"].tap()
        expect("hevy")
        app.buttons["phone.firstRun.hevy.no-pro"].tap()
        expect("noHevyPro")
        primary.tap()
        expect("health")
        primary.tap()
        XCTAssertTrue(element("phone.firstRun.finished").waitForExistence(timeout: 5))
    }

    func testRefusedKeyReturnsToHevy() {
        launch(step: "hevy")
        expect("hevy")
        app.buttons["phone.firstRun.hevy.refused"].tap()
        expect("hevyRefused")
        primary.tap()
        expect("hevy")
    }

    /// The four opening screens again, over Settings, and back to it.
    func testSettingsPlaysTheWelcomeAgain() {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke"]
        app.launch()
        app.buttons["phone.navigation.settings"].tap()
        let row = app.buttons["phone.settings.welcome"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        for step in ["gate", "levelUp", "loot", "rest"] {
            expect(step)
            primary.tap()
        }
        XCTAssertTrue(element("phone.firstRun.rest").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.waitForExistence(timeout: 5) && row.isHittable)
    }

    // MARK: - Helpers

    private var primary: XCUIElement { app.descendants(matching: .any)["phone.firstRun.primary"].firstMatch }

    private func launch(step: String? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-first-run"] + (step.map { ["--ironroad-first-run-step=\($0)"] } ?? [])
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// The screen is up, its button can be reached without scrolling, and a
    /// picture is kept once anything that moves has settled.
    private func expect(_ step: String, line: UInt = #line) {
        XCTAssertTrue(element("phone.firstRun.\(step)").waitForExistence(timeout: 8), "No \(step) screen", line: line)
        if step != "hevy" {
            XCTAssertTrue(primary.waitForExistence(timeout: 5) || step == "signIn", "\(step) has no button", line: line)
        }
        Thread.sleep(forTimeInterval: 1.2)
        capture(step)
        if step != "hevy" && step != "signIn" {
            XCTAssertTrue(primary.isHittable, "\(step)'s button cannot be tapped", line: line)
            // A sliver at the bottom edge can be tapped, and is still wrong.
            XCTAssertLessThanOrEqual(primary.frame.maxY, app.frame.maxY, "\(step)'s button is cut off", line: line)
        }
    }

    private func expectLabel(_ label: String, of identifier: String, line: UInt = #line) {
        let match = NSPredicate(format: "label == %@", label)
        wait(for: [XCTNSPredicateExpectation(predicate: match, object: element(identifier))], timeout: 5)
    }

    private func capture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "first-run-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
