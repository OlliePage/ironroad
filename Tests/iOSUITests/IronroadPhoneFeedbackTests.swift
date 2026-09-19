import XCTest

@MainActor
final class IronroadPhoneFeedbackTests: XCTestCase {
    func testForgeRemainsInteractiveAfterTheOldAutomaticDeadline() {
        continueAfterFailure = false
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
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Collect"), object: advance)], timeout: 5)
        let autoExit = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "Collect"), object: advance)
        autoExit.isInverted = true
        wait(for: [autoExit], timeout: 9)
        let forge = XCTAttachment(screenshot: app.screenshot())
        forge.name = "Player-paced forge"; forge.lifetime = .keepAlways; add(forge)
        advance.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "View rewards"), object: advance)], timeout: 5)
        let reveal = XCTAttachment(screenshot: app.screenshot())
        reveal.name = "Minted coin reveal"; reveal.lifetime = .keepAlways; add(reveal)
        advance.tap()
        XCTAssertTrue(advance.waitForNonExistence(timeout: 5))
    }
}
