import XCTest

/// A reading that the server refuses leaves two buttons in one row of the Body
/// weight page. A touch on one must not press the other.
@MainActor
final class PhoneBodyMassRefusedUITests: XCTestCase {
    func testRetryKeepsARefusedReadingAndOnlyDiscardRemovesIt() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-body-weight-refused-proof"]
        app.launch()
        defer { app.terminate() }
        let retry = app.buttons["phone.body-mass.retry"].firstMatch
        let discard = app.buttons["phone.body-mass.discard"].firstMatch
        // Refused once when it was recorded, and again when the page opened.
        XCTAssertTrue(app.staticTexts["Sent: 2"].waitForExistence(timeout: 20))
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertTrue(discard.exists)

        retry.tap()
        XCTAssertTrue(app.staticTexts["Sent: 3"].waitForExistence(timeout: 10), "Retry did not send the reading again")
        XCTAssertTrue(discard.waitForExistence(timeout: 5), "Retry threw the refused reading away")
        XCTAssertTrue(app.staticTexts["Waiting for confirmation"].exists)

        discard.tap()
        XCTAssertTrue(discard.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Waiting for confirmation"].exists)
        XCTAssertTrue(app.staticTexts["Sent: 3"].exists, "Discard sent the reading again")
    }
}
