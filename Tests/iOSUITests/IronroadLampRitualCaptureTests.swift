import XCTest

/// Review evidence only: each test attaches the screenshots named in design/reviews/*-lamp-ritual-native/README.md.
/// Pull them out with `xcrun xcresulttool export attachments`.
final class IronroadLampRitualCaptureTests: XCTestCase {
    private func launch(loseFirstReply: Bool = false, reduceMotion: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-inventory-review", "--ironroad-lamp-ritual-review",
                               "--ironroad-demo-inventory"]
        if reduceMotion { app.launchArguments += ["-UIAccessibilityReduceMotion", "YES"] }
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
        var midHold: XCUIScreenshot?
        var pending: XCUIScreenshot?
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { midHold = XCUIScreen.main.screenshot() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.15) { pending = XCUIScreen.main.screenshot() }
        hold.press(forDuration: 1.5)
        attach("phone-reveal", XCUIScreen.main.screenshot())
        if let midHold { attach("phone-hold-in-progress", midHold) }
        if let pending { attach("phone-pending", pending) }
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
        sleep(1)
        attach("phone-result", XCUIScreen.main.screenshot())
        XCTAssertNotNil(midHold)
        XCTAssertNotNil(pending)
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

    func testCaptureReduceMotionReveal() {
        let app = launch(reduceMotion: true)
        app.buttons["phone.lamp.ritual.skill.quads"].tap()
        app.buttons["phone.lamp.ritual.hold"].press(forDuration: 1.5)
        attach("phone-reveal-reduce-motion", XCUIScreen.main.screenshot())
        XCTAssertTrue(app.descendants(matching: .any)["phone.lamp.ritual.result"].waitForExistence(timeout: 8))
    }
}
