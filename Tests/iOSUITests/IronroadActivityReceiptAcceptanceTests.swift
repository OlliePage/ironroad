import Foundation
import XCTest

/// Real touches on the activity receipt inside the Adventure Log, through
/// the DEBUG demo launch (`PhoneActivityReceiptDemoFixture`, no server) —
/// the same `--ironroad-ui-smoke` plus demo-argument pattern
/// `IronroadWorkoutDropTests` uses. This UI test target cannot `import
/// IronroadCore` (it only depends on the app for driving, not linking), so
/// the 19 September row's expected explanation is the literal copy from
/// `ActivityScoreCopy.scoredFromDistance` and its expected credited XP is
/// computed here from the same named constants the fixture and
/// `ScoringVersion.v6` use (base 700, level 1, coefficient 9) rather than a
/// bare "701" guess.
@MainActor
final class IronroadActivityReceiptAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-activity-receipts"]
        app.launch()
    }

    override func tearDownWithError() throws {
        if (testRun?.totalFailureCount ?? 0) > 0 {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Failed interaction hierarchy"; tree.lifetime = .keepAlways; add(tree)
        }
        app.terminate()
        app = nil
    }

    func testTheNineteenSeptemberRowExplainsItself() throws {
        button("phone.navigation.adventure-log").tap()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 10))

        // Owner decision 6: no separate "Rowing" entry — the row lives
        // inside the "Full body" workout that recorded it.
        XCTAssertFalse(rowLabelled("Rowing").exists, app.debugDescription)

        let fullBodyRow = rowLabelled("Full body")
        XCTAssertTrue(fullBodyRow.waitForExistence(timeout: 10), app.debugDescription)
        fullBodyRow.tap()

        let explanation = element("activity-receipt-explanation")
        scrollUntilPresent(explanation)
        XCTAssertTrue(explanation.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(explanation.label,
            "Scored from distance and time against this activity's reference pace.")
        XCTAssertTrue(element("activity-receipt-finds").exists)

        let credited = element("activity-receipt-credited-conditioning")
        XCTAssertTrue(credited.waitForExistence(timeout: 5))
        XCTAssertTrue(credited.label.contains("\(Self.expectedConditioningCreditedXP)"), credited.label)
        scrollIntoView(credited)
        capture("full-body-activity-receipt")
    }

    func testAPendingQuestionCanBeAnsweredSeparate() throws {
        button("phone.navigation.adventure-log").tap()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 10))

        let legDayRow = rowLabelled("Leg day")
        XCTAssertTrue(legDayRow.waitForExistence(timeout: 10), app.debugDescription)
        legDayRow.tap()

        let separate = button("activity-question-separate")
        scrollUntilPresent(separate)
        XCTAssertTrue(separate.waitForExistence(timeout: 5), app.debugDescription)
        scrollIntoView(separate)
        capture("leg-day-pending-question")
        separate.tap()
        XCTAssertTrue(separate.waitForNonExistence(timeout: 5),
            "Answering must resolve the question so its buttons disappear.")
    }

    func testAHealthOnlyActivityHasItsOwnEntry() throws {
        button("phone.navigation.adventure-log").tap()
        XCTAssertTrue(element("phone.adventure-log.screen").waitForExistence(timeout: 10))

        let walkingRow = rowLabelled("Walking")
        XCTAssertTrue(walkingRow.waitForExistence(timeout: 10), app.debugDescription)
        walkingRow.tap()

        let explanation = element("activity-receipt-explanation")
        XCTAssertTrue(explanation.waitForExistence(timeout: 5), app.debugDescription)
        let sources = element("activity-receipt-sources")
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        XCTAssertEqual(sources.label, "Recorded in Apple Health")
        scrollIntoView(sources)
        capture("health-only-activity-receipt")
    }

    /// `700 × (1 + 9 × (1/99)²)`, rounded to the nearest whole XP — the same
    /// base, level and `ScoringVersion.v6` coefficient
    /// `PhoneActivityReceiptDemoFixture` scores the 19 September row at.
    private static var expectedConditioningCreditedXP: Int {
        let baseXP = 700.0, level = 1.0, coefficient = 9.0
        let levelMultiplier = 1 + coefficient * pow(level / 99, 2)
        return Int((baseXP * levelMultiplier).rounded())
    }

    private func rowLabelled(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }

    /// Swipes the scroll view up until `target` is on screen, or gives up
    /// after a handful of tries — used only so a captured screenshot shows
    /// the element the test just asserted on, never as a substitute for the
    /// `waitForExistence` checks above it.
    private func scrollIntoView(_ target: XCUIElement, maxSwipes: Int = 6) {
        var attempts = 0
        while !target.isHittable, attempts < maxSwipes {
            app.swipeUp()
            attempts += 1
        }
    }

    /// The detail's lower sections are not built until they scroll near the screen.
    private func scrollUntilPresent(_ target: XCUIElement, maxSwipes: Int = 8) {
        var attempts = 0
        while !target.exists, attempts < maxSwipes {
            app.swipeUp()
            attempts += 1
        }
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "activity-receipt-\(name)"; shot.lifetime = .keepAlways; add(shot)
    }
}
