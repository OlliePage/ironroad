import XCTest

@MainActor
final class IronroadPhoneFeedbackTests: XCTestCase {
    func testForgeRemainsInteractiveAfterTheOldAutomaticDeadline() {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-forge"]
        app.launch()
        defer { app.terminate() }
        let advance = app.buttons["phone.forge.advance"]
        XCTAssertTrue(advance.waitForExistence(timeout: 10))
        XCTAssertEqual(advance.label, "Forge")
        let unexpected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "Forge"), object: advance)
        unexpected.isInverted = true
        wait(for: [unexpected], timeout: 9)
        advance.tap()
        XCTAssertEqual(advance.label, "Collect")
        let autoExit = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "Collect"), object: advance)
        autoExit.isInverted = true
        wait(for: [autoExit], timeout: 9)
        let forge = XCTAttachment(screenshot: app.screenshot())
        forge.name = "Player-paced forge"; forge.lifetime = .keepAlways; add(forge)
        advance.tap()
        XCTAssertEqual(advance.label, "Continue")
        advance.tap()
        XCTAssertTrue(advance.waitForNonExistence(timeout: 5))
    }
}
