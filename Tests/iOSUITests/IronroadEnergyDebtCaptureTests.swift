import XCTest

/// Energy rules v2 (TestFlight 8 Oct 2026): debt shows as the negative number
/// in the decay colour on Home and Energy detail, and a workout receipt shows
/// the larger effort-based cost. Server-free: `--ironroad-energy-debt-review`
/// seeds `RecoveryEnergyPreviewFixtures.debt` (-12) and gives the activity
/// demo's Full body a v2 debit of 106. Identifiers only.
///
///   xcodebuild test -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
///     -only-testing:IronroadUITests/IronroadEnergyDebtCaptureTests
@MainActor
final class IronroadEnergyDebtCaptureTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        if (testRun?.totalFailureCount ?? 0) > 0, let app {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Failed interaction hierarchy"; tree.lifetime = .keepAlways; add(tree)
        }
        app?.terminate()
        app = nil
    }

    func testHomeCardAndEnergyDetailShowDebt() {
        launch(["--ironroad-energy-debt-review"])
        button("phone.navigation.home").tap()
        let card = element("phone.energy.card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts["-12"].waitForExistence(timeout: 5), app.debugDescription)
        capture("home-energy-card-debt")

        card.tap()
        XCTAssertTrue(element("phone.energy.detail").waitForExistence(timeout: 10), app.debugDescription)
        // SwiftUI hands the panel's identifier to each of its texts.
        let balance = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@",
                                                           "phone.energy.balance", "-12")).firstMatch
        XCTAssertTrue(balance.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["77 → -25"].waitForExistence(timeout: 5), app.debugDescription)
        capture("energy-detail-debt")
    }

    func testWorkoutReceiptShowsTheEffortCost() {
        launch(["--ironroad-demo-activity-receipts", "--ironroad-energy-debt-review"])
        button("phone.navigation.adventure-log").tap()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 10))
        let cost = app.staticTexts["-106 Energy"].firstMatch
        XCTAssertTrue(cost.waitForExistence(timeout: 10), app.debugDescription)
        capture("workout-log-row-effort-cost")

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Full body")).firstMatch
        if row.exists { row.tap() } else { cost.tap() }
        XCTAssertTrue(app.staticTexts["-106 Energy"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        capture("workout-receipt-effort-cost")
    }

    private func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke"] + arguments
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons[identifier].firstMatch
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
