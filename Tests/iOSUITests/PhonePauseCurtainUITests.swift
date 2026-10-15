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

    func testShellSettingsPauseAndResumeRoundTrip() {
        let app = launchShell()
        defer { app.terminate() }
        pauseFromSettings(app)
        let resume = app.buttons["phone.pause-curtain.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["phone.settings.decay.screen"].exists)
        attach(app, "shell-confirmed-closed")
        app.buttons["phone.navigation.skills"].tap()
        XCTAssertTrue(app.scrollViews["phone.skills.screen"].waitForExistence(timeout: 5))
        app.buttons["phone.navigation.skills"].tap()
        let panelGone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: app.otherElements["phone.shell.overlay"])
        XCTAssertEqual(XCTWaiter.wait(for: [panelGone], timeout: 5), .completed)
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        // iOS 27 can report no accessibility hit point after a retained shell
        // panel closes. Exercise a real touch and verify its complete outcome.
        resume.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                             object: app.otherElements["phone.pause-curtain"])
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 6), .completed)
        attach(app, "shell-resumed")
        openPauseSettings(app)
        XCTAssertEqual(app.switches["phone.settings.decay.toggle"].value as? String, "0")
    }

    func testHiddenPauseWaitsForReturnBeforeRenderingCloth() {
        let app = launch(["--pause-curtain-open"])
        defer { app.terminate() }
        let settings = app.buttons["pause-curtain.proof.nav.settings"]
        settings.tap()
        app.buttons["pause-curtain.proof.toggle"].tap()
        // This fixture does not hide the world from accessibility: absence
        // proves the cloth was not rendered, rather than merely obscured.
        XCTAssertFalse(app.otherElements["phone.pause-curtain"].exists)
        settings.tap()
        XCTAssertTrue(app.otherElements["phone.pause-curtain"].waitForExistence(timeout: 5))
        let resume = app.buttons["phone.pause-curtain.resume"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: resume)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 6), .completed)
    }

    func testHiddenPauseThenUndoLeavesWorldImmediatelyUsable() {
        let app = launch(["--pause-curtain-open"])
        defer { app.terminate() }
        let settings = app.buttons["pause-curtain.proof.nav.settings"]
        settings.tap()
        app.buttons["pause-curtain.proof.toggle"].tap()
        app.buttons["pause-curtain.proof.toggle"].tap()
        settings.tap()
        XCTAssertFalse(app.otherElements["phone.pause-curtain"].exists)
        app.buttons["pause-curtain.proof.world"].tap()
        XCTAssertEqual(app.staticTexts["pause-curtain.proof.tap-count"].label, "World taps: 1")
    }

    func testShellFailedResumeKeepsPauseAndNavigation() {
        let app = launchShell(["--pause-shell-fail-resume"])
        defer { app.terminate() }
        pauseFromSettings(app)
        let resume = app.buttons["phone.pause-curtain.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        XCTAssertTrue(app.staticTexts["Couldn't reach the server. Try again."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["phone.pause-curtain"].exists)
        XCTAssertTrue(resume.isHittable)
        attach(app, "shell-failed-resume")
        openPauseSettings(app)
        XCTAssertEqual(app.switches["phone.settings.decay.toggle"].value as? String, "1")
    }

    private func launchShell(_ flags: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // The shell proof flag itself must enable isolation, without relying
        // on --ironroad-ui-smoke to keep production services disconnected.
        app.launchArguments = ["--ironroad-pause-curtain-shell-proof"] + flags
        app.launch()
        return app
    }

    private func openPauseSettings(_ app: XCUIApplication) {
        let settings = app.buttons["phone.navigation.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let toggle = app.switches["phone.settings.decay.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let scroll = app.scrollViews["phone.settings.screen"]
        let viewport = scroll.frame.intersection(app.frame).insetBy(dx: 0, dy: 24)
        for _ in 0..<12 {
            let frame = toggle.frame
            print("PAUSE GEOMETRY toggle=\(frame) viewport=\(viewport) hittable=\(toggle.isHittable)")
            if toggle.isHittable && viewport.contains(frame) { break }
            let movesUp = frame.midY > viewport.midY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: movesUp ? 0.65 : 0.35))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: movesUp ? 0.45 : 0.55))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        XCTAssertTrue(toggle.isHittable)
        XCTAssertTrue(viewport.contains(toggle.frame))
        XCTAssertFalse(app.buttons["phone.settings.decay"].exists)
    }

    private func pauseFromSettings(_ app: XCUIApplication) {
        openPauseSettings(app)
        let toggle = app.switches["phone.settings.decay.toggle"]
        XCTAssertEqual(toggle.value as? String, "0")
        // SwiftUI exposes the label and switch as one wide accessibility frame.
        // Tap the actual trailing switch, rather than the centre of its label.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["phone.settings.screen"].exists,
                      "Confirming Pause must leave the Settings overview open until the player returns to the world")
        let confirmed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [confirmed], timeout: 5), .completed)
        app.buttons["phone.navigation.settings"].tap()
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(_ flags: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-pause-curtain-proof", "--pause-curtain-interaction-test"] + flags
        app.launch()
        return app
    }
}
