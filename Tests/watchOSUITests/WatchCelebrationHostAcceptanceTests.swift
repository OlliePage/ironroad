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

    private func launch(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        self.app = app
        app.launchArguments = ["--watch-master-proof", screen,
            "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        app.launch()
        XCTAssertEqual(Int(app.frame.width.rounded()), 162, "Use the actual 40mm Watch SE viewport")
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            if element.exists, element.isHittable, app.frame.insetBy(dx: 4, dy: 24).contains(element.frame) { return }
            app.swipeUp()
        }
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
