import XCTest

/// Review evidence only: each test attaches the screenshots named in design/reviews/*-lamp-ritual-native/README.md.
/// Pull them out with `xcrun xcresulttool export attachments`.
/// Opt-in: run with `TEST_RUNNER_IRONROAD_LAMP_CAPTURES=1`; skipped in the normal UI suite.
final class IronroadLampRitualCaptureTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IRONROAD_LAMP_CAPTURES"] == "1", "Capture run only")
    }

    private func launch(loseFirstReply: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review",
                               "--ironroad-demo-inventory"]
        if loseFirstReply { app.launchEnvironment["IRONROAD_LAMP_REVIEW_LOSE_FIRST_REPLY"] = "1" }
        app.launch()
        let slot = app.descendants(matching: .any).matching(identifier: "phone.inventory.slot.2").firstMatch
        XCTAssertTrue(slot.waitForExistence(timeout: 10))
        slot.tap()
        let rub = app.buttons["phone.inventory.menu.rub"]
        XCTAssertTrue(rub.waitForExistence(timeout: 8))
        rub.tap()
        XCTAssertTrue(app.otherElements["phone.lamp.ritual"].waitForExistence(timeout: 5))
        return app
    }

    private func attach(_ name: String, _ shot: XCUIScreenshot) {
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCaptureHoldPendingRevealAndResult() {
        let app = launch()
        XCTAssertTrue(app.buttons["phone.lamp.ritual.skill.quads"].waitForExistence(timeout: 5))
        attach("phone-chooser", XCUIScreen.main.screenshot())
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        let hold = app.buttons["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        sleep(1)
        attach("phone-drawer-selected", XCUIScreen.main.screenshot())
        let shots = NSLock()
        var midHold: XCUIScreenshot?
        var pending: XCUIScreenshot?
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) {
            let shot = XCUIScreen.main.screenshot()
            shots.lock(); midHold = shot; shots.unlock()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.15) {
            let shot = XCUIScreen.main.screenshot()
            shots.lock(); pending = shot; shots.unlock()
        }
        hold.press(forDuration: 1.5)
        attach("phone-reveal", XCUIScreen.main.screenshot())
        shots.lock()
        let capturedMidHold = midHold, capturedPending = pending
        shots.unlock()
        if let capturedMidHold { attach("phone-hold-in-progress", capturedMidHold) }
        if let capturedPending { attach("phone-pending", capturedPending) }
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        sleep(1)
        attach("phone-result", XCUIScreen.main.screenshot())
        XCTAssertNotNil(capturedMidHold)
        XCTAssertNotNil(capturedPending)
    }

    func testCaptureFailureWithCheckResultAndTheDuplicateResult() {
        let app = launch(loseFirstReply: true)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.buttons["phone.lamp.ritual.hold"].press(forDuration: 1.5)
        let check = app.buttons["phone.lamp.ritual.check-result"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        attach("phone-failure-check-result", XCUIScreen.main.screenshot())
        check.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        sleep(1)
        attach("phone-result-duplicate", XCUIScreen.main.screenshot())
    }

    /// Needs the simulator's Reduce Motion turned on first (Settings > Accessibility > Motion); a launch argument
    /// cannot set it. Run with `TEST_RUNNER_IRONROAD_LAMP_CAPTURES_REDUCE_MOTION=1` as well.
    func testCaptureReduceMotionReveal() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IRONROAD_LAMP_CAPTURES_REDUCE_MOTION"] == "1",
                          "Needs the simulator's Reduce Motion setting on")
        let app = launch()
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.buttons["phone.lamp.ritual.hold"].press(forDuration: 1.5)
        attach("phone-reveal-reduce-motion", XCUIScreen.main.screenshot())
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
    }
}
