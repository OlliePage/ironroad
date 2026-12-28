import XCTest

/// THROWN AWAY. Answers Health on the Watch, if the iPhone's answer did not count for it (`tools/qa/beside_trial.py`).
/// Nobody here has seen that sheet in a Simulator yet, so it writes down every page it meets.
@MainActor
final class BesideTrialWatchTests: XCTestCase {
    func testHealthIsAllowed() {
        continueAfterFailure = true
        let app = XCUIApplication(bundleIdentifier: "uk.co.ollie.ironroad.watch")
        app.launchArguments = ["--ironroad-beside-trial", "handle", "mirror"]
        app.launch()
        // The sheet is the system's own, and Ironroad has no part of it.
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        let yes = NSPredicate(format: "label IN %@", ["Review", "Turn On All", "Turn All On", "All Requested Data Below", "All", "Next", "Allow", "Done", "OK"])
        _ = system.buttons.matching(yes).firstMatch.waitForExistence(timeout: 30)
        var hasChosen = false
        for page in 1...20 {
            guard system.alerts.firstMatch.waitForExistence(timeout: 4) else { break }
            // The last page asks how much history to share, and its lines have no names of their own. Seen on
            // 28 December, and never answered yet: what comes after a choice is a guess.
            let history = system.cells.matching(NSPredicate(format: "label BEGINSWITH 'All Recorded'")).firstMatch
            if system.cells.matching(NSPredicate(format: "label BEGINSWITH 'How much historical'")).firstMatch.exists || history.exists, !hasChosen {
                if history.exists, history.isHittable { history.tap(); hasChosen = true } else { system.swipeUp() }
                continue
            }
            let all = system.cells["UIA.Health.WatchAuthSheet.SwitchCellALL_REQUESTED_DATA"].firstMatch
            if all.exists, "\(all.value ?? "")" == "0" { all.switches.firstMatch.tap() }
            // "Review" is a button, and "Next" and "Done" are the last line of a list.
            let cell = system.cells["UIA.Health.WatchAuthSheet.ConfigureCell.Button"].firstMatch, button = system.buttons.matching(yes).firstMatch
            if cell.exists, cell.isHittable { cell.tap() } else if button.exists, button.isHittable { button.tap() } else { system.swipeUp() }
            if page % 5 == 0 { print("BESIDE-TRIAL page \(page)\n" + String(system.debugDescription.prefix(5_000))) }
        }
        // Until the app has had its answer.
        sleep(6)
    }
}
