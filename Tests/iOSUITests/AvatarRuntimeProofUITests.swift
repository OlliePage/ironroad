import XCTest

@MainActor
final class AvatarRuntimeProofUITests: XCTestCase {
    func testLiveAvatarControlsAndCameraIdentity() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-avatar-proof"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["avatar.proof.ready"].waitForExistence(timeout: 45), app.debugDescription)
        app.buttons["avatar.proof.untrained"].tap()
        capture("01-untrained-map", app)
        app.segmentedControls["avatar.proof.motion"].buttons["Walk"].tap()
        app.buttons["avatar.proof.trained"].tap()
        capture("02-trained-walking-map", app)
        app.swipeUp()
        app.switches["avatar.proof.armour"].switches.firstMatch.tap()
        let key = app.staticTexts["avatar.proof.appearance-key"].label
        app.swipeDown()
        app.segmentedControls["avatar.proof.treatment"].buttons["Fight"].tap()
        app.buttons["avatar.proof.check"].tap()
        let verified = NSPredicate(format: "label BEGINSWITH 'PASS'")
        expectation(for: verified, evaluatedWith: app.staticTexts["avatar.proof.verification"])
        waitForExpectations(timeout: 10)
        capture("03-trained-armoured-fight", app)
        app.swipeUp()
        XCTAssertEqual(app.staticTexts["avatar.proof.appearance-key"].label, key)
        app.buttons["avatar.proof.asymmetric"].tap()
        app.swipeDown()
        capture("04-asymmetric-armoured-fight", app)
        app.buttons["avatar.proof.pause"].tap()
        XCTAssertEqual(app.buttons["avatar.proof.pause"].label, "Play")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["avatar.proof.ready"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["avatar.proof.pause"].label, "Play")
        app.buttons["avatar.proof.check"].tap()
        expectation(for: NSPredicate(format: "label BEGINSWITH 'PASS · still'"), evaluatedWith: app.staticTexts["avatar.proof.verification"])
        waitForExpectations(timeout: 10)
    }

    func testReduceMotionKeepsGrowthInteractiveWithoutMovement() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-avatar-proof", "--ironroad-avatar-proof-reduce-motion"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["avatar.proof.ready"].waitForExistence(timeout: 45))
        app.segmentedControls["avatar.proof.motion"].buttons["Walk"].tap()
        app.buttons["avatar.proof.asymmetric"].tap()
        app.buttons["avatar.proof.check"].tap()
        expectation(for: NSPredicate(format: "label BEGINSWITH 'PASS · still'"), evaluatedWith: app.staticTexts["avatar.proof.verification"])
        waitForExpectations(timeout: 10)
        capture("05-reduce-motion-asymmetric", app)
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
