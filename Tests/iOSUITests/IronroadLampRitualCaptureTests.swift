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
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual"].waitForExistence(timeout: 5))
        return app
    }

    private func attach(_ name: String, _ shot: XCUIScreenshot) {
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Screenshots taken on a background thread at fixed times after `start`, while the main
    /// thread is blocked in `press(forDuration:)` or waiting.
    private final class TimedShots {
        private let lock = NSLock()
        private var shots: [String: XCUIScreenshot] = [:]

        func schedule(_ name: String, after seconds: Double) {
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
                let shot = XCUIScreen.main.screenshot()
                self.lock.lock(); self.shots[name] = shot; self.lock.unlock()
            }
        }

        subscript(name: String) -> XCUIScreenshot? {
            lock.lock(); defer { lock.unlock() }
            return shots[name]
        }
    }

    // Timeline from the start of the press: the hold completes at 1.0 s, the review reply lands
    // 0.9 s later, the reveal counts up for 1.6 s and moves on to the result at 2 s.
    func testCaptureHoldPendingRevealAndResult() {
        let app = launch()
        XCTAssertTrue(app.buttons["phone.lamp.ritual.skill.quads"].waitForExistence(timeout: 5))
        sleep(1)
        attach("phone-chooser", XCUIScreen.main.screenshot())
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        let hold = app.descendants(matching: .any)["phone.lamp.ritual.hold"]
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        sleep(1)
        attach("phone-drawer-selected", XCUIScreen.main.screenshot())
        let shots = TimedShots()
        shots.schedule("phone-hold-in-progress", after: 0.6)
        // Two tries at the pending panel, which is up from about 1.0 s to 1.9 s.
        shots.schedule("phone-pending", after: 1.2)
        shots.schedule("phone-pending-at-1500ms", after: 1.5)
        // Three tries at the settled count, because the reply's timing drifts with the simulator's
        // load; the README names the one kept.
        let reveals = ["phone-reveal-at-3500ms", "phone-reveal-at-3650ms", "phone-reveal-at-3800ms"]
        zip(reveals, [3.5, 3.65, 3.8]).forEach { shots.schedule($0, after: $1) }
        hold.press(forDuration: 1.5)
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        sleep(1)
        attach("phone-result", XCUIScreen.main.screenshot())
        for name in ["phone-hold-in-progress", "phone-pending", "phone-pending-at-1500ms"] + reveals {
            guard let shot = shots[name] else { return XCTFail("No \(name) capture") }
            attach(name, shot)
        }
    }

    func testCaptureFailureWithCheckResultAndTheDuplicateResult() {
        let app = launch(loseFirstReply: true)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.descendants(matching: .any)["phone.lamp.ritual.hold"].press(forDuration: 1.5)
        let check = app.buttons["phone.lamp.ritual.check-result"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        sleep(1)
        attach("phone-failure-check-result", XCUIScreen.main.screenshot())
        // The reply was stored, so checking returns it as a duplicate, which skips the reveal.
        check.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        sleep(1)
        attach("phone-result-duplicate", XCUIScreen.main.screenshot())
    }
}
