import XCTest

@MainActor
final class PhoneWorkoutXPRootAcceptanceTests: XCTestCase {
    func testSmallToastTapOpensFullCanonicalReceipt() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-demo-workout-xp"]
        app.launch()
        defer { app.terminate() }
        let open = app.buttons["phone.outcome.banner.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: open)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        XCTAssertTrue(app.descendants(matching: .any)["phone.celebration.small"].firstMatch.exists)
        open.tap()
        let detail = app.descendants(matching: .any)["phone.outcome.detail"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 10), "The parent tap must open the actual full canonical receipt.")
        XCTAssertTrue(app.staticTexts["+1 XP from Root tap proof."].waitForExistence(timeout: 10))
        capture(app, "workout-xp-root-full-receipt")
        detail.swipeUp()
        XCTAssertTrue(detail.exists)
        capture(app, "workout-xp-root-receipt-scrolled")
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name; image.lifetime = .keepAlways; add(image)
    }
}
