import XCTest

@MainActor
final class PhoneNotificationRetryUITests: XCTestCase {
    func testRegisteredRetryChecksWithoutDuplicateRegistration() { checkRegisteredRetry(lost: false) }
    func testRegisteredRetryRestoresLostServerRegistration() { checkRegisteredRetry(lost: true) }

    func testDeniedAlertsKeepSystemSettingsAndHideRegistrationRetry() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-notification-retry-proof", "--retry-proof-denied"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Checks: 0, registrations: 0"].waitForExistence(timeout: 10))
        openNotifications(in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", ", Denied")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["phone.settings.notifications.system"].firstMatch.exists)
        XCTAssertFalse(app.buttons["phone.settings.notifications.retry"].exists)
        XCTAssertFalse(app.buttons["phone.settings.notifications.enable"].exists)
    }

    private func checkRegisteredRetry(lost: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-notification-retry-proof"]
            + (lost ? ["--retry-proof-lost"] : [])
        app.launch()
        defer { app.terminate() }
        let counts = app.staticTexts["phone.notifications.proof.counts"].firstMatch
        XCTAssertTrue(counts.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Checks: 1, registrations: 0"].waitForExistence(timeout: 10))
        openNotifications(in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", ", Registered")).firstMatch.waitForExistence(timeout: 5))
        let retry = app.buttons["phone.settings.notifications.retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5), "A locally registered device must still offer manual server repair.")
        XCTAssertTrue(retry.isEnabled)
        retry.tap()
        let expected = lost ? "Checks: 3, registrations: 1" : "Checks: 2, registrations: 0"
        XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5), "The real Settings action must reach the bounded coordinator recheck.")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", ", Registered")).firstMatch.exists)
        XCTAssertTrue(retry.isEnabled)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = lost ? "Registered Retry restored missing row" : "Registered Retry did not duplicate healthy row"
        capture.lifetime = .keepAlways
        add(capture)
    }

    private func openNotifications(in app: XCUIApplication) {
        let link = app.buttons["phone.settings.notifications"].firstMatch
        let form = app.descendants(matching: .any)["phone.settings.screen"].firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 10))
        for _ in 0..<8 where !link.isHittable { form.swipeUp() }
        XCTAssertTrue(link.isHittable)
        link.tap()
    }
}
