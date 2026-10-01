import XCTest

@MainActor
final class IronroadMindfulAwardDetailTests: XCTestCase {
    func testMindfulRowOpensReceiptAndUnavailableHealthThenReturnsInOneTap() {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-mindful-detail-proof"]
        app.launch()
        defer { app.terminate() }

        let row = app.buttons["phone.mindful.award.open"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.isHittable)
        row.tap()
        let receipt = app.staticTexts["AWARD RECEIPT"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "352.85")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "derived-aaaaaaaa-0000-0000-0000-000000000001")).firstMatch.exists)
        let unavailable = app.staticTexts["phone.mindful.health-unavailable"]
        if !unavailable.isHittable { app.swipeUp() }
        XCTAssertTrue(unavailable.waitForExistence(timeout: 5))
        XCTAssertTrue(unavailable.label.contains("Mindful minutes are disabled"))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Mindful award receipt and disabled Health explanation"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.isHittable)
        XCTAssertFalse(receipt.exists)
    }
}
