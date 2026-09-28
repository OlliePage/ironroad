import XCTest

/// Real native component, isolated fixture only: no endpoint or saved pause.
@MainActor
final class PhonePauseCurtainUITests: XCTestCase {
    func testClosedCurtainBlocksWorldAndResumeRestoresWorldTaps() {
        let app = launch()
        defer { app.terminate() }
        let resume = app.buttons["phone.pause-curtain.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Your place is kept"].exists)

        // The fixture places its underlying world button at this exact point.
        // Coordinate tapping tests obstruction without XCTest auto-scrolling.
        let curtain = app.otherElements["phone.pause-curtain"]
        XCTAssertTrue(curtain.exists)
        curtain.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        XCTAssertEqual(app.staticTexts["pause-curtain.proof.tap-count"].label, "World taps: 0")

        resume.tap()
        let world = app.buttons["pause-curtain.proof.world"]
        XCTAssertTrue(world.waitForExistence(timeout: 5))
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: curtain)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
        world.tap()
        XCTAssertEqual(app.staticTexts["pause-curtain.proof.tap-count"].label, "World taps: 1")
    }

    func testNavigationRemainsUsableAboveClosedCurtain() {
        let app = launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["phone.pause-curtain.resume"].waitForExistence(timeout: 15))
        let settings = app.buttons["pause-curtain.proof.nav.settings"]
        XCTAssertTrue(settings.isHittable)
        settings.tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["phone.pause-curtain.resume"].isHittable)
    }

    func testLargestTextKeepsResumeReachableWithReducedMotion() {
        let app = launch(["--pause-curtain-largest-text", "--pause-curtain-reduce-motion"])
        defer { app.terminate() }
        let resume = app.buttons["phone.pause-curtain.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        for _ in 0..<8 where !resume.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        let world = app.buttons["pause-curtain.proof.world"]
        XCTAssertTrue(world.waitForExistence(timeout: 5))
        world.tap()
        XCTAssertEqual(app.staticTexts["pause-curtain.proof.tap-count"].label, "World taps: 1")
    }

    func testOpeningCanReverseWithoutRemovingTheClosedCurtain() {
        let app = launch(["--pause-curtain-reversal"])
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["pause-curtain.proof.reversal-complete"].waitForExistence(timeout: 15))
        let curtain = app.otherElements["phone.pause-curtain"]
        XCTAssertTrue(curtain.exists)
        let resume = app.buttons["phone.pause-curtain.resume"]
        // The placard arrives separately after the reversed closing finishes.
        let placardReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"), object: resume)
        XCTAssertEqual(XCTWaiter.wait(for: [placardReady], timeout: 5), .completed)
        curtain.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        XCTAssertEqual(app.staticTexts["pause-curtain.proof.tap-count"].label, "World taps: 0")
        resume.tap()
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: curtain)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
        app.buttons["pause-curtain.proof.world"].tap()
        XCTAssertEqual(app.staticTexts["pause-curtain.proof.tap-count"].label, "World taps: 1")
    }

    private func launch(_ flags: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-pause-curtain-proof", "--pause-curtain-interaction-test"] + flags
        app.launch()
        return app
    }
}
