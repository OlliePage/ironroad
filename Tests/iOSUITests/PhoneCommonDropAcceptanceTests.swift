import XCTest

/// Actual navigation, touches and original screen captures. DEBUG replaces only
/// the server and feedback device; the outcome/log and reward views are real.
@MainActor
final class PhoneCommonDropAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        if (testRun?.totalFailureCount ?? 0) > 0, let app {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "common-drop-failure-hierarchy"
            tree.lifetime = .keepAlways
            add(tree)
        }
        app?.terminate()
        app = nil
    }

    func testCommonOpenKeepsCompleteReceiptAfterTwoSecondToastAndTakeAllExits() {
        launch("common")
        enterReward()
        XCTAssertFalse(item("lamp_lesser").exists)
        capture("common-drop-sealed")
        open.tap()
        XCTAssertFalse(item("lamp_lesser").exists, "No item identity before the reply.")
        capture("common-drop-opening")
        XCTAssertTrue(toast.waitForExistence(timeout: 8))
        let completedAt = responseCompletedUptime()
        capture("common-drop-toast")
        // Observe presence at the minimum deadline, before querying absence.
        // This is the test runner's clock; sleeping it cannot pause the app.
        let minimumVisibleDeadline = completedAt + 1.5
        let remaining = minimumVisibleDeadline - ProcessInfo.processInfo.systemUptime
        if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
        XCTAssertTrue(toast.exists, "The reward toast must remain visible, not flash and vanish early.")
        XCTAssertTrue(toast.waitForNonExistence(timeout: 5))
        let visibleUntil = ProcessInfo.processInfo.systemUptime - completedAt
        // The app records reply completion on the same simulator clock.
        // Allow frame delivery/polling latency, but reject a short flash or
        // a toast retained well beyond the production two-second deadline.
        XCTAssertGreaterThanOrEqual(visibleUntil, 1.75)
        XCTAssertLessThan(visibleUntil, 4.0)
        XCTAssertTrue(commonReceipt.exists)
        XCTAssertFalse(casket.exists)
        XCTAssertTrue(feedbackContains("sizes=small"))
        assertCompleteCommonReceipt()
        capture("common-drop-expired-receipt")
        exitWithTakeAll()
        XCTAssertFalse(toast.exists)
    }

    func testMixedBundleKeepsCasketAndMediumFeedback() {
        launch("mixed")
        enterReward()
        open.tap()
        XCTAssertFalse(item("lamp_standard").exists)
        capture("common-drop-mixed-opening")
        XCTAssertTrue(item("lamp_standard").waitForExistence(timeout: 10))
        XCTAssertTrue(casket.exists)
        XCTAssertFalse(commonReceipt.exists)
        XCTAssertFalse(toast.exists)
        XCTAssertTrue(feedbackContains("sizes=medium"))
        revealTakeAll()
        capture("common-drop-mixed-casket")
        exitWithTakeAll()
    }

    func testUnknownIDUsesCompatibilityCasket() {
        launch("unknown")
        enterReward()
        open.tap()
        XCTAssertTrue(item("future_find").waitForExistence(timeout: 10))
        XCTAssertFalse(commonReceipt.exists)
        XCTAssertFalse(toast.exists)
        XCTAssertTrue(feedbackContains("sizes=medium"))
        revealTakeAll()
        capture("common-drop-unknown-casket")
        exitWithTakeAll()
    }

    func testExplicitClueWithCommonContentsKeepsCasket() {
        launch("clue")
        enterReward()
        open.tap()
        XCTAssertTrue(item("lamp_lesser").waitForExistence(timeout: 10))
        XCTAssertTrue(casket.exists)
        XCTAssertFalse(commonReceipt.exists)
        XCTAssertFalse(toast.exists)
        XCTAssertTrue(feedbackContains("sizes=medium"))
        revealTakeAll()
        capture("common-drop-clue-casket")
        exitWithTakeAll()
    }

    func testDuplicateKeepsReceiptWithoutFreshFeedback() {
        launch("duplicate")
        enterReward()
        open.tap()
        XCTAssertTrue(commonReceipt.waitForExistence(timeout: 8))
        XCTAssertFalse(toast.exists)
        assertNoFeedback(completed: 1)
        assertCompleteCommonReceipt()
        capture("common-drop-duplicate-receipt")
        exitWithTakeAll()
    }

    func testLostReplyRetryKeepsDuplicateReceiptWithoutCelebration() {
        launch("fail-retry")
        enterReward()
        open.tap()
        let error = element("phone.outcome.sealed-reward.error")
        XCTAssertTrue(error.waitForExistence(timeout: 8))
        XCTAssertFalse(commonReceipt.exists)
        XCTAssertFalse(toast.exists)
        open.tap()
        XCTAssertTrue(commonReceipt.waitForExistence(timeout: 8))
        XCTAssertFalse(toast.exists)
        XCTAssertTrue(feedbackContains("opens=2"))
        capture("common-drop-retry-duplicate")
        assertNoFeedback(completed: 2)
        assertCompleteCommonReceipt()
        exitWithTakeAll()
    }

    func testBackgroundingWhileOpeningConsumesCelebrationWithoutLosingReceipt() {
        launch("background")
        enterReward()
        open.tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(commonReceipt.waitForExistence(timeout: 12))
        XCTAssertFalse(toast.exists)
        assertNoFeedback(completed: 1)
        assertCompleteCommonReceipt()
        capture("common-drop-background-receipt")
        exitWithTakeAll()
    }

    func testAccountChangeDiscardsOldReplyAndDismissesOldReward() {
        launch("account")
        enterReward()
        open.tap()
        let change = app.buttons["phone.common-drop.proof.account"]
        XCTAssertTrue(change.isHittable)
        change.tap()
        XCTAssertTrue(element("phone.common-drop.proof.home").waitForExistence(timeout: 8))
        XCTAssertTrue(feedbackContains("completed=1", timeout: 10))
        XCTAssertFalse(commonReceipt.exists)
        XCTAssertFalse(toast.exists)
        assertNoFeedback(completed: 1)
        capture("common-drop-account-rotated")
    }

    func testLeavingPendingRewardAndReturningDoesNotReplayFreshCelebration() {
        launch("background")
        enterReward()
        open.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["phone.outcome.action"].waitForExistence(timeout: 5))
        app.buttons["phone.outcome.action"].tap()
        XCTAssertTrue(commonReceipt.waitForExistence(timeout: 12))
        XCTAssertFalse(toast.exists)
        assertNoFeedback(completed: 1)
        assertCompleteCommonReceipt()
        capture("common-drop-returned-receipt")
        exitWithTakeAll()
    }

    func testAdventureLogCommonStripUsesTheSameSmallRoute() {
        launch("log-common")
        presentWorkout()
        let drop = showSealedLogDrop()
        open.tap()
        XCTAssertTrue(toast.waitForExistence(timeout: 8))
        capture("common-drop-log-toast")
        XCTAssertTrue(commonReceipt.exists)
        XCTAssertFalse(casket.exists)
        XCTAssertTrue(toast.waitForNonExistence(timeout: 5))
        XCTAssertTrue(feedbackContains("opens=1;completed=1;sizes=small;"))
        assertCompleteCommonReceipt()
        leaveLogDropWithTakeAll()
        XCTAssertFalse(drop.exists)
    }

    func testAdventureLogMixedStripKeepsTheCasket() {
        launch("log-mixed")
        presentWorkout()
        let drop = showSealedLogDrop()
        open.tap()
        XCTAssertTrue(item("lamp_standard").waitForExistence(timeout: 10))
        XCTAssertTrue(casket.exists)
        XCTAssertFalse(commonReceipt.exists)
        XCTAssertFalse(toast.exists)
        XCTAssertTrue(feedbackContains("opens=1;completed=1;sizes=medium;"))
        capture("common-drop-log-mixed")
        leaveLogDropWithTakeAll()
        XCTAssertFalse(drop.exists)
    }

    /// Taps the row's strip and stops at the shut chest, before any request.
    private func showSealedLogDrop() -> XCUIElement {
        let drop = app.buttons["phone.workout.drop.common-drop-proof"]
        XCTAssertTrue(drop.waitForExistence(timeout: 10))
        drop.tap()
        XCTAssertTrue(element("phone.adventure-log.drop").waitForExistence(timeout: 5))
        XCTAssertTrue(open.waitForExistence(timeout: 5), "The drop must arrive sealed.")
        XCTAssertFalse(item("lamp_lesser").exists)
        XCTAssertTrue(feedbackContains("opens=0;"), "Showing the drop must ask the server for nothing.")
        capture("common-drop-log-sealed")
        return drop
    }

    private func leaveLogDropWithTakeAll() {
        revealTakeAll()
        app.buttons["phone.outcome.reward-done"].tap()
        XCTAssertTrue(element("phone.adventure-log.drop").waitForNonExistence(timeout: 5))
    }

    private func launch(_ mode: String) {
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-common-drop-proof", "--common-drop-mode", mode]
        app.launch()
    }

    private func enterReward() {
        presentWorkout()
        let next = app.buttons["phone.outcome.action"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        if !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    private func presentWorkout() {
        let present = app.buttons["phone.common-drop.proof.present"]
        XCTAssertTrue(present.waitForExistence(timeout: 10))
        present.tap()
    }

    private var open: XCUIElement { app.buttons["phone.outcome.sealed-reward.open"] }
    private var toast: XCUIElement { element("phone.celebration.small") }
    private var commonReceipt: XCUIElement { element("phone.outcome.common-drop.receipt") }
    private var casket: XCUIElement { element("phone.outcome.sealed-reward") }
    private var feedback: XCUIElement { app.staticTexts["phone.common-drop.proof.feedback"] }
    private func item(_ id: String) -> XCUIElement { element("phone.outcome.sealed-reward.item.\(id)") }
    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func feedbackContains(_ text: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: feedback)], timeout: timeout) == .completed
    }

    private func assertNoFeedback(completed: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(feedbackContains("completed=\(completed);sizes=;account="),
                      "The terminal reply must produce no Small, Medium or Large feedback. Actual: \(feedback.label)",
                      file: file, line: line)
    }

    private func responseCompletedUptime(file: StaticString = #filePath, line: UInt = #line) -> TimeInterval {
        let field = feedback.label.split(separator: ";").first { $0.hasPrefix("finishedAt=") }
        guard let field, let value = TimeInterval(field.dropFirst("finishedAt=".count)), value > 0 else {
            XCTFail("Missing completed-reply clock from isolated fixture", file: file, line: line)
            return ProcessInfo.processInfo.systemUptime
        }
        return value
    }

    private func assertCompleteCommonReceipt() {
        for id in ["lamp_lesser", "fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette", "stack_pin_dirk"] {
            XCTAssertTrue(item(id).exists, "Receipt must preserve actual stack \(id).")
        }
        XCTAssertTrue(element("phone.outcome.sealed-reward.result").exists)
    }

    private func revealTakeAll() {
        let done = app.buttons["phone.outcome.reward-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        for _ in 0..<5 where !done.isHittable { app.swipeUp() }
        XCTAssertTrue(done.isHittable)
    }

    private func exitWithTakeAll() {
        revealTakeAll()
        app.buttons["phone.outcome.reward-done"].tap()
        XCTAssertTrue(element("phone.common-drop.proof.home").waitForExistence(timeout: 5))
        XCTAssertFalse(element("phone.outcome.reward-screen").exists)
    }

    private func capture(_ role: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = role
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
