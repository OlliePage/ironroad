import XCTest

extension XCUIElement {
    /// A tap at one place in the control, for its clear parts: what is drawn as
    /// a button has to react there too, not only on its words. SwiftUI forgives
    /// a near miss (7 points from an outline still counted, 22 did not), so aim
    /// further than that from anything drawn.
    /// Unlike `tap()`, this does not scroll the control into view first.
    func tap(at place: CGVector) {
        coordinate(withNormalizedOffset: place).tap()
    }
}

@MainActor
final class IronroadPhoneFeedbackTests: XCTestCase {
    func testForgeStartsOnTapFinishesAutomaticallyAndHoldsTheResult() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-forge"]
        app.launch()
        defer { app.terminate() }
        let advance = app.buttons["phone.forge.advance"]
        XCTAssertTrue(advance.waitForExistence(timeout: 10))
        XCTAssertEqual(advance.label, "Forge your effort")
        let unexpected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "Forge your effort"), object: advance)
        unexpected.isInverted = true
        wait(for: [unexpected], timeout: 9)
        advance.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Forging…"), object: advance)], timeout: 2)
        XCTAssertFalse(advance.isEnabled, "The in-flight sequence must not offer an early collection.")
        XCTAssertFalse(app.buttons["Collect"].exists)
        let earlyResult = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "View rewards"), object: advance)
        earlyResult.isInverted = true
        wait(for: [earlyResult], timeout: 3)
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ AND enabled == true", "View rewards"), object: advance)], timeout: 8)
        XCTAssertTrue(app.staticTexts["+12"].exists)
        XCTAssertTrue(app.staticTexts["19 → 31"].exists)
        let autoExit = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false OR label != %@", "View rewards"), object: advance)
        autoExit.isInverted = true
        wait(for: [autoExit], timeout: 9)
        XCTAssertTrue(app.staticTexts["+12"].exists, "Holding the result must not change the recorded award.")
        XCTAssertTrue(app.staticTexts["19 → 31"].exists, "Presentation time must not credit the pouch again.")
        let forge = XCTAttachment(screenshot: app.screenshot())
        forge.name = "Automatically completed forge holds for player"; forge.lifetime = .keepAlways; add(forge)
        let reveal = XCTAttachment(screenshot: app.screenshot())
        reveal.name = "Minted coin reveal"; reveal.lifetime = .keepAlways; add(reveal)
        advance.tap()
        XCTAssertTrue(advance.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["YOU FORGED"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["+12 Kinetics"].exists)
        XCTAssertTrue(app.staticTexts["31 Kinetics"].exists)
    }

    func testSkipBypassesAnInFlightForge() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-forge"]
        app.launch()
        defer { app.terminate() }
        let advance = app.buttons["phone.forge.advance"]
        XCTAssertTrue(advance.waitForExistence(timeout: 10))
        // On the bar, far from its words.
        advance.tap(at: CGVector(dx: 0.06, dy: 0.85))
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Forging…"), object: advance)], timeout: 2)
        XCTAssertFalse(advance.isEnabled)
        let skip = app.buttons["phone.forge.skip"]
        XCTAssertTrue(skip.exists && skip.isEnabled)
        skip.tap()
        XCTAssertTrue(advance.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["YOU FORGED"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["+12 Kinetics"].exists)
        XCTAssertTrue(app.staticTexts["31 Kinetics"].exists)
    }

    func testEffortBelowOneCoinCarriesForwardWithoutAMintedReward() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-forge", "--ironroad-forge-carry-proof"]
        app.launch()
        defer { app.terminate() }
        let advance = app.buttons["phone.forge.advance"]
        XCTAssertTrue(advance.waitForExistence(timeout: 10))
        XCTAssertEqual(advance.label, "Forge your effort")
        advance.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ AND enabled == true", "View rewards"), object: advance)], timeout: 20)
        XCTAssertTrue(app.staticTexts["Effort carried forward"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Kinetics forged")).firstMatch.exists)
        let carried = XCTAttachment(screenshot: app.screenshot())
        carried.name = "Sub-coin effort preserved"; carried.lifetime = .keepAlways; add(carried)
        advance.tap()
        XCTAssertTrue(advance.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["FORGE PROGRESS"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["19 Kinetics"].exists)
        XCTAssertFalse(app.staticTexts["YOU FORGED"].exists)
    }

    func testForgePausesInBackgroundAndResumesWithoutSkippingTheStrikes() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-forge"]
        app.launch()
        defer { app.terminate() }
        let advance = app.buttons["phone.forge.advance"]
        XCTAssertTrue(advance.waitForExistence(timeout: 10))
        advance.tap()
        let earlyResult = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "View rewards"), object: advance)
        earlyResult.isInverted = true
        wait(for: [earlyResult], timeout: 0.5)
        XCTAssertEqual(advance.label, "Forging…")
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 5))
        let backgroundHold = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in springboard.state != .runningForeground }, object: springboard)
        backgroundHold.isInverted = true
        wait(for: [backgroundHold], timeout: 3)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5), "Resume assertions require Ironroad to be in the foreground.")
        XCTAssertEqual(advance.label, "Forging…", "Background time must not skip the remaining forge presentation.")
        XCTAssertFalse(advance.isEnabled)
        let resumedEarlyResult = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "View rewards"), object: advance)
        resumedEarlyResult.isInverted = true
        wait(for: [resumedEarlyResult], timeout: 1)
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ AND enabled == true", "View rewards"), object: advance)], timeout: 8)
        XCTAssertTrue(app.staticTexts["+12"].exists)
        XCTAssertTrue(app.staticTexts["19 → 31"].exists)
        advance.tap()
        XCTAssertTrue(app.staticTexts["YOU FORGED"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["31 Kinetics"].exists)
    }
}
