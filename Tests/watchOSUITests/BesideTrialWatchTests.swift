import XCTest

/// THROWN AWAY. Answers Health on the Watch, if the iPhone's answer did not count for it (`tools/qa/beside_trial.py`).
/// Nobody here has seen that sheet in a Simulator yet, so it writes down every page it meets.
@MainActor
final class BesideTrialWatchTests: XCTestCase {
    func testHealthIsAllowed() {
        continueAfterFailure = true
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        app.launchArguments = ["--ironroad-beside-trial", "health", "mirror"]
        app.launch()
        sleep(4)
        let yes = NSPredicate(format: "label IN %@", ["Review", "Turn On All", "Turn All On", "All Requested Data Below", "All", "Next", "Allow", "Done", "OK"])
        for page in 1...10 {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            (shot.name, shot.lifetime) = ("Health \(page)", .keepAlways)
            add(shot)
            print("BESIDE-TRIAL page \(page)\n" + String(app.debugDescription.prefix(3_000)))
            let all = app.switches.matching(yes).firstMatch
            if all.exists, all.value as? String == "0" { all.tap() }
            let next = app.buttons.matching(yes).firstMatch
            if next.waitForExistence(timeout: 3), next.isHittable { next.tap() } else { app.swipeUp() }
            sleep(1)
        }
    }
}
