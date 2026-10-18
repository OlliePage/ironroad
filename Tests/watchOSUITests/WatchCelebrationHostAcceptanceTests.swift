import Darwin
import XCTest

/// ART418 positive control: Watch bootstrap and readability only.
/// Native content may fit without swiping; this does not qualify PR #415 scrolling.
@MainActor
final class WatchCelebrationHostAcceptanceTests: XCTestCase {
    private var app: XCUIApplication?
    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDown() { app?.terminate(); app = nil }

    func testLevelUpPlateRemainsReadableInItsNativeScrollingHost() {
        XCTContext.runActivity(named: "ART418 Watch bootstrap/readability only; no scrolling qualification") { _ in
            let app = launch("levelup")
            let heading = app.staticTexts["Level Up!"]
            XCTAssertTrue(heading.waitForExistence(timeout: 10))
            capture("watch-levelup-native-top")
            let final = app.staticTexts["You are now level 30."]
            let fits = final.exists && final.isHittable
                && app.frame.insetBy(dx: 4, dy: 24).contains(final.frame)
            let classification = fits
                ? "Content fits: noScrollClaim"
                : "Reveal needed: readability check only, no scroll qualification"
            XCTContext.runActivity(named: classification) { _ in
                reveal(final, in: app)
                assertVisible(final, in: app)
                capture("watch-levelup-native-bottom")
            }
        }
    }

    func testFullCanonicalOutcomeScrollsToItsExistingNativeAction() {
        let app = launch("celebration-outcome")
        XCTAssertTrue(app.descendants(matching: .any)["watch.outcome.detail"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Level Up!"].firstMatch.waitForExistence(timeout: 10))
        capture("watch-outcome-native-top")
        let action = app.buttons["watch.outcome.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "watch.outcome.action").count, 1)
        XCTAssertFalse(action.frame.isEmpty)
        XCTAssertGreaterThanOrEqual(action.frame.minY, app.frame.insetBy(dx: 4, dy: 24).maxY,
            "The existing enabled action starts below the usable native viewport")
        XCTAssertFalse(app.descendants(matching: .any)["watch.skills.screen"].exists)
        XCTAssertFalse(action.isHittable, "The full receipt action starts below the native viewport")
        let swipes = reveal(action, in: app)
        XCTAssertGreaterThan(swipes, 0, "Qualify actual native scrolling, not content that already fits")
        assertVisible(action, in: app)
        XCTAssertEqual(action.label, "View levels")
        capture("watch-outcome-native-action")
        action.tap()
        XCTAssertTrue(app.descendants(matching: .any)["watch.skills.screen"].waitForExistence(timeout: 10))
        let dismissed = expectation(for: NSPredicate(format: "exists == false"),
            evaluatedWith: app.descendants(matching: .any)["watch.outcome.detail"])
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed)
        capture("watch-outcome-native-destination")
    }

    /// The external scoped driver sends the real simulated push only after this
    /// test has put our owned Watch on its Home screen. No live APNs account.
    func testNativeNotificationHostRetainsItsFrozenCopyWhileScrolling() {
        let app = launch("settings")
        let permission = app.buttons["Enable alerts"]
        if permission.exists {
            let monitor = addUIInterruptionMonitor(withDescription: "Owned Watch notification permission") { alert in
                guard alert.buttons["Allow"].exists else { return false }
                alert.buttons["Allow"].tap()
                return true
            }
            defer { removeUIInterruptionMonitor(monitor) }
            reveal(permission, in: app)
            permission.tap()
            app.tap()
        }
        XCUIDevice.shared.press(.home)
        print("WATCH_CELEBRATION_NATIVE_PUSH_READY")
        fflush(nil)
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        let preview = system.descendants(matching: .any)["watch.notification.level-up.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 45), "Requires real native WKNotificationScene long look")
        capture("watch-native-notification-top")
        let message = system.staticTexts["Your Conditioning level is now 61."]
        reveal(message, in: system)
        assertVisible(message, in: system)
        capture("watch-native-notification-bottom")
    }

    private func launch(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        self.app = app
        app.launchArguments = ["--watch-master-proof", screen,
            "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        app.launch()
        XCTAssertTrue([162, 198].contains(Int(app.frame.width.rounded())), "Use an actual 162pt or 198pt Watch viewport")
        print("WATCH_NATIVE_VIEWPORT \(app.frame)")
        return app
    }

    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Int {
        for swipes in 0..<12 {
            if element.exists, element.isHittable, app.frame.insetBy(dx: 4, dy: 24).contains(element.frame) { return swipes }
            app.swipeUp()
        }
        return 12
    }

    private func assertVisible(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.exists, file: file, line: line)
        XCTAssertTrue(element.isHittable, file: file, line: line)
        XCTAssertFalse(element.frame.isEmpty, file: file, line: line)
        XCTAssertTrue(app.frame.insetBy(dx: 4, dy: 24).contains(element.frame), "Element must fit the actual Watch viewport", file: file, line: line)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
