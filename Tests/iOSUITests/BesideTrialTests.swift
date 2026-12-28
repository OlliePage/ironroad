import XCTest

/// THROWN AWAY. Answers Apple's Health questions for the trial, once for each new Simulator (`tools/qa/beside_trial.py`).
@MainActor
final class BesideTrialTests: XCTestCase {
    func testHealthIsAllowed() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-beside-trial", "health", "mirror"]
        app.launch()
        // Two sheets: what a lift saves, and what a run saves and reads.
        for sheet in 0..<2 {
            let all = app.cells["UIA.Health.AuthSheet.AllCategoryButton"].firstMatch
            guard all.waitForExistence(timeout: sheet == 0 ? 40 : 10) else { break }
            all.tap()
            for _ in 0..<3 {
                let next = app.buttons["UIA.Health.Allow.Button"].firstMatch
                for _ in 0..<8 where !next.isHittable { app.swipeUp() }
                guard next.exists else { break }
                next.tap()
                if !next.waitForNonExistence(timeout: 5) { continue }
                guard app.buttons["UIA.Health.Allow.Button"].firstMatch.waitForExistence(timeout: 3) else { break }
            }
            let everything = app.staticTexts["All Recorded Data and Future Data"].firstMatch
            if everything.waitForExistence(timeout: 5) {
                everything.tap()
                app.buttons["Allow"].firstMatch.tap()
                _ = everything.waitForNonExistence(timeout: 10)
            }
        }
        let notices = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].firstMatch
        if notices.waitForExistence(timeout: 10) { notices.tap() }
        sleep(2)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        (shot.name, shot.lifetime) = ("After Health", .keepAlways)
        add(shot)
        print("BESIDE-TRIAL\n" + String(app.debugDescription.prefix(4_000)))
    }
}
